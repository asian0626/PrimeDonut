import Foundation

public struct PlayerInteractionHelpers: Sendable {
    public static func formatSelectedLyrics(
        lines: [LyricLine],
        selectedIDs: Set<UUID>,
        includeTranslation: Bool
    ) -> String {
        let blocks = lines
            .filter { selectedIDs.contains($0.id) }
            .map { line -> String in
                if includeTranslation, let trans = line.translation, !trans.isEmpty {
                    return "\(line.text)\n\(trans)"
                }
                return line.text
            }
        let separator = includeTranslation ? "\n\n" : "\n"
        return blocks.joined(separator: separator)
    }

    public static func blurRadius(lineDistance: Int, startDistance: Int, strength: Double) -> Double {
        let excess = lineDistance - max(0, startDistance)
        guard excess > 0 else { return 0 }
        let ratio = min(1.0, Double(excess) / 2.0)
        return max(0, strength) * ratio
    }

    public static func progressFraction(currentTime: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    public static func formattedTimestamp(_ seconds: TimeInterval) -> String {
        let safe = max(0, Int(seconds.rounded(.down)))
        let mins = safe / 60
        let secs = safe % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public static func accumulatedOffset(from start: ElementTransform, translation: CGSize) -> ElementTransform {
        ElementTransform(
            offsetX: start.offsetX + translation.width,
            offsetY: start.offsetY + translation.height,
            scale: start.scale
        ).clamped()
    }
}
