import SwiftUI

/// Full-width bottom bar, styled as a floating chat composer pill.
struct RecordingBar: View {
    @Environment(RecordingController.self) private var recorder
    @Environment(MeetingStore.self) private var store
    @AppStorage("defaultTemplate") private var template: MeetingTemplate = .meeting

    var body: some View {
        HStack(spacing: 14) {
            if recorder.isActive {
                activeContent
            } else {
                idleContent
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 52)
        .composerCard(cornerRadius: 26)
        .frame(maxWidth: 900)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
        .animation(.snappy(duration: 0.25), value: recorder.isActive)
    }

    // MARK: Idle

    @ViewBuilder
    private var idleContent: some View {
        Button {
            recorder.start(template: template)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.recording, in: Circle())
                Text("Start recording")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Start recording (⇧⌘R)")

        Menu {
            ForEach(MeetingTemplate.allCases) { option in
                Button { template = option } label: { Label(option.title, systemImage: option.icon) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: template.icon)
                Text(template.title)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .overlay(Capsule().strokeBorder(Theme.border))
        .fixedSize()

        Spacer()

        if let processing = store.meetings.first(where: { $0.status.isProcessing }) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Processing “\(processing.title)”")
                    .lineLimit(1)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.textSecondary)
        } else {
            HStack(spacing: 12) {
                Label("Mic", systemImage: "mic")
                Label("System audio", systemImage: "speaker.wave.2")
                Text("⇧⌘R").foregroundStyle(Theme.textTertiary)
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.textSecondary)
            .padding(.trailing, 8)
        }
    }

    // MARK: Recording

    @ViewBuilder
    private var activeContent: some View {
        let paused = recorder.state == .paused

        HStack(spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 9))
                .foregroundStyle(paused ? Theme.textTertiary : Theme.recording)
                .symbolEffect(.pulse, isActive: !paused)
            Text(recorder.elapsed.clockString)
                .font(.system(size: 15, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .frame(minWidth: 52, alignment: .leading)
        }
        .padding(.leading, 8)

        Rectangle().fill(Theme.border).frame(width: 1, height: 22)

        LevelMeter(label: "Mic", systemImage: "mic", levels: recorder.micLevels, dimmed: paused)
        if let warning = recorder.systemAudioWarning {
            Label("No system audio", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
                .help(warning)
        } else {
            LevelMeter(label: "System", systemImage: "speaker.wave.2", levels: recorder.systemLevels, dimmed: paused)
        }

        Spacer()

        Button { recorder.togglePause() } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 36, height: 36)
                .background(Theme.hover, in: Circle())
        }
        .buttonStyle(.plain)
        .help(paused ? "Resume (⇧⌘P)" : "Pause (⇧⌘P)")

        Button { recorder.stop() } label: {
            HStack(spacing: 7) {
                Image(systemName: "stop.fill").font(.system(size: 11))
                Text("Stop & Summarize")
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Stop & Summarize (⇧⌘R)")
    }
}

private struct LevelMeter: View {
    let label: String
    let systemImage: String
    let levels: [Float]
    var dimmed: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .help(label)
            HStack(alignment: .center, spacing: 2) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(dimmed ? Theme.textTertiary : Theme.accent)
                        .frame(width: 2.5, height: max(3, CGFloat(levels[index]) * 22))
                }
            }
            .frame(height: 24)
            .animation(.linear(duration: 0.05), value: levels)
        }
    }
}
