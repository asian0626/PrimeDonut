import SwiftUI

struct ProgressBarStylesView: View {
    let style: ProgressBarStyle
    let currentTime: TimeInterval
    let duration: TimeInterval
    let accentColor: Color
    let secondaryColor: Color
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    private var activeFraction: Double {
        dragFraction ?? PlayerInteractionHelpers.progressFraction(currentTime: currentTime, duration: duration)
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, size in
                        let width = max(1, size.width)
                        let midY = size.height / 2
                        let progressWidth = width * activeFraction

                        // Track background
                        let bgRect = CGRect(x: 0, y: midY - 2.5, width: width, height: 5)
                        context.fill(Path(roundedRect: bgRect, cornerRadius: 2.5), with: .color(.white.opacity(0.22)))

                        switch style {
                        case .shimmer:
                            let fillRect = CGRect(x: 0, y: midY - 3, width: progressWidth, height: 6)
                            let shimmerOffset = (sin(phase * 2.5) + 1) / 2
                            let gradient = Gradient(colors: [accentColor, .white.opacity(0.95), secondaryColor])
                            context.fill(
                                Path(roundedRect: fillRect, cornerRadius: 3),
                                with: .linearGradient(
                                    gradient,
                                    startPoint: CGPoint(x: max(0, progressWidth * shimmerOffset - 30), y: midY),
                                    endPoint: CGPoint(x: progressWidth * shimmerOffset + 30, y: midY)
                                )
                            )
                        case .glow:
                            let glowRect = CGRect(x: 0, y: midY - 5, width: progressWidth, height: 10)
                            context.fill(Path(roundedRect: glowRect, cornerRadius: 5), with: .color(accentColor.opacity(0.35)))
                            let coreRect = CGRect(x: 0, y: midY - 2.5, width: progressWidth, height: 5)
                            context.fill(Path(roundedRect: coreRect, cornerRadius: 2.5), with: .color(accentColor))
                        case .aurora:
                            let fillRect = CGRect(x: 0, y: midY - 3.5, width: progressWidth, height: 7)
                            let grad = Gradient(colors: [accentColor, secondaryColor, .cyan.opacity(0.85)])
                            context.fill(
                                Path(roundedRect: fillRect, cornerRadius: 3.5),
                                with: .linearGradient(
                                    grad,
                                    startPoint: CGPoint(x: 0, y: midY),
                                    endPoint: CGPoint(x: max(1, progressWidth), y: midY)
                                )
                            )
                        case .wave:
                            var path = Path()
                            path.move(to: CGPoint(x: 0, y: midY))
                            let step = 4.0
                            var x = 0.0
                            while x <= progressWidth {
                                let y = midY + sin((x / 18.0) - phase * 4.0) * 3.5
                                path.addLine(to: CGPoint(x: x, y: y))
                                x += step
                            }
                            context.stroke(path, with: .color(accentColor), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        }

                        // Thumb
                        let thumbX = min(max(6, progressWidth), width - 6)
                        let thumbRect = CGRect(x: thumbX - 6, y: midY - 6, width: 12, height: 12)
                        context.fill(Path(ellipseIn: thumbRect), with: .color(.white))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let width = max(1, geo.size.width)
                            dragFraction = min(max(value.location.x / width, 0), 1)
                        }
                        .onEnded { value in
                            let width = max(1, geo.size.width)
                            let frac = min(max(value.location.x / width, 0), 1)
                            dragFraction = nil
                            onSeek(duration * frac)
                        }
                )
            }
            .frame(height: 24)

            HStack {
                Text(PlayerInteractionHelpers.formattedTimestamp(duration * activeFraction))
                Spacer()
                Text(PlayerInteractionHelpers.formattedTimestamp(duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
        }
    }
}
