import SwiftUI

/// Right pane: the transcript rendered as a chat thread.
/// "Me" sits on the right in a bubble (like your messages on chatgpt.com / claude.ai);
/// everyone else is on the left with a colored avatar.
struct TranscriptView: View {
    let meetingID: Meeting.ID
    @Environment(MeetingStore.self) private var store

    var body: some View {
        let meeting = store.meeting(meetingID)
        let utterances = meeting?.utterances ?? []
        let isLive = meeting?.status == .recording

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Transcript")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if isLive { LiveBadge() }
                Spacer()
                if !utterances.isEmpty {
                    Text("\(utterances.count) lines")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Rectangle().fill(Theme.border).frame(height: 1)

            if let meeting, !utterances.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(utterances) { utterance in
                                UtteranceRow(
                                    utterance: utterance,
                                    speaker: meeting.speaker(utterance.speakerID),
                                    meetingID: meetingID
                                )
                                .id(utterance.id)
                            }
                        }
                        .padding(18)
                    }
                    .onChange(of: utterances.count) {
                        if isLive, let last = utterances.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
            } else {
                emptyState(isLive: isLive)
            }
        }
        .background(Theme.background)
    }

    private func emptyState(isLive: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: isLive ? "waveform" : "text.bubble")
                .font(.system(size: 26))
                .foregroundStyle(Theme.textTertiary)
                .symbolEffect(.variableColor.iterative, isActive: isLive)
            Text(isLive ? "Listening…" : "No transcript yet")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct UtteranceRow: View {
    let utterance: Utterance
    let speaker: Speaker?
    let meetingID: Meeting.ID

    var body: some View {
        if speaker?.isMe == true {
            VStack(alignment: .trailing, spacing: 4) {
                Text(utterance.start.clockString)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .monospacedDigit()
                Text(utterance.text)
                    .font(.system(size: 14))
                    .lineSpacing(2)
                    .foregroundStyle(utterance.isLive ? Theme.textSecondary : Theme.textPrimary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.leading, 40)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            HStack(alignment: .top, spacing: 10) {
                Avatar(speaker: speaker)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        SpeakerName(speaker: speaker, meetingID: meetingID)
                        Text(utterance.start.clockString)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .monospacedDigit()
                    }
                    Text(utterance.text)
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .foregroundStyle(utterance.isLive ? Theme.textSecondary : Theme.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.trailing, 16)
        }
    }
}

private struct Avatar: View {
    let speaker: Speaker?

    var body: some View {
        Text(speaker?.initials ?? "?")
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Theme.speakerColor(speaker?.colorIndex ?? 0), in: Circle())
    }
}

/// Click a speaker's name to rename them everywhere in this meeting.
private struct SpeakerName: View {
    let speaker: Speaker?
    let meetingID: Meeting.ID
    @Environment(MeetingStore.self) private var store
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        Button {
            draft = speaker?.name ?? ""
            editing = true
        } label: {
            Text(speaker?.name ?? "Unknown")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.speakerColor(speaker?.colorIndex ?? 0))
        }
        .buttonStyle(.plain)
        .help("Rename speaker")
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Rename speaker").font(.system(size: 12, weight: .semibold))
                TextField("Name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit(save)
                HStack {
                    Spacer()
                    Button("Cancel") { editing = false }
                    Button("Save", action: save).keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
    }

    private func save() {
        if let speaker { store.renameSpeaker(speaker.id, to: draft, in: meetingID) }
        editing = false
    }
}

private struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Theme.recording).frame(width: 6, height: 6)
            Text("LIVE").font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(Theme.recording)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.recording.opacity(0.12), in: Capsule())
    }
}
