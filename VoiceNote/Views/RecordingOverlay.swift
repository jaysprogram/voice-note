import AppKit
import Observation
import SwiftUI

/// While recording, a green band glows along the right edge of the screen with a pill bulging out
/// of it, floating above every app (full-screen ones too), so it's always clear VoiceNote is
/// listening. The band ripples, carries a light flowing down it and swells with the voices it
/// hears; clicks pass straight through it. The pill is the interactive part: hovering slides out a
/// level meter, Pause and Stop, and clicking the icon opens the meeting. Both hide while VoiceNote
/// itself is in front, where the bottom bar shows the same thing.
@MainActor
final class RecordingOverlayController {
    static let enabledKey = "showRecordingOverlay"
    private static let heightKey = "overlayY"
    /// Gap between the pill and the screen edge.
    private static let edgeMargin: CGFloat = 10

    private let recorder: RecordingController
    private let store: MeetingStore
    private let state = OverlayState()
    private var panel: NSPanel?
    private var band: NSPanel?
    private var contentSize = CGSize(width: 120, height: 40)
    private var dragStart: (mouseY: CGFloat, panelY: CGFloat)?
    private var observers: [NSObjectProtocol] = []

    init(recorder: RecordingController, store: MeetingStore) {
        self.recorder = recorder
        self.store = store
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification, UserDefaults.didChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        })
        trackRecording()
    }

    /// Re-checks visibility whenever recording starts or stops.
    private func trackRecording() {
        withObservationTracking {
            _ = recorder.isActive
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.trackRecording()
            }
        }
    }

    private var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    private func update() {
        let shouldShow = recorder.isActive && !NSApp.isActive && isEnabled
        if shouldShow {
            let panel = self.panel ?? makePanel()
            guard !panel.isVisible, let band else { return }
            state.isExpanded = false
            state.isShowing = true
            place(on: NSScreen.main)
            for window in [band, panel] {
                window.alphaValue = 0
                window.orderFrontRegardless()
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                band.animator().alphaValue = 1
                panel.animator().alphaValue = 1
            }
        } else if let panel, let band, panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                band.animator().alphaValue = 0
                panel.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    // A recording may have restarted while fading out.
                    guard panel.alphaValue == 0 else { return }
                    panel.orderOut(nil)
                    band.orderOut(nil)
                    self.state.isShowing = false
                }
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        // Stay up when VoiceNote is hidden with ⌘H, which is when it's needed most.
        panel.canHide = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false

        let pill = RecordingPill(
            recorder: recorder,
            state: state,
            onOpen: { [weak self] in
                guard let self else { return }
                AppWindows.show(meeting: recorder.meetingID, in: store)
            },
            onDrag: { [weak self] phase in self?.drag(phase) },
            onSizeChange: { [weak self] size in self?.resize(to: size) }
        )
        // Pinned right: while the panel is still wide during a collapse, the pill shrinks toward
        // the screen edge, so shrinking the panel afterwards moves nothing.
        let host = FirstMouseHostingView(rootView: pill.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing))
        let container = HoverTrackingView { [weak self] hovering in
            guard let self, self.dragStart == nil else { return }
            withAnimation(.spring(duration: 0.3)) { self.state.isExpanded = hovering }
        }
        container.addSubview(host)
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        panel.contentView = container
        self.panel = panel
        band = makeBand()
        return panel
    }

    /// The glowing edge behind the pill. It never takes clicks.
    private func makeBand() -> NSPanel {
        let band = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        band.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        band.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        band.ignoresMouseEvents = true
        band.hidesOnDeactivate = false
        band.canHide = false
        band.isOpaque = false
        band.backgroundColor = .clear
        band.hasShadow = false
        band.isReleasedWhenClosed = false
        band.contentView = NSHostingView(rootView: EdgeStylePicker(recorder: recorder, state: state))
        return band
    }

    // MARK: Placement

    /// The pill reports its size as it expands and collapses; grow at once, but shrink only once
    /// the collapse animation is done so it isn't clipped. The right edge stays put.
    private func resize(to size: CGSize) {
        let growing = size.width > contentSize.width
        contentSize = size
        // The band's bulge follows the pill's size right away, so they open and close together.
        state.pillSize = size
        if growing {
            place()
        } else {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                if self.contentSize == size { self.place() }
            }
        }
    }

    private func place(on screen: NSScreen? = nil) {
        guard let panel, let area = (screen ?? panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let fraction = UserDefaults.standard.object(forKey: Self.heightKey) as? Double ?? 0.7
        let y = area.minY + (area.height - contentSize.height) * min(max(fraction, 0), 1)
        let frame = NSRect(x: area.maxX - contentSize.width - Self.edgeMargin, y: y, width: contentSize.width, height: contentSize.height)
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        band?.setFrame(NSRect(x: area.maxX - EdgeBand.width, y: area.minY, width: EdgeBand.width, height: area.height), display: true)
        state.pillSize = contentSize
        state.pillCenterFromTop = area.maxY - frame.midY
    }

    /// Dragging moves the pill up and down the edge; the height is remembered.
    private func drag(_ phase: RecordingPill.DragPhase) {
        guard let panel, let area = panel.screen?.visibleFrame else { return }
        let mouseY = NSEvent.mouseLocation.y
        switch phase {
        case .changed:
            if dragStart == nil { dragStart = (mouseY, panel.frame.minY) }
            guard let dragStart else { return }
            let y = min(max(dragStart.panelY + mouseY - dragStart.mouseY, area.minY), area.maxY - panel.frame.height)
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: y))
            state.pillCenterFromTop = area.maxY - panel.frame.midY
        case .ended:
            dragStart = nil
            let travel = area.height - panel.frame.height
            if travel > 0 {
                UserDefaults.standard.set(Double((panel.frame.minY - area.minY) / travel), forKey: Self.heightKey)
            }
        }
    }
}

