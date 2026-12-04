import Foundation
import Observation
import os
import SpeakerKit
import WhisperKit

/// Post-recording pipeline: transcribe → identify speakers → summarize.
/// Meetings are processed one at a time so only one set of models is in memory.
/// Summaries (milestone 5) are still to come.
@Observable
final class MeetingPipeline {
    /// Short status line per meeting, such as "Downloading speech model… 42%".
    private(set) var detail: [Meeting.ID: String] = [:]

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private let simulate: Bool
    @ObservationIgnored private let transcriber = Transcriber()
    @ObservationIgnored private let identifier = SpeakerIdentifier()
    @ObservationIgnored private let log = Logger(subsystem: "VoiceNote", category: "MeetingPipeline")
    @ObservationIgnored private var queue: [Meeting.ID] = []
    @ObservationIgnored private var isRunning = false

    init(store: MeetingStore, simulate: Bool = false) {
        self.store = store
        self.simulate = simulate
    }

    func process(_ id: Meeting.ID) {
        guard !queue.contains(id) else { return }
        queue.append(id)
        store.update(id) { $0.status = .processing(.transcribing) }
        guard !isRunning else { return }
        isRunning = true
        Task { @MainActor in
            while !queue.isEmpty {
                let next = queue.removeFirst()
                if simulate {
                    await simulateRun(next)
                } else {
                    await run(next)
                }
            }
            await transcriber.unload()
            await identifier.unload()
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
                }
                if let systemDiarization {
                    try await transcriber.fillGaps(in: &systemResults, url: systemURL, speech: systemDiarization.speechSpans)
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
                meeting.speakers = merged.speakers.isEmpty ? [me] : merged.speakers
                meeting.utterances = merged.utterances
                meeting.summary = meeting.utterances.isEmpty
                    ? "## No speech found\nThe recording didn't contain any speech VoiceNote could transcribe."
                    : """
                    ## Summary coming soon
                    The transcript is ready on the right. Click a speaker's name to rename them. AI summaries arrive in milestone 5.
                    """
                meeting.status = .ready
            }
        } catch {
            store.update(id) { $0.status = .failed("Transcription failed: \(error.localizedDescription)") }
        }
        detail[id] = nil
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
