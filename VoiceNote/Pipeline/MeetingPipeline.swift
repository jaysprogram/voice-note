import Foundation
import Observation
import os
import SpeakerKit
import WhisperKit

/// Post-recording pipeline: transcribe → identify speakers → summarize.
/// Jobs run one at a time, and the speech models are unloaded before the summary model
/// loads, so only one set of models is in memory at once.
@Observable
final class MeetingPipeline {
    /// Short status line per meeting, such as "Downloading speech model… 42%".
    private(set) var detail: [Meeting.ID: String] = [:]

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private let simulate: Bool
    @ObservationIgnored private let transcriber = Transcriber()
    @ObservationIgnored private let identifier = SpeakerIdentifier()
    @ObservationIgnored private let summarizer = Summarizer()
    @ObservationIgnored private let log = Logger(subsystem: "VoiceNote", category: "MeetingPipeline")
    @ObservationIgnored private var queue: [Job] = []
    /// True while a meeting is being transcribed or summarized (models are in use).
    private(set) var isRunning = false

    private enum Job: Equatable {
        /// Transcribe, identify speakers, then summarize.
        case full(Meeting.ID)
        /// Summarize the existing transcript again (Regenerate).
        case summary(Meeting.ID)

        var meetingID: Meeting.ID {
            switch self {
            case .full(let id), .summary(let id): id
            }
        }
    }

    init(store: MeetingStore, simulate: Bool = false) {
        self.store = store
        self.simulate = simulate
    }

    func process(_ id: Meeting.ID) {
        enqueue(.full(id), stage: .transcribing)
    }

    /// Writes the summary again from the current transcript, notes and template.
    func regenerateSummary(_ id: Meeting.ID) {
        enqueue(.summary(id), stage: .summarizing)
    }

    private func enqueue(_ job: Job, stage: ProcessingStage) {
        guard !queue.contains(where: { $0.meetingID == job.meetingID }) else { return }
        queue.append(job)
        store.update(job.meetingID) { $0.status = .processing(stage) }
        guard !isRunning else { return }
        isRunning = true
        Task { @MainActor in
            while !queue.isEmpty {
                let job = queue.removeFirst()
                switch job {
                case .full(let id) where simulate:
                    await simulateRun(id)
                case .full(let id):
                    await run(id)
                case .summary(let id):
                    await summarize(id)
                }
            }
            await transcriber.unload()
            await identifier.unload()
            summarizer.unload()
            isRunning = false
        }
    }

    @MainActor
    private func run(_ id: Meeting.ID) async {
        let folder = store.folder(for: id)
        let micURL = folder.appendingPathComponent(AudioRecorder.micFile)
        let systemURL = folder.appendingPathComponent(AudioRecorder.systemFile)
        let hasMic = FileManager.default.fileExists(atPath: micURL.path)
        let hasSystem = FileManager.default.fileExists(atPath: systemURL.path)
        let report: @Sendable (String) -> Void = { [weak self] status in
            Task { @MainActor in self?.detail[id] = status }
        }

        do {
            try await transcriber.load(.selected, progress: report)

            detail[id] = "Transcribing your mic…"
            var micResults = hasMic ? try await transcriber.transcribeResults(micURL) : []

            detail[id] = "Transcribing system audio…"
            var systemResults = hasSystem ? try await transcriber.transcribeResults(systemURL) : []

            store.update(id) { $0.status = .processing(.diarizing) }
            var micDiarization: DiarizationResult?
            var systemDiarization: DiarizationResult?
            do {
                try await identifier.load(progress: report)
                detail[id] = "Telling voices apart…"
                // Diarize even when Whisper returned nothing: the speaker model may hear speech it missed.
                if hasMic { micDiarization = try await identifier.diarize(micURL) }
                if hasSystem { systemDiarization = try await identifier.diarize(systemURL) }

                detail[id] = "Checking for missed speech…"
                if let micDiarization {
                    try await transcriber.fillGaps(in: &micResults, url: micURL, speech: micDiarization.speechSpans)
                    Transcriber.dropUnheard(micResults, speech: micDiarization.speechSpans)
                }
                if let systemDiarization {
                    try await transcriber.fillGaps(in: &systemResults, url: systemURL, speech: systemDiarization.speechSpans)
                    Transcriber.dropUnheard(systemResults, speech: systemDiarization.speechSpans)
                }
            } catch {
                // Speaker labels are a bonus; keep the transcript even if they fail.
                log.error("Speaker identification failed: \(error.localizedDescription)")
            }

            store.update(id) { meeting in
                let me = meeting.speakers.first(where: \.isMe) ?? .me()
                let merged = Self.assemble(
                    micResults: micResults, micDiarization: micDiarization,
                    systemResults: systemResults, systemDiarization: systemDiarization,
                    template: meeting.template,
                    me: me
                )
                let corrector = meeting.nameCorrector
                meeting.speakers = merged.speakers.isEmpty ? [me] : merged.speakers
                meeting.utterances = merged.utterances.map { utterance in
                    var utterance = utterance
                    utterance.text = corrector.correct(utterance.text)
                    return utterance
                }
            }
        } catch {
            store.update(id) { $0.status = .failed("Transcription failed: \(error.localizedDescription)") }
            detail[id] = nil
            return
        }

        // Free the speech models before the much larger summary model loads.
        await transcriber.unload()
        await identifier.unload()
        await summarize(id)
    }