@Observable
final class OverlayState {
    var isExpanded = false
    /// Whether the overlay is on screen (the band only animates while it is).
    var isShowing = false
    /// Where the pill is, for the band's bulge: its size, and its center measured from the top
    /// of the band (the screen's usable area).
    var pillSize = CGSize(width: 90, height: 40)
    var pillCenterFromTop: CGFloat = 300
}

/// Shows the edge design chosen in Settings (while trying out designs).
struct EdgeStylePicker: View {
    static let key = "overlayEdgeStyle"
    static let styles = [("rim", "1 · Rim line"), ("a", "A · Scanner rail"), ("b", "B · Meter ticks"), ("c", "C · Striped tab")]

    let recorder: RecordingController
    let state: OverlayState
    @AppStorage(Self.key) private var style = "rim"

    var body: some View {
        switch style {
        case "a": EdgeBandVariantA(recorder: recorder, state: state)
        case "b": EdgeBandVariantB(recorder: recorder, state: state)
        case "c": EdgeBandVariantC(recorder: recorder, state: state)
        default: EdgeBand(recorder: recorder, state: state)
        }
    }
}

/// The glowing green edge: a thin band along the screen's right edge that bulges around the pill.
/// Its edge ripples and a highlight flows down it while recording; the ripples swell with the
/// loudest voice. Paused, it settles into a still grey line.
struct EdgeBand: View {
    /// Wide enough for the bulge around an expanded pill, plus its glow.
    static let width: CGFloat = 280

