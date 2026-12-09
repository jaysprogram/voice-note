import SwiftUI

/// A compact, solid tab gives the pill a rounded seat and two chamfered shoulders.
/// Fine diagonal cuts march down its screen-side edge and gain contrast with speech.
struct EdgeBandVariantC: View {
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
                let right = size.width
                let radius = pill.height / 2 + 2
                let noseX = right - 10 - pill.width + pill.height / 2
                let top = center - radius
                let bottom = center + radius
                var seat = Path()
                seat.move(to: CGPoint(x: right, y: top - 6))
                seat.addLine(to: CGPoint(x: right - 6, y: top))
                seat.addLine(to: CGPoint(x: noseX, y: top))
                seat.addArc(center: CGPoint(x: noseX, y: center), radius: radius,
                            startAngle: .degrees(-90), endAngle: .degrees(-270), clockwise: true)
                seat.addLine(to: CGPoint(x: right - 6, y: bottom))
                seat.addLine(to: CGPoint(x: right, y: bottom + 6))
                seat.closeSubpath()
                context.fill(seat, with: .color(paused ? Theme.textTertiary : Theme.accent))

                let active = state.isShowing && !paused
                let time = timeline.date.timeIntervalSinceReferenceDate
                if active {
                    let level = max(recorder.micLevels.last ?? 0, recorder.systemLevels.last ?? 0)
                    motion.step(width: pill.width, height: pill.height, center: center, level: CGFloat(level), at: time)
                }
                let pitch: CGFloat = 8
                let phase = active ? (time * 6).truncatingRemainder(dividingBy: pitch) : 0
                context.clip(to: seat)
                var cuts = Path()
                for y in stride(from: top - 2 * pitch + phase, through: bottom + 2 * pitch, by: pitch) {
                    cuts.move(to: CGPoint(x: right - 6, y: y + 4))
                    cuts.addLine(to: CGPoint(x: right, y: y))
                }
                let contrast = active ? 0.30 + 0.14 * motion.energy : 0.18
                context.stroke(cuts, with: .color(Theme.surface.opacity(contrast)), lineWidth: 1.5)
            }
            .drawingGroup()
        }
        .accessibilityHidden(true)
    }
}
