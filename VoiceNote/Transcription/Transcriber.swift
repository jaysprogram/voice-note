import AVFoundation
import WhisperKit

/// A stretch of speech with its time range in the recording, in seconds.
struct TranscriptSegment: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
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

    func transcribe(_ url: URL) async throws -> [TranscriptSegment] {
        guard let whisper else { throw TranscriberError.notLoaded }
        let options = DecodingOptions(
            task: .transcribe,
            skipSpecialTokens: true,
            wordTimestamps: true,
            chunkingStrategy: .vad
        )
        let results = try await whisper.transcribe(audioPath: url.path, decodeOptions: options)
        let duration = (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.fileFormat.sampleRate } ?? .infinity
        return results
            .flatMap(\.segments)
            .compactMap(Self.segment)
            // Whisper sometimes invents a line ("Thank you.") in the padding past the end of the audio.
            .filter { $0.start < duration - 0.1 }
            .map { TranscriptSegment(start: $0.start, end: min($0.end, duration), text: $0.text) }
            .sorted { $0.start < $1.start }
    }

    func unload() async {
        await whisper?.unloadModels()
        whisper = nil
        loadedModel = nil
    }

    // MARK: - Helpers

    /// Drops what Whisper itself flags as unreliable: likely silence with low confidence
    /// (where it invents "Thank you." and friends) and repetitive loops.
    private static func segment(_ segment: TranscriptionSegment) -> TranscriptSegment? {
        if segment.noSpeechProb > 0.6 && segment.avgLogprob < -1 { return nil }
        if segment.compressionRatio > 2.4 { return nil }
        let text = cleanText(segment.text)
        guard !text.isEmpty else { return nil }
        return TranscriptSegment(start: TimeInterval(segment.start), end: TimeInterval(segment.end), text: text)
    }

    /// Removes special tokens and sound annotations Whisper adds (`*laughs*`, `[Music]`, `(applause)`),
    /// and quotes wrapped around a whole line. Returns "" when nothing spoken is left.
    static func cleanText(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\*[^*]*\*|\[[^\]]*\]|\([^)]*\)"#, with: "", options: .regularExpression)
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
