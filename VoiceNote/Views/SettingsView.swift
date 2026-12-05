import SwiftUI

struct SettingsView: View {
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting
    @AppStorage("asrModel") private var asrModel = "large-v3-turbo"
    @AppStorage("liveAsrModel") private var liveAsrModel = "large-v3-turbo"
    @AppStorage("llmModel") private var llmModel = Summarizer.Model.default.rawValue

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
                Picker("Live transcript model", selection: $liveAsrModel) {
                    Text("Whisper base (lightest, ~80 MB)").tag("base")
                    Text("Whisper small (light, ~250 MB)").tag("small")
                    Text("Whisper large-v3-turbo (most accurate, ~630 MB)").tag("large-v3-turbo")
                }
                Picker("Summary model", selection: $llmModel) {
                    ForEach(Summarizer.Model.allCases) { Text($0.displayName).tag($0.rawValue) }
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
