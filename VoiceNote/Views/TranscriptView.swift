import SwiftUI

/// Right pane: the transcript rendered as a chat thread.
/// "Me" sits on the right in a bubble (like your messages on chatgpt.com / claude.ai);
/// everyone else is on the left with a colored avatar. Click a timestamp to hear that moment.
struct TranscriptView: View {
    let meetingID: Meeting.ID
    @Environment(MeetingStore.self) private var store
    @Environment(RecordingController.self) private var recorder
    @State private var player = MeetingPlayer()

    var body: some View {
        let meeting = store.meeting(meetingID)
        let utterances = meeting?.utterances ?? []
        let isLive = meeting?.status == .recording
        let playingID = player.isPlaying ? currentUtteranceID(in: utterances) : nil
        let isRecordingThis = isLive && recorder.meetingID == meetingID
        let isPaused = isRecordingThis && recorder.state == .paused
        let othersTyping = isRecordingThis && !isPaused && recorder.systemSpeaking
        let meTyping = isRecordingThis && !isPaused && recorder.micSpeaking

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Transcript")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if isLive { LiveBadge(isPaused: isPaused) }
                Spacer()
                if player.isLoaded {
                    PlaybackControl(player: player)
                } else if !utterances.isEmpty {
                    Text(utterances.count == 1 ? "1 line" : "\(utterances.count) lines")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 46)

            Rectangle().fill(Theme.border).frame(height: 1)

            if let meeting, !utterances.isEmpty || othersTyping || meTyping {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(utterances) { utterance in
                                UtteranceRow(
                                    utterance: utterance,
                                    speaker: meeting.speaker(utterance.speakerID),
                                    meetingID: meetingID,
                                    isPlaying: utterance.id == playingID,
                                    onPlay: player.isLoaded ? { player.play(from: utterance.start) } : nil
                                )
                                .id(utterance.id)
                            }
                            if othersTyping { TypingRow(isMe: false) }
                            if meTyping { TypingRow(isMe: true) }
                            Color.clear.frame(height: 1).id(Self.bottomID)
                        }
                        .padding(18)
                    }
                    .onChange(of: othersTyping || meTyping) {
                        if isLive { withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) } }
                    }
                    .onChange(of: utterances.count) {
                        if isLive { withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) } }
                    }
                    .onChange(of: playingID) {
                        if let playingID {
                            withAnimation { proxy.scrollTo(playingID, anchor: .center) }
                        }
                    }
                    // Searching jumps to the first line that matches.
                    .task(id: store.searchQuery) {
                        let query = store.searchQuery
                        guard !query.isEmpty,
                              let match = utterances.first(where: { $0.text.range(of: query, options: MeetingStore.searchOptions) != nil })
                        else { return }
                        proxy.scrollTo(match.id, anchor: .center)
                    }
                }
            } else {
                emptyState(isLive: isLive, isPaused: isPaused)
            }
        }
        .background(Theme.background)
        // Audio files are still being written while recording; load once the meeting is finished.
        .task(id: "\(meetingID) \(meeting?.status == .ready)") {
            if meeting?.status == .ready {
                await player.load(folder: store.folder(for: meetingID))
            }
        }
        .onDisappear { player.unload() }
    }

    private static let bottomID = "transcript-bottom"

    /// The line being heard: the last one that started at or before the playhead.
    private func currentUtteranceID(in utterances: [Utterance]) -> Utterance.ID? {
        utterances.last { $0.start <= player.currentTime + 0.05 }?.id
    }

    private func emptyState(isLive: Bool, isPaused: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: isPaused ? "pause.circle" : isLive ? "waveform" : "text.bubble")
                .font(.system(size: 26))
                .foregroundStyle(Theme.textTertiary)
                .symbolEffect(.variableColor.iterative, isActive: isLive && !isPaused)
            Text(isPaused ? "Paused" : isLive ? "Listening…" : "No transcript yet")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// "Someone is talking" bubble while recording, like a chat app's typing indicator.
private struct TypingRow: View {
    let isMe: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isMe {
                Spacer(minLength: 40)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Theme.speakerColor(0), in: Circle())
            }
            TypingDots()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(isMe ? Theme.bubble : Theme.hover, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if !isMe { Spacer(minLength: 40) }
        }
        .transition(.opacity)
        .accessibilityLabel(isMe ? "You are talking" : "Someone on the call is talking")
    }
}

private struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.35) % 3
            HStack(spacing: 4) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(Theme.textSecondary)
                        .frame(width: 6, height: 6)
                        .opacity(index == step ? 1 : 0.35)
                }
            }
        }
    }
}

private struct PlaybackControl: View {
    let player: MeetingPlayer

    var body: some View {
        HStack(spacing: 8) {
            Text("\(player.currentTime.clockString) / \(player.duration.clockString)")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
            Button { player.togglePlayback() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .help(player.isPlaying ? "Pause" : "Play recording")
        }
    }
}

private struct UtteranceRow: View {
    @Environment(MeetingStore.self) private var store
    let utterance: Utterance
    let speaker: Speaker?
    let meetingID: Meeting.ID
    let isPlaying: Bool
    let onPlay: (() -> Void)?

    var body: some View {
        if speaker?.isMe == true {
            VStack(alignment: .trailing, spacing: 4) {
                Timestamp(time: utterance.start, isPlaying: isPlaying, onPlay: onPlay)
                Text(HighlightedText.attributed(utterance.text, matching: store.searchQuery))
                    .font(.system(size: 14))
                    .lineSpacing(2)
                    .foregroundStyle(utterance.isLive ? Theme.textSecondary : Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(isPlaying ? Theme.accent.opacity(0.14) : Theme.bubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.leading, 40)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .contextMenu { lineMenu }
        } else {
            HStack(alignment: .top, spacing: 10) {
                Avatar(speaker: speaker)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        SpeakerName(speaker: speaker, meetingID: meetingID)
                        Timestamp(time: utterance.start, isPlaying: isPlaying, onPlay: onPlay)
                    }
                    Text(HighlightedText.attributed(utterance.text, matching: store.searchQuery))
                        .font(.system(size: 14))
                        .lineSpacing(2)
                        .foregroundStyle(utterance.isLive ? Theme.textSecondary : Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .padding(.leading, 6)
            .padding(.trailing, 16)
            .background(isPlaying ? Theme.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.leading, -6)
            .contentShape(Rectangle())
            .contextMenu { lineMenu }
        }
    }

    /// Right-click anywhere on a line. (Text selection is off in the transcript so this menu,
    /// not the text menu, is what appears; Copy covers what selection was for.)
    @ViewBuilder
    private var lineMenu: some View {
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(utterance.text, forType: .string)
        }
        if let onPlay {
            Button("Play from Here", action: onPlay)
        }
        if let speaker {
            Divider()
            if speaker.isMe {
                Button("This Isn't Me") { store.setIsMe(speaker.id, false, in: meetingID) }
            } else {
                Button("This Is Me") { store.setIsMe(speaker.id, true, in: meetingID) }
            }
        }
    }
}

/// The line's start time; clicking it plays the recording from there.
private struct Timestamp: View {
    let time: TimeInterval
    let isPlaying: Bool
    let onPlay: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        let highlighted = isPlaying || (hovering && onPlay != nil)
        Button { onPlay?() } label: {
            HStack(spacing: 3) {
                if highlighted {
                    Image(systemName: isPlaying ? "speaker.wave.2.fill" : "play.fill")
                        .font(.system(size: 8))
                }
                Text(time.clockString)
                    .monospacedDigit()
            }
            .font(.system(size: 11, weight: highlighted ? .medium : .regular))
            .foregroundStyle(highlighted ? Theme.accent : Theme.textTertiary)
        }
        .buttonStyle(.plain)
        .disabled(onPlay == nil)
        .onHover { hovering = $0 }
        .help(onPlay == nil ? "" : "Play from \(time.clockString)")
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
                Text("Same person as another speaker? Use their name to merge them.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 200, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("This is me") {
                        if let speaker { store.setIsMe(speaker.id, true, in: meetingID) }
                        editing = false
                    }
                    .help("Show this speaker's lines on the right, as your own")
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
    var isPaused = false

    var body: some View {
        let color = isPaused ? Theme.textSecondary : Theme.recording
        HStack(spacing: 4) {
            if isPaused {
                Image(systemName: "pause.fill").font(.system(size: 7, weight: .bold))
            } else {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(isPaused ? "PAUSED" : "LIVE").font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}
