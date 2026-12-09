#if DEBUG
import AppKit
import SwiftUI

/// Debug-only UI driver: `VoiceNote --snapshot <dir>` walks through the main screens
/// and writes PNGs of the app's own window (no Screen Recording permission needed), then quits.
@MainActor
enum DebugSnapshot {
    static func startIfRequested(store: MeetingStore, pipeline: MeetingPipeline, recorder: RecordingController, models: ModelManager) {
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
            store.searchText = "base case"
            store.selectedID = store.meetings.first { $0.title.contains("CS 101") }?.id
            await snap("search-light")
            store.searchText = ""

            for (name, view, size) in [
                ("onboarding-light", AnyView(OnboardingView()), NSSize(width: 560, height: 470)),
                ("settings-general-light", AnyView(SettingsView()), NSSize(width: 540, height: 300)),
                ("settings-models-light", AnyView(ModelSettings().frame(width: 540)), NSSize(width: 540, height: 640)),
            ] {
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = NSHostingView(rootView: view
                    .environment(store).environment(pipeline).environment(recorder).environment(models)
                    .tint(Theme.accent))
                window.orderFront(nil)
                await wait(1)
                capture(window.contentView, to: dir.appendingPathComponent("\(name).png"))
                window.close()
            }

            // Narrow window: the meeting header should wrap whole pieces, not split words.
            store.selectedID = store.meetings.first?.id
            mainWindow?.setContentSize(NSSize(width: 820, height: 760))
            await snap("narrow-light")
            mainWindow?.setContentSize(NSSize(width: 1360, height: 860))

            recorder.start(template: .meeting)
            await wait(2)
            await snap("recording-light")
            recorder.togglePause()
            await snap("paused-light")
            recorder.togglePause()

            // The screen-edge recording pill, collapsed and expanded, in both appearances.
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                for expanded in [false, true] {
                    // A slice of the screen's right edge: the band with the pill in its bulge.
                    let state = OverlayState()
                    state.isExpanded = expanded
                    state.isShowing = true
                    state.pillSize = CGSize(width: expanded ? 200 : 87, height: 40)
                    state.pillCenterFromTop = 320
                    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.contentView = NSHostingView(rootView: ZStack(alignment: .trailing) {
                        Theme.background
                        EdgeBand(recorder: recorder, state: state).frame(width: EdgeBand.width)
                        RecordingPill(recorder: recorder, state: state).padding(.trailing, 10)
                    }
                    .frame(width: 360, height: 640))
                    window.orderFront(nil)
                    await wait(1.2)
                    let name = "overlay-\(expanded ? "expanded" : "collapsed")-\(appearance == .aqua ? "light" : "dark")"
                    capture(window.contentView, to: dir.appendingPathComponent("\(name).png"))
                    window.close()
                }
            }
            NSApp.appearance = NSAppearance(named: .aqua)

