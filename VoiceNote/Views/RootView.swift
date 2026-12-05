import SwiftUI

struct RootView: View {
    @Environment(MeetingStore.self) private var store
    @Environment(RecordingController.self) private var recorder
    @State private var showTranscript = true
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false

    var body: some View {
        @Bindable var recorder = recorder

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
        } detail: {
            Group {
                if let id = store.selectedID, store.meeting(id) != nil {
                    MeetingDetailView(meetingID: id, showTranscript: $showTranscript)
                        .id(id)
                } else {
                    HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RecordingBar()
        }
        .background(Theme.background)
        .sheet(isPresented: Binding(get: { !hasCompletedSetup }, set: { if !$0 { hasCompletedSetup = true } })) {
            OnboardingView()
        }
        .alert("Couldn't start recording", isPresented: Binding(
            get: { recorder.errorMessage != nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("Open Privacy Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
    }
}
