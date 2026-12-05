import SwiftUI

/// Empty state, like the claude.ai / chatgpt.com home screen: a greeting and one big composer.
struct HomeView: View {
    @Environment(MeetingStore.self) private var store
    @Environment(RecordingController.self) private var recorder
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting
    @State private var title = ""
    @FocusState private var titleFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                Spacer(minLength: 70)

                HStack(spacing: 14) {
                    Image(systemName: "waveform")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(greeting)
                        .font(Theme.serif(38))
                        .foregroundStyle(Theme.textPrimary)
                }

                startCard

                if !recent.isEmpty {
                    recentGrid
                }
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Like a chat composer: type what this is (it becomes the title), then Record or Return.
            TextField(recorder.isActive ? "A recording is already in progress." : "What are we capturing today?", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .focused($titleFocused)
                .disabled(recorder.isActive)
                .onSubmit(startRecording)

            HStack(spacing: 8) {
                ForEach(MeetingTemplate.allCases) { option in
                    TemplateChip(template: option, isSelected: option == template) {
                        template = option
                    }
                }
                Spacer()
                Button(action: startRecording) {
                    HStack(spacing: 7) {
                        Image(systemName: "mic.fill")
                        Text("Record")
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(recorder.isActive)
                .opacity(recorder.isActive ? 0.4 : 1)
            }
        }
        .padding(18)
        .composerCard(cornerRadius: 24)
        .onAppear { titleFocused = true }
    }

    private func startRecording() {
        guard !recorder.isActive else { return }
        recorder.start(template: template, title: title.trimmingCharacters(in: .whitespaces))
        title = ""
    }

    private var recentGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .padding(.leading, 4)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(recent) { meeting in
                    Button { store.selectedID = meeting.id } label: {
                        RecentCard(meeting: meeting)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recent: [Meeting] {
        Array(store.meetings.prefix(4))
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        let partOfDay = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? partOfDay : "\(partOfDay), \(first)"
    }
}

struct TemplateChip: View {
    let template: MeetingTemplate
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(template.title, systemImage: template.icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(isSelected ? Theme.selected : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? .clear : Theme.border))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct RecentCard: View {
    let meeting: Meeting
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: meeting.template.icon)
                Text(meeting.createdAt.formatted(.relative(presentation: .named)))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.textTertiary)

            Text(meeting.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

            Text(meeting.preview)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2, reservesSpace: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovering ? Theme.hover : Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border))
        .onHover { hovering = $0 }
    }
}
