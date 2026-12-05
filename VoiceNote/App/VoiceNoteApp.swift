import SwiftUI

@main
struct VoiceNoteApp: App {
    @State private var store: MeetingStore
    @State private var pipeline: MeetingPipeline
    @State private var recorder: RecordingController
    @State private var models: ModelManager

    init() {
        // --demo shows sample meetings, keeps everything in memory and never touches the mic.
        let arguments = CommandLine.arguments
        let demo = arguments.contains("--demo") || arguments.contains("--snapshot")
        if demo {
            // Skip first-run setup without saving that choice.
            UserDefaults.standard.setVolatileDomain(["hasCompletedSetup": true], forName: UserDefaults.argumentDomain)
        }
        let store = demo ? MeetingStore(meetings: MockData.meetings) : MeetingStore(library: .standard)
        _store = State(initialValue: store)
        let pipeline = MeetingPipeline(store: store, simulate: demo)
        _pipeline = State(initialValue: pipeline)
        let recorder = RecordingController(store: store, pipeline: pipeline, simulateAudio: demo)
        _recorder = State(initialValue: recorder)
        let models = ModelManager()
        _models = State(initialValue: models)
        #if DEBUG
        DebugSnapshot.startIfRequested(store: store, pipeline: pipeline, recorder: recorder, models: models)
        DebugTranscribe.startIfRequested()
        DebugSummarize.startIfRequested()
        DebugProcess.startIfRequested()
        DebugLive.startIfRequested()
        DebugCorrectNames.startIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup("VoiceNote", id: "main") {
            RootView()
                .environment(store)
                .environment(pipeline)
                .environment(recorder)
                .environment(models)
                .frame(minWidth: 980, minHeight: 640)
                .tint(Theme.accent)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        // Open the main window at launch even when restored state has none.
        .defaultLaunchBehavior(.presented)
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
            // While recording, the menu bar shows the time so it's clear the mic is on.
            if recorder.isActive {
                Text("\(Image(systemName: recorder.state == .paused ? "pause.circle" : "record.circle")) \(recorder.elapsed.clockString)")
                    .monospacedDigit()
            } else {
                Image(systemName: "waveform")
            }
        }

        Settings {
            SettingsView()
                .environment(models)
                .environment(pipeline)
                .environment(recorder)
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
    @Environment(MeetingStore.self) private var store
    @Environment(RecordingController.self) private var recorder
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if recorder.isActive {
            Text("\(recorder.state == .paused ? "Paused" : "Recording") · \(recorder.elapsed.clockString)")
            if let id = recorder.meetingID, let meeting = store.meeting(id) {
                Button("Show “\(meeting.title)”") { show(id) }
            }
            Divider()
            Button(recorder.state == .paused ? "Resume" : "Pause") { recorder.togglePause() }
            Button("Stop & Summarize") { recorder.stop() }
        } else {
            ForEach(MeetingTemplate.allCases) { template in
                Button("Record \(template.title)") {
                    recorder.start(template: template)
                    // The new meeting is selected; bring it up so notes can be taken.
                    show(nil)
                }
            }
        }
        Divider()
        Button("Open VoiceNote") { show(nil) }
        Button("Quit VoiceNote") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// Brings the main window forward (opening it if it was closed), optionally on a meeting.
    private func show(_ id: Meeting.ID?) {
        if let id { store.selectedID = id }
        if !NSApp.windows.contains(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) {
            openWindow(id: "main")
        }
        NSApp.activate()
    }
}
