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

        var displayName: String {
            switch self {
            case .small: "Whisper small"
            case .largeV3Turbo: "Whisper large-v3-turbo"
            }
        }
    }

    /// The language people speak in recordings: a Whisper language code, or nil to detect it.
    /// Defaults to the Mac's language when Whisper knows it, otherwise English.
    static var language: String? {
        let saved = UserDefaults.standard.string(forKey: "language") ?? defaultLanguage
        return saved == "auto" ? nil : saved
    }

    static var defaultLanguage: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return Constants.languageCodes.contains(code) ? code : "en"
    }

    /// Whisper's languages as (name, code), named in the Mac's language and sorted by name.
    static let languages: [(name: String, code: String)] = Constants.languageCodes
        .map { (name: Locale.current.localizedString(forLanguageCode: $0) ?? $0, code: $0) }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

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

        let folder = try await Self.download(model, progress: progress)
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
        let results = try await whisper.transcribe(audioPath: url.path, decodeOptions: Self.options())
        let duration = Self.duration(of: url)
        for result in results {
            result.segments = result.segments.compactMap { Self.reliable($0, audioDuration: duration) }
            #if DEBUG
            // VOICENOTE_SIMULATE_SKIP=15 mimics Whisper skipping the first 15 s, to test gap filling.
            if let skip = ProcessInfo.processInfo.environment["VOICENOTE_SIMULATE_SKIP"].flatMap(Float.init) {
                result.segments.removeAll { $0.start < skip }
            }
            #endif
        }
        return results
    }

    /// Whisper can skip a whole 30 s window it judges to be music or noise, and with its random
    /// retries that happens on some runs and not others. `speech` (from the speaker model) says when
    /// someone really was talking; any stretch of it Whisper left empty is transcribed again on its
    /// own, with the no-speech check off since speech is already confirmed.
    /// Returns how many gaps were filled.
    @discardableResult
    func fillGaps(in results: inout [TranscriptionResult], url: URL, speech: [(Double, Double)]) async throws -> Int {
        guard let whisper else { throw TranscriberError.notLoaded }
        let covered = results.flatMap(\.segments).map { (Double($0.start), Double($0.end)) }
        let gaps = Self.untranscribedSpeech(speech, covered: covered)
        let duration = Self.duration(of: url)

        for (start, end) in gaps {
            let from = max(0, start - 0.3), to = min(Double(duration), end + 0.3)
            let samples = try AudioProcessor.loadAudioAsFloatArray(fromPath: url.path, startTime: from, endTime: to)
            let options = Self.options(noSpeechThreshold: nil, chunking: to - from > 30 ? .vad : nil)
            for result in try await whisper.transcribe(audioArray: samples, decodeOptions: options) {
                result.segments = result.segments
                    .map { Self.shifted($0, by: Float(from)) }
                    .compactMap { Self.reliable($0, audioDuration: duration, speechConfirmed: true) }
                results.append(result)
            }
            Self.log.info("Re-transcribed a \(end - start, format: .fixed(precision: 1)) s gap at \(start, format: .fixed(precision: 1)) s")
        }
        return gaps.count
    }

    /// Removes short lines where the speaker model heard nobody at all: Whisper's stock phrases
    /// in silence ("Thank you.", "Bye."). Longer lines are kept, since the speaker model can miss
    /// quiet speech. Returns how many were removed.
    @discardableResult
    static func dropUnheard(_ results: [TranscriptionResult], speech: [(Double, Double)], maxWords: Int = 3) -> Int {
        var removed = 0
        for result in results {
            let before = result.segments.count
            result.segments.removeAll { segment in
                let words = cleanText(segment.text).split(separator: " ").count
                let start = Double(segment.start) - 0.3, end = Double(segment.end) + 0.3
                return words <= maxWords && !speech.contains { $0.0 < end && $0.1 > start }
            }
            removed += before - result.segments.count
        }
        return removed
    }

    /// Stretches of `speech` at least `minLength` long that no transcribed segment covers.
    static func untranscribedSpeech(_ speech: [(Double, Double)], covered: [(Double, Double)], minLength: Double = 2) -> [(Double, Double)] {
        // Brief pauses inside one turn shouldn't split a gap into pieces too short to transcribe.
        let turns = SpeakerMatcher.merge(speech.map { ($0.0, $0.1 + 0.75) }).map { ($0.0, $0.1 - 0.75) }
        let covered = SpeakerMatcher.merge(covered)
        var gaps: [(Double, Double)] = []
        for (start, end) in turns {
            var cursor = start
            for (coveredStart, coveredEnd) in covered where coveredEnd > cursor && coveredStart < end {
                if coveredStart - cursor >= minLength { gaps.append((cursor, coveredStart)) }
                cursor = max(cursor, coveredEnd)
            }
            if end - cursor >= minLength { gaps.append((cursor, end)) }
        }
        return gaps
    }

    private static func options(noSpeechThreshold: Float? = 0.6, chunking: ChunkingStrategy? = .vad) -> DecodingOptions {
        DecodingOptions(
            task: .transcribe,
            language: language,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            wordTimestamps: true,
            noSpeechThreshold: noSpeechThreshold,
            chunkingStrategy: chunking
        )
    }

    private static func duration(of url: URL) -> Float {
        (try? AVAudioFile(forReading: url)).map { Float($0.length) / Float($0.fileFormat.sampleRate) } ?? .infinity
    }

    /// Moves a segment transcribed from a slice of audio back to its place in the full recording.
    private static func shifted(_ segment: TranscriptionSegment, by offset: Float) -> TranscriptionSegment {
        var segment = segment
        segment.start += offset
        segment.end += offset
        segment.words = segment.words?.map { word in
            var word = word
            word.start += offset
            word.end += offset
            return word
        }
        return segment
    }

    func transcribe(_ url: URL) async throws -> [TranscriptSegment] {
        Self.segments(from: try await transcribeResults(url))
    }

    /// Transcribes a short live chunk (no word timings, for speed). Times are moved to `start`
    /// so they line up with the recording.
    func transcribe(samples: [Float], start: TimeInterval) async throws -> [TranscriptSegment] {
        guard let whisper else { throw TranscriberError.notLoaded }
        let options = DecodingOptions(task: .transcribe, language: Self.language, detectLanguage: Self.language == nil, skipSpecialTokens: true, chunkingStrategy: nil)
        let results = try await whisper.transcribe(audioArray: samples, decodeOptions: options)
        let duration = Float(samples.count) / 16_000
        for result in results {
            result.segments = result.segments
                .compactMap { Self.reliable($0, audioDuration: duration) }
                .map { Self.shifted($0, by: Float(start)) }
        }
        return Self.segments(from: results)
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
    /// (where it invents "Thank you." and friends; skipped when the speaker model confirmed
    /// speech), repetitive loops, and lines in the padding past the end of the audio.
    private static func reliable(_ segment: TranscriptionSegment, audioDuration: Float, speechConfirmed: Bool = false) -> TranscriptionSegment? {
        let wordCount = cleanText(segment.text).split(separator: " ").count
        let reason: String? =
            !speechConfirmed && segment.noSpeechProb > 0.6 && segment.avgLogprob < -1 ? "likely silence" :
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
            // Dialogue dash Whisper sometimes puts at the start of a line ("- Oh, true").
            .replacingOccurrences(of: #"^\s*[-–—]\s+"#, with: "", options: .regularExpression)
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

    /// Where `model` is on disk, if it has been downloaded.
    static func installedFolder(_ model: Model) -> URL? {
        guard let saved = UserDefaults.standard.string(forKey: "whisperModelFolder.\(model.variant)"),
              let contents = try? FileManager.default.contentsOfDirectory(atPath: saved), !contents.isEmpty else { return nil }
        return URL(fileURLWithPath: saved, isDirectory: true)
    }

    /// Deletes a downloaded model; it downloads again the next time it's needed.
    static func delete(_ model: Model) throws {
        if let folder = installedFolder(model) { try FileManager.default.removeItem(at: folder) }
        UserDefaults.standard.removeObject(forKey: "whisperModelFolder.\(model.variant)")
    }

    /// Reuses a previous download when it's still on disk so transcription works offline.
    static func download(_ model: Model, progress: @escaping @Sendable (String) -> Void) async throws -> URL {
        let key = "whisperModelFolder.\(model.variant)"
        if let folder = installedFolder(model) { return folder }

        progress("Downloading speech model…")
        let folder = try await WhisperKit.download(variant: model.variant, downloadBase: Self.modelsDirectory) { download in
            progress("Downloading speech model… \(Int(download.fractionCompleted * 100))%")
        }
        UserDefaults.standard.set(folder.path, forKey: key)
        return folder
    }
}
