#if DEBUG
import AppKit

/// Debug-only UI driver: `VoiceNote --snapshot <dir>` walks through the main screens
/// and writes PNGs of the app's own window (no Screen Recording permission needed), then quits.
@MainActor
enum DebugSnapshot {
    static func startIfRequested(store: MeetingStore, recorder: RecordingController) {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--snapshot"), args.indices.contains(flag + 1) else { return }
        let dir = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        Task { @MainActor in
            func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            @MainActor func snap(_ name: String) async {
                await wait(0.6)
                capture(to: dir.appendingPathComponent("\(name).png"))
            }

            await wait(1.5)
            mainWindow?.setContentSize(NSSize(width: 1360, height: 860))

            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let suffix = appearance == .aqua ? "light" : "dark"
                NSApp.appearance = NSAppearance(named: appearance)

                store.selectedID = nil
                await snap("home-\(suffix)")

                store.selectedID = store.meetings.first?.id
                await snap("meeting-\(suffix)")
            }

            NSApp.appearance = NSAppearance(named: .aqua)
            recorder.start(template: .meeting)
            await wait(2)
            await snap("recording-light")

            recorder.stop()
            await wait(0.5)
            await snap("processing-light")

            NSApp.terminate(nil)
        }
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows
            .filter { $0.isVisible && !($0 is NSPanel) }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    private static func capture(to url: URL) {
        // The content view's superview is the window frame view, so the toolbar is included.
        guard let view = mainWindow?.contentView?.superview ?? mainWindow?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif

#if DEBUG
/// Debug-only: `VoiceNote --transcribe <meeting folder>` runs the real transcription and merge
/// on a recorded meeting, prints the result with timings, and quits.
enum DebugTranscribe {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--transcribe"), args.indices.contains(flag + 1) else { return }
        let folder = URL(fileURLWithPath: args[flag + 1], isDirectory: true)

        Task { @MainActor in
            let transcriber = Transcriber()
            let clock = ContinuousClock()
            do {
                let loadTime = try await clock.measure {
                    try await transcriber.load(.selected) { print($0) }
                }
                print("Model ready in \(loadTime)")

                var tracks: [String: [TranscriptSegment]] = [:]
                for name in [AudioRecorder.micFile, AudioRecorder.systemFile] {
                    let url = folder.appendingPathComponent(name)
                    guard FileManager.default.fileExists(atPath: url.path) else { continue }
                    var segments: [TranscriptSegment] = []
                    let time = try await clock.measure { segments = try await transcriber.transcribe(url) }
                    tracks[name] = segments
                    print("\n== \(name): \(segments.count) segments in \(time)")
                    segments.forEach { print(String(format: "[%6.2f–%6.2f] %@", $0.start, $0.end, $0.text)) }
                }

                let me = UUID(), others = UUID()
                let mic = tracks[AudioRecorder.micFile] ?? [], system = tracks[AudioRecorder.systemFile] ?? []
                let merged = TranscriptMerger.merge(mic: mic, system: system, me: me, others: others)
                print("\n== Merged (\(mic.filter { TranscriptMerger.isBleed($0, system: system) }.count) mic segments dropped as bleed)")
                merged.forEach { print(String(format: "[%6.2f] %@: %@", $0.start, $0.speakerID == me ? "Me" : "Others", $0.text)) }
            } catch {
                print("FAILED: \(error)")
            }
            await transcriber.unload()
            exit(0)
        }
    }
}
#endif
