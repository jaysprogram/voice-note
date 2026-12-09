import SwiftUI

/// Two ranks of meter ticks radiate from the pill, with longer registration marks
/// framing its flat sides. Speech widens the band of ticks caught by each passing wave.
struct EdgeBandVariantB: View {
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
                let active = state.isShowing && !paused
                let ink = paused ? Theme.textTertiary : Theme.accent
                let time = timeline.date.timeIntervalSinceReferenceDate
                if active {
                    let level = max(recorder.micLevels.last ?? 0, recorder.systemLevels.last ?? 0)
                    motion.step(width: pill.width, height: pill.height, center: center, level: CGFloat(level), at: time)
                }

                let pitch: CGFloat = 9
                let travel = active ? (time * 32).truncatingRemainder(dividingBy: 180) : 0
                let waveRadius = 15 + 24 * motion.energy
                let rootWidth = 10 + pill.width / 2
                for direction: CGFloat in [-1, 1] {
                    let root = center + direction * (pill.height / 2 + 3)
                    let mark = CGRect(x: size.width - rootWidth, y: root - 0.5, width: rootWidth, height: 1)
                    context.fill(Path(mark), with: .color(ink.opacity(0.55)))

                    let reach = direction < 0 ? root : size.height - root
                    guard reach >= pitch else { continue }
                    for index in 1...Int(reach / pitch) {
                        let offset = CGFloat(index) * pitch
                        let major = index.isMultiple(of: 5)
                        let width: CGFloat = major ? 6 : 3
                        let tick = CGRect(x: size.width - width, y: root + direction * offset - 1,
                                          width: width, height: 2)
                        let phase = abs(offset.truncatingRemainder(dividingBy: 180) - travel)
                        let distance = min(phase, 180 - phase)
                        let light = active ? max(0, 1 - distance / waveRadius) : 0
                        let opacity = (major ? 0.34 : 0.22) + 0.48 * light
                        context.fill(Path(tick), with: .color(ink.opacity(opacity)))
                    }
                }
            }
            .drawingGroup()
        }
        .accessibilityHidden(true)
    }
}