            // Edge-band designs side by side (ours and three alternatives), for choosing one.
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                let state = OverlayState()
                state.isShowing = true
                state.pillSize = CGSize(width: 87, height: 40)
                state.pillCenterFromTop = 300
                func slice(_ label: String, _ band: some View) -> some View {
                    ZStack(alignment: .trailing) {
                        Theme.background
                        band.frame(width: EdgeBand.width)
                        RecordingPill(recorder: recorder, state: state).padding(.trailing, 10)
                    }
                    .frame(width: 300, height: 600)
                    .overlay(alignment: .topLeading) {
                        Text(label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary).padding(14)
                    }
                    .border(Theme.border)
                }
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = NSHostingView(rootView: HStack(spacing: 0) {
                    slice("1 · Rim line", EdgeBand(recorder: recorder, state: state))
                    slice("A · Scanner rail", EdgeBandVariantA(recorder: recorder, state: state))
                    slice("B · Meter ticks", EdgeBandVariantB(recorder: recorder, state: state))
                    slice("C · Striped tab", EdgeBandVariantC(recorder: recorder, state: state))
                })
                window.orderFront(nil)
                await wait(1.5)
                capture(window.contentView, to: dir.appendingPathComponent("gallery-\(appearance == .aqua ? "light" : "dark").png"))
                window.close()
            }
            NSApp.appearance = NSAppearance(named: .aqua)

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
        capture(mainWindow?.contentView?.superview ?? mainWindow?.contentView, to: url)
    }

    private static func capture(_ view: NSView?, to url: URL) {
        guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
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
                    if ProcessInfo.processInfo.environment["VOICENOTE_DEBUG_SEGMENTS"] != nil {
                        for segment in trackResults.flatMap(\.segments) {
                            let words = (segment.words ?? []).prefix(3).map { String(format: "%@@%.2f", $0.word, $0.start) }.joined(separator: " ")
                            print(String(format: "  whisper [%6.2f–%6.2f] %@ | %@", segment.start, segment.end, words, segment.text))
                        }
                    }
                    var diarization: DiarizationResult!
                    let time = try await clock.measure { diarization = try await identifier.diarize(url) }
                    diarizations[name] = diarization
                    let filled = try await transcriber.fillGaps(in: &trackResults, url: url, speech: diarization.speechSpans)
                    let unheard = Transcriber.dropUnheard(trackResults, speech: diarization.speechSpans)
                    if unheard > 0 { print("Dropped \(unheard) short lines with no speech under them") }
                    results[name] = trackResults
                    print("\n== \(name): \(diarization.speakerCount) speakers, diarized in \(time), \(filled) gaps re-transcribed")
                    // Voiceprint distances between this track's speakers, and how long each spoke.
                    let centroids = diarization.speakerCentroidEmbeddings.sorted { $0.key < $1.key }
                    for (a, ea) in centroids {
                        let seconds = diarization.segments.filter { $0.speaker.speakerId == a }.reduce(Float(0)) { $0 + $1.endTime - $1.startTime }
                        let distances = centroids.filter { $0.key != a }.map { String(format: "S%d %.3f", $0.key, SpeakerMatcher.cosineDistance(ea, $0.value)) }
                        print(String(format: "  S%d (%.0f s): ", a, seconds) + distances.joined(separator: ", "))
                    }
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

#if DEBUG
import MLX

/// Debug-only: `VoiceNote --summarize <meeting folder | demo> [--model <hugging face id>]`
/// writes the summary with timings and peak GPU memory, then quits. Used to compare models.
enum DebugSummarize {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--summarize"), args.indices.contains(flag + 1) else { return }
        let source = args[flag + 1]
        let model = args.firstIndex(of: "--model").flatMap { args.indices.contains($0 + 1) ? Summarizer.Model(rawValue: args[$0 + 1]) : nil } ?? .selected

        Task { @MainActor in
            let meeting: Meeting
            if source == "demo" {
                meeting = MockData.meetings[0]
            } else if source == "demo-long" {
                // ~20k tokens (about 1.5 hours of talk) from the samples repeated: for timing the
                // part-by-part path and its memory, not for judging summary quality.
                var long = MockData.meetings[0]
                let samples = MockData.meetings.prefix(3)
                long.speakers = samples.flatMap(\.speakers)
                long.utterances = (0..<40).flatMap { round in
                    samples.flatMap(\.utterances).map { utterance in
                        var copy = utterance
                        copy.start += Double(round) * 140
                        copy.end += Double(round) * 140
                        return copy
                    }
                }
                meeting = long
            } else {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: source).appendingPathComponent("meeting.json")),
                      let decoded = try? decoder.decode(Meeting.self, from: data) else {
                    print("Couldn't read meeting.json in \(source)")
                    exit(1)
                }
                meeting = decoded
            }

            let summarizer = Summarizer()
            let clock = ContinuousClock()
            do {
                print("Model: \(model.rawValue)")
                print("Transcript: \(meeting.utterances.count) lines, ~\(SummaryText.estimatedTokens(Prompts.transcript(meeting))) tokens")
                let loadTime = try await clock.measure {
                    try await summarizer.load(model) { print($0) }
                }
                print("Loaded in \(loadTime)")
                MLX.Memory.peakMemory = 0

                var firstText: ContinuousClock.Instant?
                let start = clock.now
                let output = try await MeetingPipeline.writeSummary(for: meeting, model: model, summarizer: summarizer, report: { print($0) }) { text in
                    if firstText == nil, !text.isEmpty { firstText = clock.now }
                }
                let total = clock.now - start
                let (title, body) = SummaryText.splitTitle(SummaryText.cleaned(output))
                print("\n== Title: \(title ?? "(none)")\n\(body)\n")
                print("First text after \(firstText.map { $0 - start } ?? .zero), done in \(total), ~\(SummaryText.estimatedTokens(output)) tokens written")
                print(String(format: "Peak GPU memory: %.2f GB", Double(MLX.Memory.peakMemory) / 1_073_741_824))
            } catch {
                print("FAILED: \(error)")
            }
            summarizer.unload()
            exit(0)
        }
    }
}
#endif

