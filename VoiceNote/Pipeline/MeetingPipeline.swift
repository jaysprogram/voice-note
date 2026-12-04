import Foundation

/// Post-recording pipeline: transcribe → identify speakers → summarize.
/// For now it only walks through the stages so the UI can be exercised;
/// WhisperKit, FluidAudio and MLX are wired in during milestones 3–5.
final class MeetingPipeline {
    private let store: MeetingStore

    init(store: MeetingStore) {
        self.store = store
    }

    func process(_ id: Meeting.ID) {
        Task { @MainActor in
            for stage in ProcessingStage.allCases {
                store.update(id) { $0.status = .processing(stage) }
                try? await Task.sleep(for: .seconds(1.2))
            }
            store.update(id) {
                $0.summary = """
                ## Summary not available yet
                The audio is saved (use **⋯ → Show Audio in Finder**), but transcription and summarization aren't connected yet. They arrive in milestones 3–5.
                """
                $0.status = .ready
            }
        }
    }
}
