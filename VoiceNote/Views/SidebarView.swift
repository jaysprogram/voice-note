import SwiftUI

struct SidebarView: View {
    @Environment(MeetingStore.self) private var store

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 2) {
                Button { store.selectedID = nil } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Theme.accent, in: Circle())
                        Text("New recording")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Theme.accent)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .hoverBackground(isSelected: store.selectedID == nil)
                }
                .buttonStyle(.plain)

                SidebarSearchField(text: $store.searchText)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(store.sections) { section in
                        Text(section.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 10)
                            .padding(.top, 16)
                            .padding(.bottom, 4)

                        ForEach(section.meetings) { meeting in
                            SidebarMeetingRow(meeting: meeting, isSelected: store.selectedID == meeting.id) {
                                store.selectedID = meeting.id
                            }
                        }
                    }

                    if store.sections.isEmpty {
                        Text(store.searchText.isEmpty ? "No recordings yet" : "No matches")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 10)
                            .padding(.top, 16)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            Rectangle().fill(Theme.border).frame(height: 1)
            SidebarFooter()
        }
        .background(Theme.sidebar)
    }
}

private struct SidebarSearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 22)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .hoverBackground(isSelected: focused)
    }
}

private struct SidebarMeetingRow: View {
    let meeting: Meeting
    let isSelected: Bool
    let action: () -> Void
    @Environment(MeetingStore.self) private var store
    @State private var confirmingDelete = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                statusIcon
                VStack(alignment: .leading, spacing: 2) {
                    Text(meeting.title)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let snippet = store.searchSnippet(for: meeting) {
                        Text(HighlightedText.attributed(snippet, matching: store.searchQuery))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .hoverBackground(isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .help(meeting.title)
        .contextMenu {
            Button("Delete…", role: .destructive) { confirmingDelete = true }
                .disabled(meeting.status == .recording)
        }
        .confirmationDialog("Delete “\(meeting.title)”?", isPresented: $confirmingDelete) {
            Button("Move to Trash", role: .destructive) { store.delete(meeting.id) }
        } message: {
            Text("The recording, transcript and summary move to the Trash.")
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch meeting.status {
        case .recording:
            Circle().fill(Theme.recording).frame(width: 7, height: 7)
        case .processing:
            ProgressView().controlSize(.mini)
        case .failed:
            Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(Theme.recording)
        case .ready:
            EmptyView()
        }
    }
}

private struct SidebarFooter: View {
    private let name = NSFullUserName()

    var body: some View {
        HStack(spacing: 10) {
            Text(initials)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Theme.textPrimary.opacity(0.8), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Label("On-device", systemImage: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .labelStyle(.titleAndIcon)
            }
            Spacer()
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .hoverBackground(cornerRadius: 6)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}