#if DEBUG
/// Debug-only: `VoiceNote --process <meeting folder>` copies a recorded meeting into a temporary
/// library and runs the app's real pipeline on it end to end (the original is untouched).
enum DebugProcess {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--process"), args.indices.contains(flag + 1) else { return }
        let source = URL(fileURLWithPath: args[flag + 1], isDirectory: true)

        Task { @MainActor in
            let library = MeetingLibrary(root: URL.temporaryDirectory.appendingPathComponent("VoiceNote-process-\(UUID().uuidString)", isDirectory: true))
            guard let id = UUID(uuidString: source.lastPathComponent) else {
                print("Expected a meeting folder named by its ID")
                exit(1)
            }
            try? FileManager.default.createDirectory(at: library.root, withIntermediateDirectories: true)
            try! FileManager.default.copyItem(at: source, to: library.folder(for: id))

            let store = MeetingStore(library: library)
            let pipeline = MeetingPipeline(store: store)
            let clock = ContinuousClock()
            let start = clock.now
            pipeline.process(id)

            var lastStatus = ""
            while true {
                let meeting = store.meeting(id)!
                let status = "\(meeting.status) \(pipeline.detail[id] ?? "")"
                if status != lastStatus {
                    print(String(format: "[%5.1fs] %@", (clock.now - start).components.seconds.doubleValue, status))
                    lastStatus = status
                }
                if meeting.status == .ready || { if case .failed = meeting.status { return true }; return false }() { break }
                try? await Task.sleep(for: .milliseconds(100))
            }

            let meeting = store.meeting(id)!
            print("\n== \(meeting.title)  (\(clock.now - start) total)")
            for utterance in meeting.utterances {
                print("[\(utterance.start.clockString)] \(meeting.speaker(utterance.speakerID)?.name ?? "?"): \(utterance.text)")
            }
            print("\n\(meeting.summary)")
            // Keep the result next to the source for scoring.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let resultURL = source.deletingLastPathComponent().appendingPathComponent("result.json")
            try? encoder.encode(meeting).write(to: resultURL)
            print("Saved \(resultURL.path)")
            try? FileManager.default.removeItem(at: library.root)
            exit(0)
        }
    }
}

private extension Int64 {
    var doubleValue: Double { Double(self) }
}
#endif

#if DEBUG
/// Debug-only: `VoiceNote --live <meeting folder> [--fast]` plays a recording's tracks into the live
/// transcriber at real-time speed and prints each line with how long after the speech it appeared.
/// With `--fast` audio is fed as quickly as possible (chunks are identical; lag isn't meaningful)
/// and the merged live transcript is saved as `live-result.json` next to the folder for scoring.
enum DebugLive {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--live"), args.indices.contains(flag + 1) else { return }
        let folder = URL(fileURLWithPath: args[flag + 1], isDirectory: true)

