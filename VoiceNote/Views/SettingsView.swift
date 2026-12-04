import SwiftUI

struct SettingsView: View {
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting
    @AppStorage("asrModel") private var asrModel = "large-v3-turbo"
    @AppStorage("llmModel") private var llmModel = "Qwen3-4B-Instruct-2507-4bit"

    var body: some View {
        Form {
            Section("Recording") {
                Picker("Default template", selection: $template) {
                    ForEach(MeetingTemplate.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Picker("Transcription model", selection: $asrModel) {
                    Text("Whisper small (fast, ~250 MB)").tag("small")
                    Text("Whisper large-v3-turbo (best, ~630 MB)").tag("large-v3-turbo")
                }
                Picker("Summary model", selection: $llmModel) {
                    Text("Qwen3 4B Instruct (~2.3 GB)").tag("Qwen3-4B-Instruct-2507-4bit")
                    Text("Qwen3 8B (~4.6 GB)").tag("Qwen3-8B-4bit")
                    Text("Gemma 3 12B (~7 GB, tight on 16 GB)").tag("gemma-3-12b-it-4bit")
                }
            } header: {
                Text("Models")
            } footer: {
                Text("Everything runs on this Mac. Models download once and work offline after that.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}