    let recorder: RecordingController
    let state: OverlayState
    @State private var motion = BandMotion()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !state.isShowing)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let isPaused = recorder.state == .paused
                let level = CGFloat(max(recorder.micLevels.last ?? 0, recorder.systemLevels.last ?? 0))
                motion.step(
                    width: state.pillSize.width + 15, // the pill, its gap to the edge, and a rim
                    height: state.pillSize.height,
                    center: state.pillCenterFromTop,
                    level: isPaused ? 0 : level,
                    at: time
                )
                let path = motion.shape(in: size, time: time, isPaused: isPaused)
                // Hard-edged and quiet: a solid shape, no glow. The line thickens a little with voices.
                context.fill(path, with: .color(isPaused ? Theme.textTertiary : Theme.accent))

                // A faint light running down the line, like a progress shimmer.
                guard !isPaused else { return }
                let travel = size.height + 500
                let y = (time * 140).truncatingRemainder(dividingBy: travel) - 250
                context.clip(to: path)
                context.fill(Path(CGRect(x: 0, y: y - 120, width: size.width, height: 240)), with: .linearGradient(
                    Gradient(colors: [.white.opacity(0), .white.opacity(0.35), .white.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: y - 120),
                    endPoint: CGPoint(x: 0, y: y + 120)
                ))
            }
            // Render on the GPU: this redraws 20 times a second for the length of a meeting.
            .drawingGroup()
        }
        .accessibilityHidden(true)
    }
}

/// The band's moving parts, eased from frame to frame so it follows the pill and the voices
/// smoothly instead of jumping.
final class BandMotion {
    private var width: CGFloat?
    private var height: CGFloat = 40
    private var center: CGFloat = 300
    private var lastTime: TimeInterval?
    /// 0…1: how loud it is right now, rising fast and falling slowly.
    private(set) var energy: CGFloat = 0

    func step(width target: CGFloat, height: CGFloat, center: CGFloat, level: CGFloat, at time: TimeInterval) {
        let elapsed = min(time - (lastTime ?? time), 0.1)
        lastTime = time
        guard let width else {
            (self.width, self.height, self.center) = (target, height, center)
            return
        }
        let follow = 1 - exp(-elapsed * 14)
        self.width = width + (target - width) * follow
        self.height += (height - self.height) * follow
        self.center += (center - self.center) * follow
        energy += (level - energy) * (1 - exp(-elapsed * (level > energy ? 10 : 2.5)))
    }

    /// The outline: a thin line along the right edge (tapering off at the top and bottom, and
    /// breathing very slightly) with a tab around the pill: the pill's own rounded shape plus a
    /// rim, joined to the line by small rounded corners, as if the pill flowed out of the edge.
    func shape(in size: CGSize, time: TimeInterval, isPaused: Bool) -> Path {
        let right = size.width
        let tabWidth = width ?? 100
        let radius = height / 2 + 5 // pill radius plus the rim
        let fillet: CGFloat = 14
        func line(at y: CGFloat) -> CGFloat {
            let taper = min(1, max(0, min(y, size.height - y) / 160))
            let breath = isPaused ? 0 : sin(y / 90 + time * 1.3) * 0.6
            return (3.5 + energy * 2.5 + breath) * taper
        }
        let top = center - radius, bottom = center + radius
        let arcCenter = right - tabWidth + radius

        var path = Path()
        path.move(to: CGPoint(x: right, y: 0))
        for y in stride(from: CGFloat(0), to: top - fillet, by: 3) {
            path.addLine(to: CGPoint(x: right - line(at: y), y: y))
        }
        // Into the tab: a rounded inside corner, along the rim, around the pill's end, and back.
        let above = line(at: top - fillet)
        path.addLine(to: CGPoint(x: right - above, y: top - fillet))
        path.addQuadCurve(to: CGPoint(x: right - above - fillet, y: top), control: CGPoint(x: right - above, y: top))
        path.addLine(to: CGPoint(x: arcCenter, y: top))
        for step in 0...24 {
            let angle = -Double.pi / 2 + Double.pi * Double(step) / 24
            path.addLine(to: CGPoint(x: arcCenter - radius * cos(angle), y: center + radius * sin(angle)))
        }
        let below = line(at: bottom + fillet)
        path.addLine(to: CGPoint(x: right - below - fillet, y: bottom))
        path.addQuadCurve(to: CGPoint(x: right - below, y: bottom + fillet), control: CGPoint(x: right - below, y: bottom))
        for y in stride(from: bottom + fillet, through: size.height, by: 3) {
            path.addLine(to: CGPoint(x: right - line(at: y), y: y))
        }
        path.addLine(to: CGPoint(x: right, y: size.height))
        path.closeSubpath()
        return path
    }
}