        Task { @MainActor in
            let tracks: [(AudioRecorder.Track, [Float])] = [(.mic, AudioRecorder.micFile), (.system, AudioRecorder.systemFile)].compactMap { track, name in
                (try? AudioProcessor.loadAudioAsFloatArray(fromPath: folder.appendingPathComponent(name).path)).map { (track, $0) }
            }
            let fast = args.contains("--fast")
            let live = LiveTranscriber()
            let clock = ContinuousClock()
            var start = clock.now
            var lags: [Double] = []
            var micLines: [TranscriptSegment] = [], systemLines: [TranscriptSegment] = []
            live.start { line in
                if line.track == .mic { micLines.append(line.segment) } else { systemLines.append(line.segment) }
                guard !fast else { return }
                let now = (clock.now - start).components
                let elapsed = Double(now.seconds) + Double(now.attoseconds) / 1e18
                let lag = elapsed - line.segment.end
                lags.append(lag)
                print(String(format: "[%5.1fs] lag %4.1fs  %@ [%5.1f–%5.1f] %@", elapsed, lag, line.track == .mic ? "Me    " : "System", line.segment.start, line.segment.end, line.segment.text))
            }
            // Give the model a moment to load, as it would while the user starts talking.
            try? await Task.sleep(for: .seconds(3))
            start = clock.now

            let block = 1_600 // 100 ms, like the capture callbacks
            let longest = tracks.map(\.1.count).max() ?? 0
            for offset in stride(from: 0, to: longest, by: block) {
                for (track, samples) in tracks where offset < samples.count {
                    live.append(Array(samples[offset..<min(offset + block, samples.count)]), track: track)
                }
                if !fast { try? await Task.sleep(until: start + .milliseconds(offset / 16), clock: clock) }
            }
            if fast {
                await live.finishAll()
                let merged = TranscriptMerger.merge(mic: micLines, system: systemLines, me: .me())
                let meeting = Meeting(title: "live", speakers: merged.speakers, utterances: merged.utterances)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                let url = folder.deletingLastPathComponent().appendingPathComponent("live-result.json")
                try? encoder.encode(meeting).write(to: url)
                print("Live transcript: \(merged.utterances.count) lines in \(clock.now - start). Saved \(url.path)")
                exit(0)
            }
            try? await Task.sleep(for: .seconds(4))
            await live.stop()
            let sorted = lags.sorted()
            if !sorted.isEmpty {
                print(String(format: "\n%d lines, median lag %.1fs, worst %.1fs", sorted.count, sorted[sorted.count / 2], sorted.last!))
            }
            exit(0)
        }
    }
}
#endif

#if DEBUG
/// Debug-only: `VoiceNote --correct-names <result.json> <meeting.json> <out.json>` applies the
/// name corrections from `meeting.json`'s title, notes and speakers to a saved transcript.
enum DebugCorrectNames {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--correct-names"), args.indices.contains(flag + 3) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            var result = try decoder.decode(Meeting.self, from: Data(contentsOf: URL(fileURLWithPath: args[flag + 1])))
            let source = try decoder.decode(Meeting.self, from: Data(contentsOf: URL(fileURLWithPath: args[flag + 2])))
            let corrector = source.nameCorrector
            print("Terms: \(corrector.terms.joined(separator: ", "))")
            var changes: [String: Int] = [:]
            for index in result.utterances.indices {
                let before = result.utterances[index].text
                let after = corrector.correct(before)
                for (old, new) in zip(before.split(separator: " "), after.split(separator: " ")) where old != new {
                    changes["\(old) → \(new)", default: 0] += 1
                }
                result.utterances[index].text = after
            }
            for (change, count) in changes.sorted(by: { $0.value > $1.value }) { print("  \(count)× \(change)") }
            try encoder.encode(result).write(to: URL(fileURLWithPath: args[flag + 3]))
        } catch {
            print("FAILED: \(error)")
        }
        exit(0)
    }
}
#endif

