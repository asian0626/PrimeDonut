import SwiftUI

struct AmbiencePulseView: View {
    let intensity: Double
    let isPlaying: Bool
    let primaryColor: Color
    let secondaryColor: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = isPlaying ? (0.85 + 0.15 * sin(t * 2.2)) : 0.75
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [primaryColor.opacity(0.45 * intensity), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 260
                        )
                    )
                    .scaleEffect(pulse)
                    .offset(x: -70, y: -140)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [secondaryColor.opacity(0.35 * intensity), .clear],
                            center: .center,
                            startRadius: 10,
                            endRadius: 240
                        )
                    )
                    .scaleEffect(1.9 - pulse)
                    .offset(x: 90, y: 120)
            }
            .allowsHitTesting(false)
        }
    }
}
