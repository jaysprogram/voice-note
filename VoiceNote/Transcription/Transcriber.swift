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
        case base
        case small
        case largeV3Turbo = "large-v3-turbo"

        /// Folder suffix in the argmaxinc/whisperkit-coreml Hugging Face repo.
        var variant: String {
            switch self {
            case .base: "openai_whisper-base"
            case .small: "openai_whisper-small"
            case .largeV3Turbo: "large-v3-v20240930_turbo_632MB"
            }
        }

        /// For the final transcript.
        static var selected: Model {
            UserDefaults.standard.string(forKey: "asrModel").flatMap(Model.init) ?? .largeV3Turbo
        }

        /// For the live transcript while recording, which runs the whole time.
        static var live: Model {
            UserDefaults.standard.string(forKey: "liveAsrModel").flatMap(Model.init) ?? .largeV3Turbo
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
    /// Words to expect, from `useHints`, given to Whisper as its prompt.
    private var promptTokens: [Int]?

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

    /// Names and terms Whisper should expect: the meeting title, the names given to speakers,
    /// and the capitalized words, acronyms and numbers in the notes. Whisper spells unfamiliar
    /// names by sound ("canon" for Cannon), and seeing the spelling in its prompt fixes most of that.
    /// Written as a short, properly capitalized list rather than the raw notes, because Whisper
    /// copies its prompt's style and lowercase shorthand would make the transcript lowercase too.
    static func hints(title: String?, notes: String, names: [String]) -> String? {
        var terms: [String] = []
        var seen: Set<String> = []
        var length = 0
        func add(_ term: String) {
            // Whisper keeps at most 223 prompt tokens; about 600 characters stays well inside that.
            guard term.count > 1, length + term.count < 600, seen.insert(term.lowercased()).inserted else { return }
            terms.append(term)
            length += term.count + 2
        }
        names.forEach(add)
        let words = notes.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" && $0 != "-" }
        for word in words {
            let word = String(word).trimmingCharacters(in: CharacterSet(charactersIn: "'’-"))
            if word.contains(where: { $0.isUppercase || $0.isNumber }) { add(word) }
        }

        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = [title, terms.joined(separator: ", ")].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")
    }

    /// Gives Whisper `hints` (see `hints(title:notes:names:)`) for everything transcribed next.
    func useHints(_ hints: String?) {
        guard let tokenizer = whisper?.tokenizer, let hints else {
            promptTokens = nil
            return
        }
        promptTokens = tokenizer.encode(text: " " + hints).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
    }

    /// WhisperKit's results with unreliable segments already removed. Kept in this form
    /// (with word timings) so speakers can be assigned word by word.
    func transcribeResults(_ url: URL) async throws -> [TranscriptionResult] {
        guard let whisper else { throw TranscriberError.notLoaded }
        let results = try await whisper.transcribe(audioPath: url.path, decodeOptions: options())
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
            let options = options(noSpeechThreshold: nil, chunking: to - from > 30 ? .vad : nil)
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

    private func options(noSpeechThreshold: Float? = 0.6, chunking: ChunkingStrategy? = .vad) -> DecodingOptions {
        DecodingOptions(
            task: .transcribe,
            skipSpecialTokens: true,
            wordTimestamps: true,
            promptTokens: promptTokens,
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
        let options = DecodingOptions(task: .transcribe, skipSpecialTokens: true, promptTokens: promptTokens, chunkingStrategy: nil)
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
        promptTokens = nil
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