/// The pill itself: VoiceNote's mark with a recording dot and the time; when expanded, a level
/// meter, Pause/Resume and Stop.
struct RecordingPill: View {
    enum DragPhase { case changed, ended }

    let recorder: RecordingController
    let state: OverlayState
    var onOpen: () -> Void = {}
    var onDrag: (DragPhase) -> Void = { _ in }
    var onSizeChange: (CGSize) -> Void = { _ in }
    @State private var controlsWidth: CGFloat = 120

    var body: some View {
        let isPaused = recorder.state == .paused
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 9) {
                    mark(isPaused: isPaused)
                    Text(recorder.elapsed.clockString)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            .buttonStyle(.plain)
            .help("Open this meeting in VoiceNote")
            .accessibilityLabel("VoiceNote is \(isPaused ? "paused" : "recording"), \(recorder.elapsed.clockString)")
            .accessibilityHint("Opens the meeting")

            // The controls are always laid out; expanding animates their width open from zero,
            // so the capsule itself slides open and shut instead of leaving an empty gap.
            HStack(spacing: 8) {
                MiniMeter(levels: zip(recorder.micLevels.suffix(6), recorder.systemLevels.suffix(6)).map { max($0, $1) })
                    .opacity(isPaused ? 0.35 : 1)
                Rectangle()
                    .fill(Theme.border)
                    .frame(width: 1, height: 18)
                PillButton(systemName: isPaused ? "play.fill" : "pause.fill", help: isPaused ? "Resume" : "Pause", tint: Theme.textSecondary) {
                    recorder.togglePause()
                }
                PillButton(systemName: "stop.fill", help: "Stop & Summarize", tint: Theme.recording) {
                    recorder.stop()
                }
            }
            .padding(.leading, 10)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { controlsWidth = $0 }
            .frame(width: state.isExpanded ? controlsWidth : 0, alignment: .leading)
            .clipped()
            .opacity(state.isExpanded ? 1 : 0)
            .allowsHitTesting(state.isExpanded)
            .accessibilityHidden(!state.isExpanded)
        }
        .padding(.leading, 6)
        .padding(.trailing, state.isExpanded ? 8 : 14)
        .padding(.vertical, 6)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.border))
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in onDrag(.changed) }
                .onEnded { _ in onDrag(.ended) }
        )
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSizeChange($0) }
        .accessibilityElement(children: .contain)
    }

    private func mark(isPaused: Bool) -> some View {
        Image(systemName: "waveform")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Theme.accent, in: Circle())
            .overlay(alignment: .topTrailing) {
                Group {
                    if isPaused {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 5.5, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 11, height: 11)
                            .background(Theme.textSecondary, in: Circle())
                    } else {
                        Circle()
                            .fill(Theme.recording)
                            .frame(width: 10, height: 10)
                            .phaseAnimator([1.0, 0.35]) { dot, opacity in dot.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.8) }
                    }
                }
                .overlay(Circle().stroke(Theme.surface, lineWidth: 2))
                .offset(x: 3, y: -3)
            }
    }
}

private struct MiniMeter: View {
    let levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3, height: 4 + CGFloat(levels[index]) * 14)
            }
        }
        .frame(height: 18)
        .animation(.easeOut(duration: 0.1), value: levels)
        .accessibilityHidden(true)
    }
}

private struct PillButton: View {
    let systemName: String
    let help: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .hoverBackground(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Lets the first click on the pill act right away, even though VoiceNote isn't the active app.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Reports the mouse entering and leaving, even while another app is active (SwiftUI's hover
/// tracking only follows the mouse while the app is active).
private final class HoverTrackingView: NSView {
    private let onHover: (Bool) -> Void

    init(onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}
