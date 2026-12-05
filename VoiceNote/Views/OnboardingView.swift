import AVFoundation
import SwiftUI

/// First-run setup: the two permissions recording needs, and the models, downloaded up front
/// so the first recording doesn't wait on a 5 GB download. Every step can be skipped; the
/// app asks again or downloads when it needs to.
struct OnboardingView: View {
    @Environment(ModelManager.self) private var models
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hasCompletedSetup") private var hasCompletedSetup = false

    @State private var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    // macOS has no way to ask whether system audio access was granted, only to prompt for it;
    // once it has prompted, the step is done and a silent call is the sign it was refused.
    @AppStorage("askedForSystemAudio") private var askedForSystemAudio = false
    @State private var downloadingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Welcome to VoiceNote")
                    .font(Theme.serif(28))
                    .foregroundStyle(Theme.textPrimary)
                Label("Recordings, transcripts and summaries never leave this Mac.", systemImage: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.bottom, 24)

            VStack(spacing: 10) {
                SetupStep(
                    icon: "mic.fill",
                    title: "Microphone",
                    detail: "To hear you, and everyone in the room.",
                    done: micStatus == .authorized
                ) {
                    switch micStatus {
                    case .authorized:
                        EmptyView()
                    case .notDetermined:
                        Button("Allow") {
                            Task {
                                _ = await AVCaptureDevice.requestAccess(for: .audio)
                                micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
                            }
                        }
                    default:
                        Button("Open Settings") { openPrivacySettings("Privacy_Microphone") }
                    }
                }

                SetupStep(
                    icon: "speaker.wave.2.fill",
                    title: "System audio",
                    detail: askedForSystemAudio
                        ? "Set. If calls come out silent, turn VoiceNote on in Privacy settings."
                        : "To hear the other people on Zoom, Meet or Teams calls.",
                    done: askedForSystemAudio
                ) {
                    if askedForSystemAudio {
                        Button("Privacy Settings") { openPrivacySettings("Privacy_AudioCapture") }
                    } else {
                        Button("Allow") { askForSystemAudio() }
                    }
                }

                SetupStep(
                    icon: "arrow.down.circle.fill",
                    title: "On-device models",
                    detail: modelDetail,
                    done: missingModels.isEmpty
                ) {
                    if !missingModels.isEmpty && !downloadingAll {
                        Button("Download") { downloadAll() }
                    } else if downloadingAll {
                        ProgressView().controlSize(.small)
                    }
                }
            }

            Spacer(minLength: 24)

            HStack {
                Text("You can change these later in Settings.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button(downloadingAll ? "Continue While Downloading" : "Get Started") {
                    hasCompletedSetup = true
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(width: 560, height: 470)
        .background(Theme.background)
        .onAppear { models.refresh() }
    }

    private var missingModels: [ModelManager.Model] {
        ModelManager.required.filter { !models.isInstalled($0) }
    }

    private var modelDetail: String {
        if let status = ModelManager.required.lazy.compactMap({ models.downloading[$0] }).first {
            return status
        }
        if let error = ModelManager.required.lazy.compactMap({ models.errors[$0] }).first {
            return error
        }
        if missingModels.isEmpty { return "Speech, speaker and summary models are ready." }
        let size = missingModels.map(\.downloadSize).reduce(0, +)
        return "Speech, speaker and summary models, about \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)). Otherwise they download on first use."
    }

    private func downloadAll() {
        downloadingAll = true
        Task {
            for model in missingModels { await models.download(model) }
            downloadingAll = false
        }
    }

    /// macOS asks for System Audio Recording the first time a tap starts, so start one briefly.
    private func askForSystemAudio() {
        askedForSystemAudio = true
        Task.detached {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voicenote-permission-\(UUID().uuidString).caf")
            guard let writer = try? TrackWriter(url: url) else { return }
            let tap = SystemAudioTap()
            if (try? tap.start(into: writer)) != nil {
                try? await Task.sleep(for: .seconds(1))
                tap.stop()
            }
            writer.finish()
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func openPrivacySettings(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }
}

private struct SetupStep<Action: View>: View {
    let icon: String
    let title: String
    let detail: String
    let done: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: done ? "checkmark" : icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(done ? .white : Theme.accent)
                .frame(width: 34, height: 34)
                .background(done ? Theme.accent : Theme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action()
                .controlSize(.regular)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}
