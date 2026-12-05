import SwiftUI
import UniformTypeIdentifiers

/// Center pane: a single reading column (like a chat thread) with the summary and your notes.
struct MeetingDetailView: View {
    let meetingID: Meeting.ID
    @Binding var showTranscript: Bool

    @Environment(MeetingStore.self) private var store
    @Environment(MeetingPipeline.self) private var pipeline
    @State private var editingSummary = false
    @State private var confirmingDelete = false

    var body: some View {
        if let meeting = store.meeting(meetingID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header(meeting)

                    switch meeting.status {
                    case .recording:
                        NotesEditor(text: store.binding(meetingID, \.notes, default: ""), prominent: true)
                        Text("Your notes become the outline of the summary. Jot down what matters and VoiceNote fills in the rest from the transcript.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                    case .processing(.summarizing) where !meeting.summary.isEmpty:
                        // The summary streams in as the model writes it.
                        summarySection(isWriting: true)
                        notesSection
                    case .processing(let stage):
                        ProcessingCard(stage: stage, detail: pipeline.detail[meetingID])
                        notesSection
                    case .failed(let message):
                        FailedCard(message: message) { pipeline.process(meetingID) }
                        notesSection
                    case .ready:
                        summarySection(isWriting: false)
                        notesSection
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 40)
                .padding(.top, 28)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .inspector(isPresented: $showTranscript) {
                TranscriptView(meetingID: meetingID)
                    .inspectorColumnWidth(min: 300, ideal: 380, max: 540)
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button("Copy Summary") { copy(meeting.summary) }
                        Button("Copy Action Items") {
                            copy(MeetingExport.actionItems(in: meeting.summary).map { "- [ ] \($0)" }.joined(separator: "\n"))
                        }
                        .disabled(MeetingExport.actionItems(in: meeting.summary).isEmpty)
                        Button("Copy Transcript") { copy(transcriptText(meeting)) }
                        Menu("Export") {
                            ForEach(MeetingExport.Format.allCases) { format in
                                Button("\(format.title)…") { export(meeting, as: format) }
                            }
                        }
                        Button("Show Audio in Finder") { showAudio() }
                        Button("Transcribe Again") { pipeline.process(meetingID) }
                            .disabled(meeting.status == .recording || meeting.status.isProcessing)
                        Divider()
                        Button("Delete Recording…", role: .destructive) { confirmingDelete = true }
                            .disabled(meeting.status == .recording)
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }

                    Button { showTranscript.toggle() } label: {
                        Label("Transcript", systemImage: "sidebar.right")
                    }
                    .help("Show or hide the transcript")
                }
            }
            .confirmationDialog("Delete “\(meeting.title)”?", isPresented: $confirmingDelete) {
                Button("Move to Trash", role: .destructive) { store.delete(meetingID) }
            } message: {
                Text("The recording, transcript and summary move to the Trash.")
            }
        }
    }

    private func header(_ meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Untitled", text: store.binding(meetingID, \.title, default: ""), axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.serif(30))
                .foregroundStyle(Theme.textPrimary)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    templateMenu(meeting)
                    metadata(meeting)
                }
                VStack(alignment: .leading, spacing: 8) {
                    templateMenu(meeting)
                    metadata(meeting)
                }
            }
        }
    }

    private func templateMenu(_ meeting: Meeting) -> some View {
        Menu {
            ForEach(MeetingTemplate.allCases) { option in
                Button { store.update(meetingID) { $0.template = option } } label: {
                    Label(option.title, systemImage: option.icon)
                }
            }
        } label: {
            Label(meeting.template.title, systemImage: meeting.template.icon)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .overlay(Capsule().strokeBorder(Theme.border))
        .fixedSize()
    }

    private func metadata(_ meeting: Meeting) -> some View {
        HStack(spacing: 8) {
            Text(meeting.createdAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
            Text("·")
            Text(meeting.duration.durationString)
            if meeting.speakers.count > 1 {
                Text("·")
                Text("\(meeting.speakers.count) speakers")
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Theme.textTertiary)
        .fixedSize()
    }

    private func summarySection(isWriting: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                Label("Summary", systemImage: "sparkles")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.pulse, isActive: isWriting)
                if isWriting {
                    Text("Writing…")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if !isWriting {
                    IconButton(systemName: editingSummary ? "checkmark" : "pencil", help: editingSummary ? "Done" : "Edit summary") {
                        editingSummary.toggle()
                    }
                    IconButton(systemName: "doc.on.doc", help: "Copy summary") {
                        copy(store.meeting(meetingID)?.summary ?? "")
                    }
                    IconButton(systemName: "arrow.clockwise", help: "Regenerate summary from the transcript, your notes and the template") {
                        editingSummary = false
                        pipeline.regenerateSummary(meetingID)
                    }
                }
            }

            if editingSummary && !isWriting {
                TextEditor(text: store.binding(meetingID, \.summary, default: ""))
                    .font(.system(size: 14, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 320)
                    .composerCard(cornerRadius: 16, shadow: false)
            } else if store.meeting(meetingID)?.summary.isEmpty == true && !isWriting {
                HStack(spacing: 12) {
                    Text("No summary yet.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                    Button("Write Summary") { pipeline.regenerateSummary(meetingID) }
                        .disabled(store.meeting(meetingID)?.utterances.isEmpty ?? true)
                }
            } else {
                MarkdownView(text: store.binding(meetingID, \.summary, default: ""))
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("My notes", systemImage: "square.and.pencil")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            NotesEditor(text: store.binding(meetingID, \.notes, default: ""), prominent: false)
        }
    }

    private func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    private func transcriptText(_ meeting: Meeting) -> String {
        meeting.utterances.map { utterance in
            let name = meeting.speaker(utterance.speakerID)?.name ?? "Unknown"
            return "[\(utterance.start.clockString)] \(name): \(utterance.text)"
        }
        .joined(separator: "\n")
    }

    /// Opens the meeting's folder in Finder with the audio files selected.
    private func showAudio() {
        let folder = store.folder(for: meetingID)
        let audio = [AudioRecorder.micFile, AudioRecorder.systemFile]
            .map { folder.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        NSWorkspace.shared.activateFileViewerSelecting(audio.isEmpty ? [folder] : audio)
    }

    private func export(_ meeting: Meeting, as format: MeetingExport.Format) {
        let panel = NSSavePanel()
        let name = meeting.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(name.isEmpty ? "Meeting" : name).\(format.fileExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try MeetingExport.document(meeting, format: format).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Notes box styled like the chat composer on claude.ai / chatgpt.com.
struct NotesEditor: View {
    @Binding var text: String
    var prominent: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(size: 15))
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.vertical, 14)

            if text.isEmpty {
                Text(prominent ? "Jot down notes while you listen…" : "Add notes…")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.leading, 17)
                    .padding(.top, 14)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: prominent ? 340 : 120)
        .composerCard(cornerRadius: 22, shadow: prominent)
    }
}

private struct ProcessingCard: View {
    let stage: ProcessingStage
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(ProcessingStage.allCases, id: \.self) { step in
                HStack(spacing: 12) {
                    Group {
                        if step < stage {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                        } else if step == stage {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "circle").foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .frame(width: 18)

                    Text(step.title)
                        .font(.system(size: 14, weight: step == stage ? .medium : .regular))
                        .foregroundStyle(step <= stage ? Theme.textPrimary : Theme.textTertiary)

                    if step == stage, let detail {
                        Text(detail)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .composerCard(cornerRadius: 18, shadow: false)
    }
}

private struct FailedCard: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(action: retry) {
                Text("Process again")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .composerCard(cornerRadius: 18, shadow: false)
    }
}

struct IconButton: View {
    let systemName: String
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28, height: 28)
                .hoverBackground(cornerRadius: 7)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
