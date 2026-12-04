import Accelerate
import Foundation

/// Cuts a live 16 kHz audio stream into speech chunks at natural pauses, so each chunk can be
/// transcribed on its own while recording continues. Silence between chunks is skipped.
struct LiveChunker {
    struct Chunk: Equatable {
        var samples: [Float]
        /// Seconds from the start of the recording to the first sample.
        var start: TimeInterval
    }

    static let sampleRate = 16_000.0
    static let frameLength = 480 // 30 ms

    /// A pause this long ends a chunk.
    var pauseToCut: TimeInterval = 0.7
    /// Once a chunk is this long, a short breath is enough to end it, so continuous talk
    /// (lectures, videos, people talking over each other) still shows up every few seconds.
    var longChunk: TimeInterval = 4
    var shortPauseToCut: TimeInterval = 0.25
    /// Talking this long without even a breath is cut anyway.
    var maxChunk: TimeInterval = 8
    /// Less speech than this is a cough or a click, not worth transcribing.
    var minSpeech: TimeInterval = 0.4
    /// Audio kept from just before speech starts, so the first syllable isn't clipped.
    var preRoll: TimeInterval = 0.25

    /// True while someone is talking (for the typing indicator).
    private(set) var isSpeaking = false

    private var position = 0 // samples consumed so far
    private var pending: [Float] = [] // samples not yet a full frame
    private var history: [Float] = [] // recent silence, for pre-roll
    private var chunk: [Float] = []
    private var chunkStart = 0
    private var speechFrames = 0
    private var silentFrames = 0
    private var recentLevels: [Float] = [] // dBFS of the last few seconds of frames

    /// Feeds newly recorded samples; returns any chunks that are now complete.
    mutating func append(_ samples: [Float]) -> [Chunk] {
        pending += samples
        var finished: [Chunk] = []
        let frame = Self.frameLength
        while pending.count >= frame {
            let frameSamples = Array(pending.prefix(frame))
            pending.removeFirst(frame)
            if let chunk = process(frameSamples) { finished.append(chunk) }
            position += frame
        }
        return finished
    }

    /// Ends the stream; returns the chunk in progress if it holds enough speech.
    mutating func finish() -> Chunk? {
        defer { reset() }
        return hasEnoughSpeech ? Chunk(samples: chunk, start: Double(chunkStart) / Self.sampleRate) : nil
    }

    private mutating func process(_ frame: [Float]) -> Chunk? {
        let loud = isSpeech(frame)
        let inChunk = !chunk.isEmpty

        if !inChunk {
            guard loud else {
                history += frame
                let keep = Int(preRoll * Self.sampleRate)
                if history.count > keep { history.removeFirst(history.count - keep) }
                return nil
            }
            chunkStart = position - history.count
            chunk = history + frame
            history = []
            speechFrames = 1
            silentFrames = 0
            isSpeaking = true
            return nil
        }

        chunk += frame
        if loud {
            speechFrames += 1
            silentFrames = 0
        } else {
            silentFrames += 1
        }

        let pause = Double(silentFrames * Self.frameLength) / Self.sampleRate
        let length = Double(chunk.count) / Self.sampleRate
        if pause >= (length >= longChunk ? shortPauseToCut : pauseToCut) {
            isSpeaking = false
            return cut()
        }
        if length >= maxChunk {
            return cut()
        }
        return nil
    }

    private var hasEnoughSpeech: Bool {
        Double(speechFrames * Self.frameLength) / Self.sampleRate >= minSpeech
    }

    private mutating func cut() -> Chunk? {
        let result = hasEnoughSpeech ? Chunk(samples: chunk, start: Double(chunkStart) / Self.sampleRate) : nil
        // After a forced cut mid-speech, the next loud frame starts the next chunk.
        isSpeaking = silentFrames == 0
        chunk = []
        speechFrames = 0
        silentFrames = 0
        return result
    }

    private mutating func reset() {
        pending = []
        history = []
        recentLevels = []
        chunk = []
        speechFrames = 0
        silentFrames = 0
        isSpeaking = false
    }

    /// Loudness-based speech detection that adapts to the room: a frame is speech when it is
    /// clearly louder than the background. The background is the quietest frame of the last
    /// 3 seconds; speech always has short gaps between words, so this follows the room's noise
    /// without being raised by the talking itself.
    private mutating func isSpeech(_ frame: [Float]) -> Bool {
        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(frame.count))
        let decibels = 20 * log10(max(rms, 1e-7))
        recentLevels.append(decibels)
        if recentLevels.count > 100 { recentLevels.removeFirst() }
        let background = recentLevels.min() ?? decibels
        return decibels > max(background + 10, -55)
    }
}
