import AppKit
import Observation
import SwiftUI

/// A small pill docked to the right edge of the screen while recording, floating above every
/// app (full-screen ones too), so it's always clear VoiceNote is listening. Hovering slides out
/// a level meter, Pause and Stop; clicking the icon opens the meeting. It hides while VoiceNote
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
            guard !panel.isVisible else { return }
            state.isExpanded = false
            place(on: NSScreen.main)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        } else if let panel, panel.isVisible {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 0 } completionHandler: {
                MainActor.assumeIsolated {
                    // A recording may have restarted while fading out.
                    if panel.alphaValue == 0 { panel.orderOut(nil) }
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
        return panel
    }

    // MARK: Placement

    /// The pill reports its size as it expands and collapses; grow at once, but shrink only once
    /// the collapse animation is done so it isn't clipped. The right edge stays put.
    private func resize(to size: CGSize) {
        let growing = size.width > contentSize.width
        contentSize = size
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
