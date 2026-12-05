import Foundation
import SpeakerKit
import WhisperKit

/// Wraps SpeakerKit (pyannote segmentation + speaker embeddings, on-device):
/// finds who spoke when in a track and gives each speaker a voiceprint.
final class SpeakerIdentifier {
    enum SpeakerIdentifierError: LocalizedError {
        case notLoaded

        var errorDescription: String? { "The speaker model isn't loaded." }
    }

    private var kit: SpeakerKit?

    /// Downloads (first time only, a few MB) and loads the speaker models next to the Whisper model.
    func load(progress: @escaping @Sendable (String) -> Void) async throws {
        guard kit == nil else { return }
        progress("Loading speaker model…")
        let config = PyannoteConfig(
            downloadBase: Transcriber.modelsDirectory.path,
            download: true,
            load: true,
            verbose: false,
            logLevel: .error
        )
        kit = try await SpeakerKit(config)
    }

    /// Where SpeakerKit keeps its models.
    static let modelsFolder = Transcriber.modelsDirectory
        .appendingPathComponent("models/argmaxinc/speakerkit-coreml", isDirectory: true)

    static var isInstalled: Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: modelsFolder.path)) ?? []).isEmpty
    }

    /// Downloads the models without loading them (first-run setup).
    static func download() async throws {
        let config = PyannoteConfig(downloadBase: Transcriber.modelsDirectory.path, download: true, load: false, verbose: false, logLevel: .error)
        _ = try await SpeakerKit(config)
    }

    static func delete() throws {
        if FileManager.default.fileExists(atPath: modelsFolder.path) { try FileManager.default.removeItem(at: modelsFolder) }
    }

    func diarize(_ url: URL) async throws -> DiarizationResult {
        guard let kit else { throw SpeakerIdentifierError.notLoaded }
        let samples = try AudioProcessor.loadAudioAsFloatArray(fromPath: url.path)
        return try await kit.diarize(audioArray: samples)
    }

    func unload() async {
        await kit?.unloadModels()
        kit = nil
    }
}

extension DiarizationResult {
    /// When anyone was talking, in seconds.
    var speechSpans: [(Double, Double)] {
        segments.map { (Double($0.startTime), Double($0.endTime)) }
    }

    /// Each speaker's voiceprint and talking time, for comparing across tracks.
    var voices: [SpeakerMatcher.Voice] {
        speakerCentroidEmbeddings.map { speaker, centroid in
            SpeakerMatcher.Voice(
                centroid: centroid,
                spans: segments.filter { $0.speaker.speakerId == speaker }.map { (Double($0.startTime), Double($0.endTime)) }
            )
        }
    }
}
