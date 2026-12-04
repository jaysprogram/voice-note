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
import SpeakerKit
import WhisperKit

/// Debug-only: `VoiceNote --transcribe <meeting folder>` transcribes and diarizes a recorded
/// meeting, prints per-track speakers with calibration stats, and quits.
enum DebugTranscribe {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--transcribe"), args.indices.contains(flag + 1) else { return }
        let folder = URL(fileURLWithPath: args[flag + 1], isDirectory: true)

        Task { @MainActor in
            let transcriber = Transcriber()
            let identifier = SpeakerIdentifier()
            let clock = ContinuousClock()
            do {
                try await transcriber.load(.selected) { print($0) }
                let loadTime = try await clock.measure { try await identifier.load { print($0) } }
                print("Speaker model ready in \(loadTime)")

                var results: [String: [TranscriptionResult]] = [:]
                var diarizations: [String: DiarizationResult] = [:]
                for name in [AudioRecorder.micFile, AudioRecorder.systemFile] {
                    let url = folder.appendingPathComponent(name)
                    guard FileManager.default.fileExists(atPath: url.path) else { continue }
                    var trackResults = try await transcriber.transcribeResults(url)
                    var diarization: DiarizationResult!
                    let time = try await clock.measure { diarization = try await identifier.diarize(url) }
                    diarizations[name] = diarization
                    let filled = try await transcriber.fillGaps(in: &trackResults, url: url, speech: diarization.speechSpans)
                    results[name] = trackResults
                    print("\n== \(name): \(diarization.speakerCount) speakers, diarized in \(time), \(filled) gaps re-transcribed")
                    for segment in Transcriber.segments(from: results[name]!, diarization: diarization) {
                        print(String(format: "[%6.2f–%6.2f] S%@: %@", segment.start, segment.end, segment.speaker.map(String.init) ?? "?", segment.text))
                    }
                }

                if let mic = diarizations[AudioRecorder.micFile], let system = diarizations[AudioRecorder.systemFile] {
                    print("\n== Mic voices vs call")
                    for voice in mic.voices {
                        let distances = system.speakerCentroidEmbeddings.values.map { String(format: "%.3f", SpeakerMatcher.cosineDistance(voice.centroid, $0)) }
                        let overlap = SpeakerMatcher.overlapFraction(of: voice.spans, with: system.speechSpans)
                        print(String(format: "overlap with call %.0f%%, voice distance %@", overlap * 100, distances.joined(separator: ", ")))
                    }
                }

                let me = Speaker.me()
                let merged = MeetingPipeline.assemble(
                    micResults: results[AudioRecorder.micFile] ?? [], micDiarization: diarizations[AudioRecorder.micFile],
                    systemResults: results[AudioRecorder.systemFile] ?? [], systemDiarization: diarizations[AudioRecorder.systemFile],
                    template: .meeting,
                    me: me
                )
                let names = Dictionary(uniqueKeysWithValues: merged.speakers.map { ($0.id, $0.name) })
                print("\n== Final transcript (\(merged.speakers.map(\.name).joined(separator: ", ")))")
                merged.utterances.forEach { print(String(format: "[%6.2f] %@: %@", $0.start, names[$0.speakerID] ?? "?", $0.text)) }
            } catch {
                print("FAILED: \(error)")
            }
            await transcriber.unload()
            await identifier.unload()
            exit(0)
        }
    }
}
#endif
