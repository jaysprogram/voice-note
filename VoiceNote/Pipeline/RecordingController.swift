import Foundation
import Observation

/// Drives the bottom recording bar: starts and stops the `AudioRecorder`, feeds the level
/// meters, and hands finished recordings to the `MeetingPipeline`.
/// With `simulateAudio` (demo mode and screenshots) the meters are faked and nothing touches the mic.
@Observable
final class RecordingController {
    enum State { case idle, starting, recording, paused }

    static let meterBars = 28

    private(set) var state: State = .idle
    private(set) var elapsed: TimeInterval = 0
    private(set) var micLevels = [Float](repeating: 0, count: meterBars)
    private(set) var systemLevels = [Float](repeating: 0, count: meterBars)
    private(set) var meetingID: Meeting.ID?
    /// Shown on the System meter when system audio couldn't be captured.
    private(set) var systemAudioWarning: String?
    /// Shown as an alert when recording can't start at all.
    var errorMessage: String?
    /// Someone is talking on that track right now (typing indicator in the transcript).
    private(set) var micSpeaking = false
    private(set) var systemSpeaking = false

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private let pipeline: MeetingPipeline
    @ObservationIgnored private let audio = AudioRecorder()
    @ObservationIgnored private let simulateAudio: Bool
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var phase: Double = 0
    // Elapsed time comes from the clock (timers drift): finished segments plus the running one.
    @ObservationIgnored private var recordedBeforePause: TimeInterval = 0
    @ObservationIgnored private var segmentStart: Date?
    @ObservationIgnored private var live: LiveTranscriber?
    @ObservationIgnored private var liveMic: [TranscriptSegment] = []
    @ObservationIgnored private var liveSystem: [TranscriptSegment] = []
    @ObservationIgnored private let othersID = UUID()

    /// How long to wait for any non-zero system audio before suspecting a missing permission.
    private static let silentSystemAudioGrace: TimeInterval = 20

    init(store: MeetingStore, pipeline: MeetingPipeline, simulateAudio: Bool = false) {
        self.store = store
        self.pipeline = pipeline
        self.simulateAudio = simulateAudio
    }

    var isActive: Bool { state == .recording || state == .paused }

    func start(template: MeetingTemplate, title: String? = nil) {
        guard state == .idle else { return }
        state = .starting
        let id = store.create(template: template, title: title)

        Task { @MainActor in
            if !simulateAudio {
                let live = LiveTranscriber()
                do {
                    try await audio.start(in: store.folder(for: id)) { track, samples in
                        live.append(samples, track: track)
                    }
                } catch {
                    state = .idle
                    store.delete(id)
                    errorMessage = error.localizedDescription
                    return
                }
                liveMic = []
                liveSystem = []
                live.start { [weak self] line in self?.addLiveLine(line, to: id) }
                self.live = live
            }
            systemAudioWarning = audio.systemAudioError.map {
                "System audio isn't being recorded: \($0.localizedDescription) Recording the mic only."
            }
            meetingID = id
            elapsed = 0
            recordedBeforePause = 0
            segmentStart = .now
            state = .recording
            startTimer()
        }
    }

    func togglePause() {
        switch state {
        case .recording:
            recordedBeforePause += Date.now.timeIntervalSince(segmentStart ?? .now)
            segmentStart = nil
            state = .paused
        case .paused:
            segmentStart = .now
            state = .recording
        case .idle, .starting:
            return
        }
        audio.isPaused = state == .paused
    }

    func stop() {
        guard isActive, let id = meetingID else { return }
        timer?.invalidate()
        timer = nil
        if !simulateAudio { audio.stop() }
        state = .idle
        meetingID = nil
        systemAudioWarning = nil
        micSpeaking = false
        systemSpeaking = false
        micLevels = micLevels.map { _ in 0 }
        systemLevels = systemLevels.map { _ in 0 }
        store.update(id) {
            $0.duration = elapsed
            $0.status = .processing(.transcribing)
        }
        // Free the live model before the final pass loads its own.
        let live = self.live
        self.live = nil
        Task { @MainActor in
            await live?.stop()
            pipeline.process(id)
        }
    }

    /// Adds a live line and rebuilds the live transcript with the same merge as the final pass,
    /// so a mic line that turns out to echo a call line is removed when that call line arrives.
    private func addLiveLine(_ line: LiveTranscriber.Line, to id: Meeting.ID) {
        guard meetingID == id else { return }
        switch line.track {
        case .mic: liveMic.append(line.segment)
        case .system: liveSystem.append(line.segment)
        }
        store.update(id) { meeting in
            let me = meeting.speakers.first(where: \.isMe) ?? .me()
            let merged = TranscriptMerger.merge(mic: liveMic, system: liveSystem, me: me)
            // Names typed into the notes while recording are fixed from then on.
            let corrector = meeting.nameCorrector
            // Voices aren't told apart until the final pass, so everyone on the call is "Others".
            meeting.utterances = merged.utterances.map { utterance in
                var utterance = utterance
                utterance.isLive = true
                utterance.text = corrector.correct(utterance.text)
                if utterance.speakerID != me.id { utterance.speakerID = othersID }
                return utterance
            }
            let hasOthers = meeting.utterances.contains { $0.speakerID == othersID }
            meeting.speakers = [me] + (hasOthers ? [Speaker(id: othersID, name: "Others", colorIndex: 0)] : [])
        }
    }

    private func startTimer() {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard state == .recording else {
            push(0, into: &micLevels)
            push(0, into: &systemLevels)
            return
        }
        let previousSecond = Int(elapsed)
        elapsed = recordedBeforePause + Date.now.timeIntervalSince(segmentStart ?? .now)
        if Int(elapsed) != previousSecond, let id = meetingID {
            store.update(id) { $0.duration = elapsed }
        }

        if !simulateAudio, systemAudioWarning == nil, elapsed > Self.silentSystemAudioGrace, !audio.systemHasSignal {
            systemAudioWarning = "No system audio has come through yet. If something is playing, allow VoiceNote in System Settings → Privacy & Security → Screen & System Audio Recording, then start a new recording."
        }

        if let live {
            let mic = live.isSpeaking(.mic), system = live.isSpeaking(.system)
            if mic != micSpeaking { micSpeaking = mic }
            if system != systemSpeaking { systemSpeaking = system }
        }

        if simulateAudio {
            phase += 0.35
            push(Float(abs(sin(phase)) * Double.random(in: 0.3...1)), into: &micLevels)
            push(Float(abs(cos(phase * 0.7)) * Double.random(in: 0.1...0.8)), into: &systemLevels)
            systemSpeaking = true // demo: show the typing indicator
        } else {
            push(audio.micLevel, into: &micLevels)
            push(audio.systemLevel, into: &systemLevels)
        }
    }

    private func push(_ level: Float, into levels: inout [Float]) {
        levels.removeFirst()
        levels.append(level)
    }
}
