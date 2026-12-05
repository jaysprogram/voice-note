import Foundation
import Observation

/// The on-device models: which are downloaded, how much space each takes, and downloading or
/// deleting them. Used by Settings and first-run setup; the pipeline also downloads whatever
/// it needs on first use, so nothing here is required.
@MainActor
@Observable
final class ModelManager {
    enum Model: Hashable, Identifiable {
        case speech(Transcriber.Model)
        case speakers
        case summary(Summarizer.Model)

        static let all: [Model] = [
            .speech(.largeV3Turbo), .speech(.small),
            .speakers,
            .summary(.gemma4_e4b), .summary(.qwen3_4b), .summary(.qwen3_8b),
        ]

        var id: String {
            switch self {
            case .speech(let model): "speech.\(model.rawValue)"
            case .speakers: "speakers"
            case .summary(let model): "summary.\(model.rawValue)"
            }
        }

        var name: String {
            switch self {
            case .speech(let model): model.displayName
            case .speakers: "Speaker identification"
            case .summary(let model): model.displayName.replacingOccurrences(of: #" \(.*\)"#, with: "", options: .regularExpression)
            }
        }

        var purpose: String {
            switch self {
            case .speech: "Speech to text"
            case .speakers: "Tells voices apart"
            case .summary: "Writes summaries"
            }
        }

        /// Download size, for showing before it's downloaded.
        var downloadSize: Int64 {
            let megabytes: Int64 = switch self {
            case .speech(.largeV3Turbo): 630
            case .speech(.small): 480
            case .speakers: 11
            case .summary(.gemma4_e4b): 4_800
            case .summary(.qwen3_4b): 2_100
            case .summary(.qwen3_8b): 4_600
            }
            return megabytes * 1_000_000
        }

        /// Where it is on disk, when downloaded.
        fileprivate var folder: URL? {
            switch self {
            case .speech(let model): Transcriber.installedFolder(model)
            case .speakers: SpeakerIdentifier.isInstalled ? SpeakerIdentifier.modelsFolder : nil
            case .summary(let model): Summarizer.installedFolder(model).map { _ in Summarizer.cacheFolder(model) }
            }
        }
    }

    /// The models recording and summarizing use with the current settings.
    static var required: [Model] {
        [.speech(Transcriber.Model.selected), .speakers, .summary(Summarizer.Model.selected)]
    }

    /// Bytes on disk for each downloaded model; models not downloaded are missing.
    private(set) var sizes: [Model: Int64] = [:]
    /// Status of downloads in progress ("Downloading speech model… 42%").
    private(set) var downloading: [Model: String] = [:]
    private(set) var errors: [Model: String] = [:]

    init() {
        refresh()
    }

    func isInstalled(_ model: Model) -> Bool { sizes[model] != nil }

    var totalSize: Int64 { sizes.values.reduce(0, +) }

    /// Measures what's on disk (in the background; folders can hold thousands of files).
    func refresh() {
        let folders = Model.all.compactMap { model in model.folder.map { (model, $0) } }
        Task {
            let sizes = await Task.detached { Dictionary(uniqueKeysWithValues: folders.map { ($0.0, Self.size(of: $0.1)) }) }.value
            self.sizes = sizes
        }
    }

    func download(_ model: Model) async {
        guard downloading[model] == nil else { return }
        downloading[model] = "Starting download…"
        errors[model] = nil
        let report: @Sendable (String) -> Void = { [weak self] status in
            Task { @MainActor in if self?.downloading[model] != nil { self?.downloading[model] = status } }
        }
        do {
            switch model {
            case .speech(let speech): _ = try await Transcriber.download(speech, progress: report)
            case .speakers: try await SpeakerIdentifier.download()
            case .summary(let summary): _ = try await Summarizer.download(summary, progress: report)
            }
        } catch {
            errors[model] = error.localizedDescription
        }
        downloading[model] = nil
        refresh()
    }

    func delete(_ model: Model) {
        do {
            switch model {
            case .speech(let speech): try Transcriber.delete(speech)
            case .speakers: try SpeakerIdentifier.delete()
            case .summary(let summary): try Summarizer.delete(summary)
            }
            errors[model] = nil
        } catch {
            errors[model] = error.localizedDescription
        }
        refresh()
    }

    /// Allocated size of the files in `folder`. Symbolic links (Hugging Face snapshots point
    /// into its blobs folder) aren't followed, so nothing is counted twice.
    nonisolated private static func size(of folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
