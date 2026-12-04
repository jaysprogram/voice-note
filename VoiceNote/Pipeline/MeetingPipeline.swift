import Foundation
import Observation

/// Post-recording pipeline: transcribe → identify speakers → summarize.
/// Meetings are processed one at a time so only one model is in memory.
/// Speaker identification (milestone 4) and summaries (milestone 5) are still to come.
@Observable
final class MeetingPipeline {
    /// Short status line per meeting, such as "Downloading speech model… 42%".
    private(set) var detail: [Meeting.ID: String] = [:]

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private let simulate: Bool
    @ObservationIgnored private let transcriber = Transcriber()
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
            isRunning = false
        }
    }

    @MainActor
    private func run(_ id: Meeting.ID) async {
        let folder = store.folder(for: id)
        let micURL = folder.appendingPathComponent(AudioRecorder.micFile)
        let systemURL = folder.appendingPathComponent(AudioRecorder.systemFile)
        let fileManager = FileManager.default

        do {
            try await transcriber.load(.selected) { [weak self] status in
                Task { @MainActor in self?.detail[id] = status }
            }

            detail[id] = "Transcribing your mic…"
            let mic = fileManager.fileExists(atPath: micURL.path) ? try await transcriber.transcribe(micURL) : []

            detail[id] = "Transcribing system audio…"
            let system = fileManager.fileExists(atPath: systemURL.path) ? try await transcriber.transcribe(systemURL) : []

            store.update(id) { meeting in
                let me = meeting.speakers.first(where: \.isMe) ?? .me()
                let others = meeting.speakers.first(where: { !$0.isMe }) ?? Speaker(name: "Others", colorIndex: 0)
                meeting.utterances = TranscriptMerger.merge(mic: mic, system: system, me: me.id, others: others.id)
                let hasOthers = meeting.utterances.contains { $0.speakerID == others.id }
                meeting.speakers = hasOthers ? [me, others] : [me]
                meeting.summary = meeting.utterances.isEmpty
                    ? "## No speech found\nThe recording didn't contain any speech VoiceNote could transcribe."
                    : """
                    ## Summary coming soon
                    The transcript is ready on the right. Speaker names arrive in milestone 4 and AI summaries in milestone 5.
                    """
                meeting.status = .ready
            }
        } catch {
            store.update(id) { $0.status = .failed("Transcription failed: \(error.localizedDescription)") }
        }
        detail[id] = nil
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
