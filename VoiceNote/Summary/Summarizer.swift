import Foundation
import HuggingFace
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// Runs a small language model on-device with MLX to write meeting notes.
/// The model downloads once into Application Support and loads from disk after that.
final class Summarizer {
    /// Measured on an M-series MacBook with 16 GB (sample meeting; ~14k-token transcript):
    /// Gemma 4 E4B got every fact, 17 s and 4.9 GB peak on the long one in a single pass;
    /// Qwen3-4B missed one item, 55 s (in parts) and 3.5 GB peak.
    /// On a 95-minute Supreme Court argument (~25k tokens), Gemma in one pass took 40 s at a
    /// 6.1 GB peak and got the legal details right; summarizing in parts took 109 s and garbled them.
    enum Model: String, CaseIterable, Identifiable {
        case gemma4_e4b = "mlx-community/gemma-4-e4b-it-4bit"
        case qwen3_4b = "mlx-community/Qwen3-4B-4bit"
        case qwen3_8b = "mlx-community/Qwen3-8B-4bit"

        var id: String { rawValue }

        static let `default` = Model.gemma4_e4b

        static var selected: Model {
            UserDefaults.standard.string(forKey: "llmModel").flatMap(Model.init) ?? .default
        }

        var displayName: String {
            switch self {
            case .gemma4_e4b: "Gemma 4 E4B (best, ~4.8 GB)"
            case .qwen3_4b: "Qwen3 4B (lighter, ~2.1 GB)"
            case .qwen3_8b: "Qwen3 8B (~4.6 GB, slower)"
            }
        }

        /// Largest transcript (in estimated tokens) summarized in a single pass; longer ones
        /// are summarized in parts. A single pass gives clearly better summaries, so this is as
        /// high as memory allows: ~32k tokens is about two hours of talk for Gemma.
        var singlePassTokens: Int {
            switch self {
            case .qwen3_4b, .qwen3_8b: 14_000
            case .gemma4_e4b: 32_000
            }
        }

        /// Qwen3 "thinks" out loud by default; notes don't need it and it doubles the wait.
        var additionalContext: [String: any Sendable]? {
            switch self {
            case .qwen3_4b, .qwen3_8b: ["enable_thinking": false]
            case .gemma4_e4b: nil
            }
        }
    }

    enum SummarizerError: LocalizedError {
        case notLoaded

        var errorDescription: String? { "The summary model isn't loaded." }
    }

    static let modelsDirectory = Transcriber.modelsDirectory.appendingPathComponent("llm", isDirectory: true)

    private var container: ModelContainer?
    private var loadedModel: Model?

    init() {
        // Keep MLX from holding on to freed GPU buffers; the Mac shares this memory with everything else.
        MLX.GPU.set(cacheLimit: 256 * 1024 * 1024)
    }

    func load(_ model: Model, progress: @escaping @Sendable (String) -> Void) async throws {
        if loadedModel == model, container != nil { return }
        unload()

        let folder = try await Self.download(model, progress: progress)
        progress("Loading summary model…")
        container = try await LLMModelFactory.shared.loadContainer(from: folder, using: #huggingFaceTokenizerLoader())
        loadedModel = model
    }

    /// Generates a reply to `prompt` under `instructions`, calling `onText` with the text so far.
    func generate(
        instructions: String,
        prompt: String,
        maxTokens: Int = 1_500,
        onText: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> String {
        guard let container, let loadedModel else { throw SummarizerError.notLoaded }
        let session = ChatSession(
            container,
            instructions: instructions,
            generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0.3, topP: 0.9, repetitionPenalty: 1.05),
            additionalContext: loadedModel.additionalContext
        )

        var output = ""
        var lastUpdate = Date.distantPast
        for try await chunk in session.streamResponse(to: prompt) {
            output += chunk
            // Redrawing on every token is wasteful; ~10 updates a second reads as live.
            if Date.now.timeIntervalSince(lastUpdate) > 0.1 {
                lastUpdate = .now
                let text = output
                await onText(text)
            }
        }
        let text = output
        await onText(text)
        return output
    }

    func unload() {
        container = nil
        loadedModel = nil
        MLX.GPU.clearCache()
    }

    /// Where `model` is on disk, if it has been downloaded.
    static func installedFolder(_ model: Model) -> URL? {
        guard let saved = UserDefaults.standard.string(forKey: "llmModelFolder.\(model.rawValue)"),
              FileManager.default.fileExists(atPath: URL(fileURLWithPath: saved).appendingPathComponent("config.json").path) else { return nil }
        return URL(fileURLWithPath: saved, isDirectory: true)
    }

    /// The model's whole Hugging Face cache folder (the snapshot links into its blobs).
    static func cacheFolder(_ model: Model) -> URL {
        modelsDirectory.appendingPathComponent("models--" + model.rawValue.replacingOccurrences(of: "/", with: "--"), isDirectory: true)
    }

    /// Deletes a downloaded model; it downloads again the next time it's needed.
    static func delete(_ model: Model) throws {
        if FileManager.default.fileExists(atPath: cacheFolder(model).path) {
            try FileManager.default.removeItem(at: cacheFolder(model))
        }
        UserDefaults.standard.removeObject(forKey: "llmModelFolder.\(model.rawValue)")
    }

    /// Reuses a previous download when it's still on disk so summaries work offline.
    static func download(_ model: Model, progress: @escaping @Sendable (String) -> Void) async throws -> URL {
        let key = "llmModelFolder.\(model.rawValue)"
        if let folder = installedFolder(model) { return folder }

        progress("Downloading summary model…")
        let hub = HubClient(cache: HubCache(cacheDirectory: Self.modelsDirectory))
        let downloader: any Downloader = #hubDownloader(hub)
        let folder = try await downloader.download(
            id: model.rawValue,
            revision: nil,
            matching: ["*.safetensors", "*.json", "*.jinja", "*.txt", "*.model"],
            useLatest: false
        ) { download in
            progress("Downloading summary model… \(Int(download.fractionCompleted * 100))%")
        }
        UserDefaults.standard.set(folder.path, forKey: key)
        return folder
    }
}
