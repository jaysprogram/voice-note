import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            ModelSettings()
                .tabItem { Label("Models", systemImage: "cpu") }
        }
        .frame(width: 540)
    }
}

private struct GeneralSettings: View {
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting
    @AppStorage("language") private var language = Transcriber.defaultLanguage
    @AppStorage(RecordingOverlayController.enabledKey) private var showOverlay = true
    @AppStorage(EdgeStylePicker.key) private var edgeStyle = "rim"

    var body: some View {
        Form {
            Section {
                Picker("Default template", selection: $template) {
                    ForEach(MeetingTemplate.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show a recording indicator on the screen edge", isOn: $showOverlay)
                Picker("Edge style", selection: $edgeStyle) {
                    ForEach(EdgeStylePicker.styles, id: \.0) { Text($0.1).tag($0.0) }
                }
                .disabled(!showOverlay)
                Picker("Spoken language", selection: $language) {
                    Text("Detect automatically").tag("auto")
                    Divider()
                    ForEach(Transcriber.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
            } header: {
                Text("Recording")
            } footer: {
                Text("Choosing the language is more accurate than detecting it, especially for the live transcript. Summaries are written in the language of the transcript.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ModelSettings: View {
    @AppStorage("asrModel") private var asrModel = Transcriber.Model.largeV3Turbo.rawValue
    @AppStorage("llmModel") private var llmModel = Summarizer.Model.default.rawValue
    @Environment(ModelManager.self) private var models
    @Environment(MeetingPipeline.self) private var pipeline
    @Environment(RecordingController.self) private var recorder

    var body: some View {
        Form {
            Section {
                Picker("Transcription", selection: $asrModel) {
                    Text("Whisper large-v3-turbo (best)").tag(Transcriber.Model.largeV3Turbo.rawValue)
                    Text("Whisper small (faster, less accurate)").tag(Transcriber.Model.small.rawValue)
                }
                Picker("Summaries", selection: $llmModel) {
                    ForEach(Summarizer.Model.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
            } header: {
                Text("Models in use")
            }

            Section {
                ForEach(ModelManager.Model.all) { model in
                    ModelRow(model: model, inUse: ModelManager.required.contains(model), canDelete: !isBusy)
                }
            } header: {
                Text("On this Mac")
            } footer: {
                Text("\(ByteCountFormatter.string(fromByteCount: models.totalSize, countStyle: .file)) used. Everything runs on this Mac; models download once and work offline after that. A deleted model downloads again when it's needed.\(isBusy ? " Models can't be deleted while recording or processing." : "")")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { models.refresh() }
    }

    private var isBusy: Bool { pipeline.isRunning || recorder.isActive }
}

private struct ModelRow: View {
    let model: ModelManager.Model
    let inUse: Bool
    let canDelete: Bool
    @Environment(ModelManager.self) private var models
    @State private var confirmingDelete = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(model.name)
                    if inUse {
                        Text("In use")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(models.errors[model] == nil ? Theme.textTertiary : Theme.recording)
                    .lineLimit(1)
            }
            Spacer()
            if models.downloading[model] != nil {
                ProgressView().controlSize(.small)
            } else if models.isInstalled(model) {
                Button(role: .destructive) { confirmingDelete = true } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(!canDelete)
                .help("Delete this model")
            } else {
                Button("Download") { Task { await models.download(model) } }
                    .controlSize(.small)
            }
        }
        .confirmationDialog("Delete \(model.name)?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { models.delete(model) }
        } message: {
            Text(inUse ? "It's in use and will download again the next time it's needed." : "You can download it again later.")
        }
    }

    private var status: String {
        if let error = models.errors[model] { return error }
        if let progress = models.downloading[model] { return progress }
        if let size = models.sizes[model] {
            return "\(model.purpose) · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
        }
        return "\(model.purpose) · Not downloaded (\(ByteCountFormatter.string(fromByteCount: model.downloadSize, countStyle: .file)))"
    }
}
