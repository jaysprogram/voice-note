import SwiftUI

@main
struct VoiceNoteApp: App {
    @State private var store: MeetingStore
    @State private var pipeline: MeetingPipeline
    @State private var recorder: RecordingController
    @State private var models: ModelManager
    @State private var overlay: RecordingOverlayController?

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
        let overlayCheck = arguments.contains("--overlay-check")
        _overlay = State(initialValue: demo && !overlayCheck ? nil : RecordingOverlayController(recorder: recorder, store: store))
        #if DEBUG
        DebugSnapshot.startIfRequested(store: store, pipeline: pipeline, recorder: recorder, models: models)
        DebugTranscribe.startIfRequested()
        DebugSummarize.startIfRequested()
        DebugProcess.startIfRequested()
        DebugLive.startIfRequested()
        DebugCorrectNames.startIfRequested()
        DebugOverlayCheck.startIfRequested(recorder: recorder)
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
            MenuBarLabel(recorder: recorder)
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

    private func show(_ id: Meeting.ID?) {
        AppWindows.show(meeting: id, in: store)
    }
}

/// While recording, the menu bar shows the time so it's clear the mic is on. Being always on
/// screen, it's also where the "open the main window" action is picked up for `AppWindows`.
private struct MenuBarLabel: View {
    let recorder: RecordingController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if recorder.isActive {
                Text("\(Image(systemName: recorder.state == .paused ? "pause.circle" : "record.circle")) \(recorder.elapsed.clockString)")
                    .monospacedDigit()
            } else {
                Image(systemName: "waveform")
            }
        }
        .onAppear { AppWindows.openMainWindow = { openWindow(id: "main") } }
    }
}

/// Brings the main window forward, used by the menu bar and the recording overlay.
@MainActor
enum AppWindows {
    /// Opens a new main window; set by `MenuBarLabel`, since only SwiftUI views can open scenes.
    static var openMainWindow: (() -> Void)?

    /// Shows the main window (reopening it if it was closed), optionally on a meeting.
    static func show(meeting id: Meeting.ID?, in store: MeetingStore) {
        if let id { store.selectedID = id }
        let main = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
        if let main, main.isVisible || main.isMiniaturized {
            main.deminiaturize(nil)
            main.makeKeyAndOrderFront(nil)
        } else if let openMainWindow {
            openMainWindow()
        } else {
            main?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }
}
