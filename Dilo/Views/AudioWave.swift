import SwiftUI

/// Neither the clock nor a synthetic signal determines bar heights. The timeline
/// only invalidates the view to display new input or output samples.
struct AudioWave: View {
    let history: AudioHistory
    let running: Bool
    let label: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var gain = 1.0
    @GestureState private var magnification = 1.0

    var body: some View {
        let scale = min(5.0, max(0.3, gain * magnification))
        Button(action: action) {
            TimelineView(.animation(minimumInterval: reduced ? 0.15 : 1.0 / 30.0, paused: !running)) { _ in
                let peaks = history.read()
                Canvas { context, size in
                    let middle = size.height / 2
                    let step = size.width / CGFloat(peaks.count)
                    var trace = Path()
                    for (index, peak) in peaks.enumerated() {
                        let x = (CGFloat(index) + 0.5) * step
                        let up = min(1, sqrt(Double(peak.high)) * 1.5 * scale)
                        let down = min(1, sqrt(Double(-peak.low)) * 1.5 * scale)
                        trace.move(to: CGPoint(x: x, y: middle - max(0.42, middle * 0.94 * up)))
                        trace.addLine(to: CGPoint(x: x, y: middle + max(0.42, middle * 0.94 * down)))
                    }
                    context.stroke(trace, with: .color(.white),
                                   style: StrokeStyle(lineWidth: max(1, step * 0.70), lineCap: .round))
                }
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .white, location: 0.1),
                .init(color: .white, location: 0.97), .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .simultaneousGesture(MagnifyGesture()
            .updating($magnification) { value, state, _ in state = Double(value.magnification) }
            .onEnded { value in gain = min(5, max(0.3, gain * Double(value.magnification))) })
    }
}
