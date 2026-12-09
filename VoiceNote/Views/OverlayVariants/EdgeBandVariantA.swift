import SwiftUI

/// A hairline rail takes a rounded detour around the pill. A short green scanner
/// travels along the entire contour, lengthening slightly when voices pick up.
struct EdgeBandVariantA: View {
    let recorder: RecordingController
    let state: OverlayState
    @State private var motion = BandMotion()

    init(recorder: RecordingController, state: OverlayState) {
        self.recorder = recorder
        self.state = state
    }

    var body: some View {
        let paused = recorder.state == .paused
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !state.isShowing || paused)) { timeline in
            Canvas { context, size in
                let pill = state.pillSize
                let center = state.pillCenterFromTop
                let railX = size.width - 1
                let radius = pill.height / 2 + 2.5
                let top = center - radius
                let bottom = center + radius
                let noseX = size.width - 10 - pill.width + pill.height / 2
                var rail = Path()
                rail.move(to: CGPoint(x: railX, y: min(0, top)))
                rail.addLine(to: CGPoint(x: railX, y: top))
                rail.addLine(to: CGPoint(x: noseX, y: top))
                rail.addArc(center: CGPoint(x: noseX, y: center), radius: radius,
                            startAngle: .degrees(-90), endAngle: .degrees(-270), clockwise: true)
                rail.addLine(to: CGPoint(x: railX, y: bottom))
                rail.addLine(to: CGPoint(x: railX, y: max(size.height, bottom)))

                let ink = paused ? Theme.textTertiary : Theme.accent
                context.stroke(rail, with: .color(ink.opacity(0.52)), lineWidth: 1)
                guard state.isShowing, !paused else { return }

                let time = timeline.date.timeIntervalSinceReferenceDate
                let level = max(recorder.micLevels.last ?? 0, recorder.systemLevels.last ?? 0)
                motion.step(width: pill.width, height: pill.height, center: center, level: CGFloat(level), at: time)
                let length = max(1, max(0, top) + 2 * (railX - noseX) + .pi * radius + max(0, size.height - bottom))
                let span = min(1, (28 + 16 * motion.energy) / length)
                let sweep = (1 - cos(time * .pi / 8)) / 2
                let start = sweep * (1 - span)
                context.stroke(rail.trimmedPath(from: start, to: start + span),
                               with: .color(ink), lineWidth: 2)
            }
            .drawingGroup()
        }
        .accessibilityHidden(true)
    }
}