#if DEBUG
/// Debug-only: `VoiceNote --demo --overlay-check` starts a simulated recording, hides the app (as
/// if another app came forward), reports where the recording pill is, brings the app back and
/// checks the pill hides again.
@MainActor
enum DebugOverlayCheck {
    static func startIfRequested(recorder: RecordingController) {
        guard CommandLine.arguments.contains("--overlay-check") else { return }
        Task { @MainActor in
            func pill() -> NSWindow? { NSApp.windows.first { $0 is NSPanel && $0.level == .statusBar } }
            try? await Task.sleep(for: .seconds(1.5))
            recorder.start(template: .meeting)
            try? await Task.sleep(for: .seconds(1))
            func report(_ label: String) {
                if let pill = pill(), let screen = pill.screen {
                    print("\(label): pill visible=\(pill.isVisible) alpha=\(pill.alphaValue) frame=\(pill.frame) rightGap=\(screen.visibleFrame.maxX - pill.frame.maxX) allSpaces=\(pill.collectionBehavior.contains(.canJoinAllSpaces))")
                } else {
                    print("\(label): no pill")
                }
            }
            // Another app comes forward.
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
            try? await Task.sleep(for: .seconds(1.5))
            report("Finder in front")
            // Hover in and out, recording the panel's frame and look along the way.
            if let pill = pill(), let view = pill.contentView {
                let dir = URL(fileURLWithPath: CommandLine.arguments.last!, isDirectory: true)
                func hover(_ entering: Bool) {
                    let event = NSEvent.enterExitEvent(with: entering ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: pill.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
                    entering ? view.mouseEntered(with: event) : view.mouseExited(with: event)
                }
                func shot(_ name: String) {
                    print("  \(name): frame=\(pill.frame) rightGap=\((pill.screen?.visibleFrame.maxX ?? 0) - pill.frame.maxX)")
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
                    }
                }
                shot("0-collapsed")
                hover(true)
                try? await Task.sleep(for: .milliseconds(60)); shot("1-expanding")
                try? await Task.sleep(for: .milliseconds(500)); shot("2-expanded")
                hover(false)
                try? await Task.sleep(for: .milliseconds(120)); shot("3-collapsing")
                try? await Task.sleep(for: .milliseconds(600)); shot("4-collapsed")
            }
            NSApp.activate()
            try? await Task.sleep(for: .seconds(1.5))
            print("VoiceNote in front (isActive=\(NSApp.isActive)): pill visible=\(pill()?.isVisible ?? false) alpha=\(pill()?.alphaValue ?? -1)")
            // VoiceNote hidden with ⌘H.
            NSApp.hide(nil)
            try? await Task.sleep(for: .seconds(1.5))
            report("VoiceNote hidden")
            NSApp.unhide(nil)
            NSApp.activate()
            try? await Task.sleep(for: .seconds(1.5))
            print("VoiceNote back (isActive=\(NSApp.isActive)): pill visible=\(pill()?.isVisible ?? false) alpha=\(pill()?.alphaValue ?? -1)")
            // Turning the setting off hides it; turning it back on shows it again.
            UserDefaults.standard.set(false, forKey: RecordingOverlayController.enabledKey)
            try? await Task.sleep(for: .seconds(1))
            print("Setting off: pill visible=\(pill()?.isVisible ?? false)")
            UserDefaults.standard.removeObject(forKey: RecordingOverlayController.enabledKey)
            try? await Task.sleep(for: .seconds(1))
            print("Setting on: pill visible=\(pill()?.isVisible ?? false)")
            recorder.stop()
            try? await Task.sleep(for: .seconds(1))
            print("Recording stopped: pill visible=\(pill()?.isVisible ?? false)")
            exit(0)
        }
    }
}
#endif
