import AVFoundation

/// Records the mic and system audio side by side into a meeting folder as
/// `mic.caf` and `system.caf`. Keeping them separate means the mic track is always "Me".
final class AudioRecorder {
    static let micFile = "mic.caf"
    static let systemFile = "system.caf"

    private var micWriter: TrackWriter?
    private var systemWriter: TrackWriter?
    private var micCapture: MicCapture?
    private var systemTap: SystemAudioTap?

    /// Set when system audio couldn't start; recording continues with the mic only.
    private(set) var systemAudioError: Error?

    func start(in folder: URL) async throws {
        try await requestMicrophoneAccess()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let micWriter = try TrackWriter(url: folder.appendingPathComponent(Self.micFile))
        let micCapture = MicCapture()
        try micCapture.start(into: micWriter)
        self.micWriter = micWriter
        self.micCapture = micCapture

        systemAudioError = nil
        do {
            let systemWriter = try TrackWriter(url: folder.appendingPathComponent(Self.systemFile))
            let systemTap = SystemAudioTap()
            do {
                try systemTap.start(into: systemWriter)
            } catch {
                systemWriter.finish()
                try? FileManager.default.removeItem(at: systemWriter.url)
                throw error
            }
            self.systemWriter = systemWriter
            self.systemTap = systemTap
        } catch {
            systemAudioError = error
        }

        // Writers start paused; release them together so both files share time zero.
        isPaused = false
    }

    var isPaused: Bool {
        get { micWriter?.isPaused ?? false }
        set {
            micWriter?.isPaused = newValue
            systemWriter?.isPaused = newValue
        }
    }

    var micLevel: Float { micWriter?.level ?? 0 }
    var systemLevel: Float { systemWriter?.level ?? 0 }
    var systemHasSignal: Bool { systemWriter?.hasSignal ?? false }

    func stop() {
        micCapture?.stop()
        systemTap?.stop()
        micWriter?.finish()
        systemWriter?.finish()
        micCapture = nil
        systemTap = nil
        micWriter = nil
        systemWriter = nil
    }

    private func requestMicrophoneAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .audio) { return }
        default:
            break
        }
        throw RecordingError.microphoneDenied
    }
}
