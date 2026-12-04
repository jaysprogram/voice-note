import AVFoundation
import os
import SpeakerKit
import WhisperKit

/// A stretch of speech with its time range in the recording, in seconds.
struct TranscriptSegment: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    /// Speaker number from diarization, local to the track it came from.
    var speaker: Int? = nil
}

/// Wraps WhisperKit: downloads the model once into Application Support (offline after that),
/// transcribes audio files into timestamped segments, and unloads to free memory for the summarizer.
final class Transcriber {
    enum Model: String {
        case small
        case largeV3Turbo = "large-v3-turbo"

        /// Folder suffix in the argmaxinc/whisperkit-coreml Hugging Face repo.
        var variant: String {
            switch self {
            case .small: "small"
            case .largeV3Turbo: "large-v3-v20240930_turbo_632MB"
            }
        }

        static var selected: Model {
            UserDefaults.standard.string(forKey: "asrModel").flatMap(Model.init) ?? .largeV3Turbo
        }
    }

    enum TranscriberError: LocalizedError {
        case notLoaded

        var errorDescription: String? { "The speech model isn't loaded." }
    }

    private static let log = Logger(subsystem: "VoiceNote", category: "Transcriber")

    static let modelsDirectory = URL.applicationSupportDirectory
        .appendingPathComponent("VoiceNote", isDirectory: true)
        .appendingPathComponent("Models", isDirectory: true)

    private var whisper: WhisperKit?
    private var loadedModel: Model?

    /// Downloads (first time only) and loads `model`. `progress` gets short status lines.
    func load(_ model: Model, progress: @escaping @Sendable (String) -> Void) async throws {
        if loadedModel == model, whisper != nil { return }
        await unload()

        let folder = try await modelFolder(for: model, progress: progress)
        progress("Loading speech model…")
        let config = WhisperKitConfig(
            modelFolder: folder.path,
            // Without this the tokenizer is fetched from Hugging Face on every load, which fails offline.
            tokenizerFolder: Self.modelsDirectory,
            verbose: false,
            logLevel: .error,
            prewarm: false,
            load: true,
            download: false
        )
        whisper = try await WhisperKit(config)
        loadedModel = model
    }

    /// WhisperKit's results with unreliable segments already removed. Kept in this form
    /// (with word timings) so speakers can be assigned word by word.
    func transcribeResults(_ url: URL) async throws -> [TranscriptionResult] {
        guard let whisper else { throw TranscriberError.notLoaded }
        let options = DecodingOptions(
            task: .transcribe,
            skipSpecialTokens: true,
            wordTimestamps: true,
            chunkingStrategy: .vad
        )
        let results = try await whisper.transcribe(audioPath: url.path, decodeOptions: options)
        let duration = (try? AVAudioFile(forReading: url)).map { Float($0.length) / Float($0.fileFormat.sampleRate) } ?? .infinity
        for result in results {
            result.segments = result.segments.compactMap { Self.reliable($0, audioDuration: duration) }
        }
        return results
    }

    func transcribe(_ url: URL) async throws -> [TranscriptSegment] {
        Self.segments(from: try await transcribeResults(url))
    }

    func unload() async {
        await whisper?.unloadModels()
        whisper = nil
        loadedModel = nil
    }

    /// Turns WhisperKit results into display segments. With a diarization, each Whisper segment is
    /// split wherever the speaker changes and tagged with that track's speaker number.
    static func segments(from results: [TranscriptionResult], diarization: DiarizationResult? = nil) -> [TranscriptSegment] {
        let segments: [TranscriptSegment]
        if let diarization {
            segments = diarization.addSpeakerInfo(to: results).flatMap { $0 }.compactMap { part in
                let text = cleanText(part.text)
                guard !text.isEmpty else { return nil }
                return TranscriptSegment(start: TimeInterval(part.startTime), end: TimeInterval(part.endTime), text: text, speaker: part.speaker.speakerId)
            }
        } else {
            segments = results.flatMap(\.segments).compactMap { segment in
                let text = cleanText(segment.text)
                guard !text.isEmpty else { return nil }
                return TranscriptSegment(start: TimeInterval(segment.start), end: TimeInterval(segment.end), text: text)
            }
        }
        return segments.sorted { $0.start < $1.start }
    }

    // MARK: - Helpers

    /// Drops what Whisper itself flags as unreliable: likely silence with low confidence
    /// (where it invents "Thank you." and friends), repetitive loops, and lines in the
    /// padding past the end of the audio.
    private static func reliable(_ segment: TranscriptionSegment, audioDuration: Float) -> TranscriptionSegment? {
        let wordCount = cleanText(segment.text).split(separator: " ").count
        let reason: String? =
            segment.noSpeechProb > 0.6 && segment.avgLogprob < -1 ? "likely silence" :
            segment.compressionRatio > 2.4 ? "repetitive" :
            segment.start >= audioDuration - 0.1 ? "past end of audio" :
            // Whisper's classic invented "you" stretched across a long quiet stretch.
            segment.end - segment.start > 3 && wordCount <= 2 ? "too few words for its length" : nil
        if let reason {
            log.debug("Dropped segment (\(reason, privacy: .public)) [\(segment.start)–\(segment.end)] noSpeech=\(segment.noSpeechProb) logprob=\(segment.avgLogprob) compression=\(segment.compressionRatio): \(segment.text, privacy: .private)")
            #if DEBUG
            if ProcessInfo.processInfo.environment["VOICENOTE_DEBUG_SEGMENTS"] != nil {
                print(String(format: "  dropped (%@) [%.2f–%.2f] noSpeech=%.2f logprob=%.2f compression=%.2f: %@", reason, segment.start, segment.end, segment.noSpeechProb, segment.avgLogprob, segment.compressionRatio, segment.text))
            }
            #endif
            return nil
        }
        var segment = segment
        segment.end = min(segment.end, audioDuration)
        return segment
    }

    /// Removes special tokens and sound annotations Whisper adds (`*laughs*`, `[Music]`, `(applause)`),
    /// and quotes wrapped around a whole line. Returns "" when nothing spoken is left.
    static func cleanText(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\*[^*]*\*|\[[^\]]*\]|\([^)]*\)"#, with: "", options: .regularExpression)
            // An annotation Whisper didn't close ("*Bangal").
            .replacingOccurrences(of: #"\*\S*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for (open, close) in [("\"", "\""), ("“", "”")] where text.count > 2 && text.hasPrefix(open) && text.hasSuffix(close) {
            let inner = text.dropFirst().dropLast()
            if !inner.contains(open) && !inner.contains(close) {
                text = String(inner).trimmingCharacters(in: .whitespaces)
            }
        }

        // A line of only punctuation ("...", "-") isn't speech.
        return text.contains(where: { $0.isLetter || $0.isNumber }) ? text : ""
    }

    /// Reuses a previous download when it's still on disk so transcription works offline.
    private func modelFolder(for model: Model, progress: @escaping @Sendable (String) -> Void) async throws -> URL {
        let key = "whisperModelFolder.\(model.variant)"
        if let saved = UserDefaults.standard.string(forKey: key),
           let contents = try? FileManager.default.contentsOfDirectory(atPath: saved), !contents.isEmpty {
            return URL(fileURLWithPath: saved, isDirectory: true)
        }

        progress("Downloading speech model…")
        let folder = try await WhisperKit.download(variant: model.variant, downloadBase: Self.modelsDirectory) { download in
            progress("Downloading speech model… \(Int(download.fractionCompleted * 100))%")
        }
        UserDefaults.standard.set(folder.path, forKey: key)
        return folder
    }
}