    @MainActor
    private func summarize(_ id: Meeting.ID) async {
        guard let meeting = store.meeting(id) else { return }
        guard !meeting.utterances.isEmpty else {
            store.update(id) {
                $0.summary = "## No speech found\nThe recording didn't contain any speech VoiceNote could transcribe."
                $0.status = .ready
            }
            detail[id] = nil
            return
        }

        store.update(id) {
            $0.summary = ""
            $0.status = .processing(.summarizing)
        }
        let report: @Sendable (String) -> Void = { [weak self] status in
            Task { @MainActor in self?.detail[id] = status }
        }

        do {
            let model = Summarizer.Model.selected
            try await summarizer.load(model, progress: report)
            let output = try await Self.writeSummary(for: meeting, model: model, summarizer: summarizer, report: report) { [weak self] text in
                self?.store.update(id) { $0.summary = SummaryText.splitTitle(SummaryText.cleaned(text)).body }
            }
            let (title, body) = SummaryText.splitTitle(SummaryText.cleaned(output))
            store.update(id) { meeting in
                meeting.summary = body
                if let title, meeting.hasDefaultTitle { meeting.title = title }
                meeting.status = .ready
            }
        } catch {
            log.error("Summary failed: \(error.localizedDescription)")
            store.update(id) {
                $0.summary = "## Summary unavailable\n\(error.localizedDescription) The transcript is saved; use **Regenerate** to try again."
                $0.status = .ready
            }
        }
        detail[id] = nil
    }

    /// Summarizes in one pass when the transcript fits, otherwise takes notes on each part
    /// and combines them. `onText` receives the final summary as it streams.
    static func writeSummary(
        for meeting: Meeting,
        model: Summarizer.Model,
        summarizer: Summarizer,
        report: @escaping @Sendable (String) -> Void,
        onText: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        let transcript = Prompts.transcript(meeting)
        var singlePassTokens = model.singlePassTokens
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["VOICENOTE_SINGLE_PASS_TOKENS"].flatMap(Int.init) {
            singlePassTokens = override
        }
        #endif
        let request: String
        if SummaryText.estimatedTokens(transcript) <= singlePassTokens {
            request = Prompts.summaryRequest(transcript: transcript, notes: meeting.notes)
        } else {
            // Fewer, larger parts lose less detail when combined.
            let parts = SummaryText.chunks(transcript, maxTokens: singlePassTokens / 2)
            var partNotes: [String] = []
            for (index, part) in parts.enumerated() {
                report("Reading part \(index + 1) of \(parts.count)…")
                let notes = try await summarizer.generate(
                    instructions: Prompts.partSystem,
                    prompt: Prompts.partRequest(part, index: index, of: parts.count),
                    maxTokens: 700
                )
                partNotes.append(SummaryText.cleaned(notes))
            }
            request = Prompts.combineRequest(partNotes: partNotes, notes: meeting.notes)
        }
        report("Writing summary…")
        return try await summarizer.generate(instructions: Prompts.system(for: meeting.template), prompt: request, onText: onText)
    }

    /// Turns per-track transcripts and diarizations into one conversation with speakers.
    static func assemble(
        micResults: [TranscriptionResult], micDiarization: DiarizationResult?,
        systemResults: [TranscriptionResult], systemDiarization: DiarizationResult?,
        template: MeetingTemplate,
        me: Speaker
    ) -> TranscriptMerger.Result {
        let mic = Transcriber.segments(from: micResults, diarization: micDiarization)
        let system = Transcriber.segments(from: systemResults, diarization: systemDiarization)
        let micHearsCall: Bool = {
            guard let micDiarization, let systemDiarization else { return false }
            return SpeakerMatcher.micHearsCall(
                micVoices: micDiarization.voices,
                callVoices: Array(systemDiarization.speakerCentroidEmbeddings.values),
                callSpeech: systemDiarization.speechSpans
            )
        }()
        return TranscriptMerger.merge(
            mic: mic,
            system: system,
            systemSpeech: systemDiarization?.speechSpans ?? [],
            micHearsCall: micHearsCall,
            // One voice at a lecture is the lecturer; in a meeting it's most likely you.
            singleVoiceIsMe: template != .lecture,
            me: me
        )
    }

    /// Demo mode: walk through the stages without loading any models.
    @MainActor
    private func simulateRun(_ id: Meeting.ID) async {
        for stage in ProcessingStage.allCases {
            store.update(id) { $0.status = .processing(stage) }
            try? await Task.sleep(for: .seconds(1.2))
        }
        store.update(id) {
            $0.summary = "## Demo mode\nIn demo mode no audio is recorded, so there's nothing to transcribe."
            $0.status = .ready
        }
    }
}
