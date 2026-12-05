import Foundation
import os

/// Transcribes the mic and system tracks while recording. Each track is cut into chunks at
/// natural pauses (`LiveChunker`) and the chunks are transcribed one at a time in the order
/// they finish, so lines appear a second or two after someone stops talking.
/// The accurate final pass replaces this text when recording stops.
final class LiveTranscriber {
    typealias Track = AudioRecorder.Track

    struct Line {
        var track: Track
        var segment: TranscriptSegment
    }

    private struct Chunkers {
        var mic = LiveChunker()
        var system = LiveChunker()

        subscript(track: Track) -> LiveChunker {
            get { track == .mic ? mic : system }
            set { if track == .mic { mic = newValue } else { system = newValue } }
        }
    }

    private let transcriber = Transcriber()
    private let chunkers = OSAllocatedUnfairLock(initialState: Chunkers())
    private let chunks: AsyncStream<(Track, LiveChunker.Chunk)>
    private let continuation: AsyncStream<(Track, LiveChunker.Chunk)>.Continuation
    private var worker: Task<Void, Never>?
    private let log = Logger(subsystem: "VoiceNote", category: "LiveTranscriber")

    init() {
        (chunks, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    /// Loads the speech model and starts transcribing chunks as they arrive. `hints` is asked
    /// before each chunk, so names typed into the notes while recording help from then on.
    func start(hints: @escaping @MainActor () -> String?, onLine: @escaping @MainActor (Line) -> Void) {
        worker = Task { [transcriber, chunks, log] in
            do {
                try await transcriber.load(.live) { _ in }
            } catch {
                log.error("Live transcription unavailable: \(error.localizedDescription)")
                return
            }
            for await (track, chunk) in chunks {
                guard !Task.isCancelled else { break }
                transcriber.useHints(await hints())
                do {
                    for segment in try await transcriber.transcribe(samples: chunk.samples, start: chunk.start) {
                        await onLine(Line(track: track, segment: segment))
                    }
                } catch {
                    log.error("Live chunk failed: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Called on the capture threads with each block of recorded 16 kHz audio.
    func append(_ samples: [Float], track: Track) {
        let finished = chunkers.withLock { $0[track].append(samples) }
        for chunk in finished { continuation.yield((track, chunk)) }
    }

    /// Whether someone is talking on `track` right now (for the typing indicator).
    func isSpeaking(_ track: Track) -> Bool {
        chunkers.withLock { $0[track].isSpeaking }
    }

    #if DEBUG
    /// Transcribes everything still pending, including the chunk in progress, then frees the model.
    func finishAll() async {
        let last = chunkers.withLock { chunkers -> [(Track, LiveChunker.Chunk)] in
            [Track.mic, .system].compactMap { track in chunkers[track].finish().map { (track, $0) } }
        }
        for item in last { continuation.yield(item) }
        continuation.finish()
        await worker?.value
        await transcriber.unload()
    }
    #endif

    /// Stops transcribing and frees the model. Chunks still waiting are dropped:
    /// the final pass is about to transcribe everything properly.
    func stop() async {
        continuation.finish()
        worker?.cancel()
        await worker?.value
        await transcriber.unload()
    }
}
