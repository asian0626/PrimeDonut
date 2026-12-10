import Foundation

public enum LyricsAlignmentOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case center
    case leading

    public var id: String { rawValue }
}

public enum LyricsGradientPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case sunset
    case ocean
    case neon
    case custom

    public var id: String { rawValue }
}

public struct LyricsStyleConfig: Codable, Equatable, Sendable {
    public var showTranslation: Bool
    public var keepCustomColors: Bool
    public var activeLineColor: RGBAColor
    public var inactiveLineColor: RGBAColor
    public var glowColor: RGBAColor
    public var gradientPreset: LyricsGradientPreset
    public var gradientStartColor: RGBAColor
    public var gradientEndColor: RGBAColor
    public var glowIntensity: Double
    public var blurStartDistance: Int
    public var blurStrength: Double
    public var pitchDegrees: Double
    public var yawDegrees: Double
    public var fontSize: Double
    public var lineSpacing: Double
    public var activeScale: Double
    public var alignment: LyricsAlignmentOption
    public var horizontalOffset: Double
    public var verticalGravity: Double

    public init(
        showTranslation: Bool = true,
        keepCustomColors: Bool = false,
        activeLineColor: RGBAColor = RGBAColor(hex: "#FFFFFF"),
        inactiveLineColor: RGBAColor = RGBAColor(red: 1, green: 1, blue: 1, alpha: 0.45),
        glowColor: RGBAColor = RGBAColor(hex: "#F59E0B"),
        gradientPreset: LyricsGradientPreset = .none,
        gradientStartColor: RGBAColor = RGBAColor(hex: "#FDE68A"),
        gradientEndColor: RGBAColor = RGBAColor(hex: "#F472B6"),
        glowIntensity: Double = 0.55,
        blurStartDistance: Int = 1,
        blurStrength: Double = 2.5,
        pitchDegrees: Double = 0,
        yawDegrees: Double = 0,
        fontSize: Double = 24,
        lineSpacing: Double = 16,
        activeScale: Double = 1.08,
        alignment: LyricsAlignmentOption = .center,
        horizontalOffset: Double = 0,
        verticalGravity: Double = 0.38
    ) {
        self.showTranslation = showTranslation
        self.keepCustomColors = keepCustomColors
        self.activeLineColor = activeLineColor
        self.inactiveLineColor = inactiveLineColor
        self.glowColor = glowColor
        self.gradientPreset = gradientPreset
        self.gradientStartColor = gradientStartColor
        self.gradientEndColor = gradientEndColor
        self.glowIntensity = glowIntensity
        self.blurStartDistance = blurStartDistance
        self.blurStrength = blurStrength
        self.pitchDegrees = pitchDegrees
        self.yawDegrees = yawDegrees
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.activeScale = activeScale
        self.alignment = alignment
        self.horizontalOffset = horizontalOffset
        self.verticalGravity = verticalGravity
    }

    public func clamped() -> LyricsStyleConfig {
        var copy = self
        copy.glowIntensity = min(max(glowIntensity, 0), 1)
        copy.blurStartDistance = min(max(blurStartDistance, 0), 4)
        copy.blurStrength = min(max(blurStrength, 0), 10)
        copy.pitchDegrees = min(max(pitchDegrees, -35), 35)
        copy.yawDegrees = min(max(yawDegrees, -35), 35)
        copy.fontSize = min(max(fontSize, 14), 40)
        copy.lineSpacing = min(max(lineSpacing, 4), 40)
        copy.activeScale = min(max(activeScale, 1.0), 1.35)
        copy.horizontalOffset = min(max(horizontalOffset, -60), 60)
        copy.verticalGravity = min(max(verticalGravity, 0.2), 0.7)
        return copy
    }
}
