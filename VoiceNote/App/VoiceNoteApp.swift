import SwiftUI

@main
struct VoiceNoteApp: App {
    @State private var store: MeetingStore
    @State private var pipeline: MeetingPipeline
    @State private var recorder: RecordingController

    init() {
        // --demo shows sample meetings, keeps everything in memory and never touches the mic.
        let arguments = CommandLine.arguments
        let demo = arguments.contains("--demo") || arguments.contains("--snapshot")
        let store = demo ? MeetingStore(meetings: MockData.meetings) : MeetingStore(library: .standard)
        _store = State(initialValue: store)
        let pipeline = MeetingPipeline(store: store, simulate: demo)
        _pipeline = State(initialValue: pipeline)
        let recorder = RecordingController(store: store, pipeline: pipeline, simulateAudio: demo)
        _recorder = State(initialValue: recorder)
        #if DEBUG
        DebugSnapshot.startIfRequested(store: store, recorder: recorder)
        DebugTranscribe.startIfRequested()
        DebugSummarize.startIfRequested()
        DebugProcess.startIfRequested()
        DebugLive.startIfRequested()
        DebugCorrectNames.startIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup("VoiceNote") {
            RootView()
                .environment(store)
                .environment(pipeline)
                .environment(recorder)
                .frame(minWidth: 980, minHeight: 640)
                .tint(Theme.accent)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandMenu("Recording") {
                RecordingCommands(recorder: recorder)
            }
        }

        MenuBarExtra {
            MenuBarContent()
                .environment(store)
                .environment(recorder)
        } label: {
            Image(systemName: recorder.isActive ? "record.circle" : "waveform")
        }

        Settings {
            SettingsView()
                .tint(Theme.accent)
        }
    }
}

private struct RecordingCommands: View {
    let recorder: RecordingController
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting

    var body: some View {
        Button(recorder.isActive ? "Stop & Summarize" : "Start Recording") {
            recorder.isActive ? recorder.stop() : recorder.start(template: template)
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])

        Button(recorder.state == .paused ? "Resume" : "Pause") {
            recorder.togglePause()
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])
        .disabled(!recorder.isActive)
    }
}

private struct MenuBarContent: View {
    @Environment(RecordingController.self) private var recorder
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting

    var body: some View {
        if recorder.isActive {
            Text("Recording · \(recorder.elapsed.clockString)")
            Button(recorder.state == .paused ? "Resume" : "Pause") { recorder.togglePause() }
            Button("Stop & Summarize") { recorder.stop() }
        } else {
            ForEach(MeetingTemplate.allCases) { template in
                Button("Record \(template.title)") { recorder.start(template: template) }
            }
        }
        Divider()
        Button("Quit VoiceNote") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
