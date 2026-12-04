import Accelerate
import AVFoundation
import os

/// Converts incoming audio to 16 kHz mono Float32 (the format Whisper expects), appends it
/// to a CAF file as it arrives (so a crash keeps everything recorded so far), and tracks
/// the current input level for the meters.
final class TrackWriter {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    let url: URL
    /// Receives each block of converted 16 kHz samples as it's written (for live transcription).
    /// Set before capture starts; called on the capture thread.
    var onSamples: (([Float]) -> Void)?
    private let file: AVAudioFile
    private var converter: AVAudioConverter?
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let log = Logger(subsystem: "VoiceNote", category: "TrackWriter")

    private struct State {
        var level: Float = 0
        // Starts paused so several tracks can be released at the same instant and stay aligned.
        var isPaused = true
        var isClosed = false
        var hasSignal = false
    }

    init(url: URL) throws {
        self.url = url
        file = try AVAudioFile(forWriting: url, settings: Self.format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// 0…1, roughly perceptual (−55 dB … −5 dB).
    var level: Float { state.withLock { $0.level } }

    var isPaused: Bool {
        get { state.withLock { $0.isPaused } }
        set { state.withLock { $0.isPaused = newValue; $0.level = 0 } }
    }

    /// False while every sample so far has been exactly zero, which is what a Core Audio tap
    /// delivers when System Audio Recording permission is missing.
    var hasSignal: Bool { state.withLock { $0.hasSignal } }

    /// Called on the capture thread. Buffers that arrive while paused are dropped.
    func append(_ buffer: AVAudioPCMBuffer) {
        let skip = state.withLock { $0.isPaused || $0.isClosed }
        guard !skip, let converted = convert(buffer) else { return }
        do {
            try file.write(from: converted)
        } catch {
            log.error("Write failed for \(self.url.lastPathComponent): \(error.localizedDescription)")
        }
        if let onSamples, let samples = converted.floatChannelData?[0] {
            onSamples(Array(UnsafeBufferPointer(start: samples, count: Int(converted.frameLength))))
        }
        let (level, isNonZero) = Self.level(of: converted)
        state.withLock {
            $0.level = level
            $0.hasSignal = $0.hasSignal || isNonZero
        }
    }

    /// Call once capture has stopped delivering buffers.
    func finish() {
        state.withLock { $0.isClosed = true; $0.level = 0 }
        file.close()
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: Self.format)
            converter?.downmix = true
        }
        guard let converter else { return nil }

        let ratio = Self.format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return nil }

        var consumed = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return output
    }

    private static func level(of buffer: AVAudioPCMBuffer) -> (level: Float, isNonZero: Bool) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return (0, false) }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
        let decibels = 20 * log10(max(rms, 1e-6))
        return (min(max((decibels + 55) / 50, 0), 1), rms > 0)
    }
}

enum RecordingError: LocalizedError {
    case microphoneDenied
    case noMicrophone
    case coreAudio(String, OSStatus)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Microphone access is turned off. Turn it on in System Settings → Privacy & Security → Microphone."
        case .noMicrophone:
            "No microphone was found."
        case .coreAudio(let step, let status):
            "Couldn't \(step) (Core Audio error \(status))."
        }
    }
}
