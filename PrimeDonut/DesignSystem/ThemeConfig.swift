import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum AccentPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case amberGold
    case tealLake
    case sakuraPink
    case starBlue
    case lavenderPurple
    case cyberCyan
    case peachPink
    case gildedBlack
    case emeraldGreen

    public var id: String { rawValue }

    public var hexColor: String {
        switch self {
        case .amberGold: return "#F59E0B"
        case .tealLake: return "#14B8A6"
        case .sakuraPink: return "#F472B6"
        case .starBlue: return "#3B82F6"
        case .lavenderPurple: return "#A855F7"
        case .cyberCyan: return "#06B6D4"
        case .peachPink: return "#FB7185"
        case .gildedBlack: return "#D4AF37"
        case .emeraldGreen: return "#10B981"
        }
    }

    public var localizationKey: String {
        "theme.preset.\(rawValue)"
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

public enum UISurfaceStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case softDefault
    case crystalClear
    case compactLight
    case outlinedHighlight

    public var id: String { rawValue }
}

public enum ProgressBarStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case shimmer
    case glow
    case aurora
    case wave

    public var id: String { rawValue }
}

public struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
        self.alpha = min(max(alpha, 0), 1)
    }

    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }

    public init(swiftUIColor: Color) {
        #if canImport(UIKit)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        if UIColor(swiftUIColor).getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.init(red: r, green: g, blue: b, alpha: a)
        } else {
            self.init(red: 1, green: 1, blue: 1, alpha: 1)
        }
        #elseif canImport(AppKit)
        if let converted = NSColor(swiftUIColor).usingColorSpace(.sRGB) {
            self.init(
                red: converted.redComponent,
                green: converted.greenComponent,
                blue: converted.blueComponent,
                alpha: converted.alphaComponent
            )
        } else {
            self.init(red: 1, green: 1, blue: 1, alpha: 1)
        }
        #endif
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

public struct ThemeConfig: Codable, Equatable, Sendable {
    public var accentPreset: AccentPreset
    public var useCustomAccentColor: Bool
    public var customAccentColor: RGBAColor
    public var appearanceMode: AppearanceMode
    public var surfaceStyle: UISurfaceStyle
    public var progressBarStyle: ProgressBarStyle
    public var globalWallpaperSync: Bool
    public var useCustomBackgroundColor: Bool
    public var customBackgroundColor: RGBAColor
    public var customAnnotationColor: RGBAColor?
    public var customFontPostScriptName: String?
    public var ambiencePulseIntensity: Double
    public var circularCoverMode: Bool
    public var rotateCircularCover: Bool

    public init(
        accentPreset: AccentPreset = .amberGold,
        useCustomAccentColor: Bool = false,
        customAccentColor: RGBAColor = RGBAColor(hex: "#F59E0B"),
        appearanceMode: AppearanceMode = .dark,
        surfaceStyle: UISurfaceStyle = .softDefault,
        progressBarStyle: ProgressBarStyle = .aurora,
        globalWallpaperSync: Bool = true,
        useCustomBackgroundColor: Bool = false,
        customBackgroundColor: RGBAColor = RGBAColor(hex: "#000000"),
        customAnnotationColor: RGBAColor? = nil,
        customFontPostScriptName: String? = nil,
        ambiencePulseIntensity: Double = 0.65,
        circularCoverMode: Bool = false,
        rotateCircularCover: Bool = true
    ) {
        self.accentPreset = accentPreset
        self.useCustomAccentColor = useCustomAccentColor
        self.customAccentColor = customAccentColor
        self.appearanceMode = appearanceMode
        self.surfaceStyle = surfaceStyle
        self.progressBarStyle = progressBarStyle
        self.globalWallpaperSync = globalWallpaperSync
        self.useCustomBackgroundColor = useCustomBackgroundColor
        self.customBackgroundColor = customBackgroundColor
        self.customAnnotationColor = customAnnotationColor
        self.customFontPostScriptName = customFontPostScriptName
        self.ambiencePulseIntensity = ambiencePulseIntensity
        self.circularCoverMode = circularCoverMode
        self.rotateCircularCover = rotateCircularCover
    }

    public var resolvedAccentColor: Color {
        useCustomAccentColor ? customAccentColor.color : RGBAColor(hex: accentPreset.hexColor).color
    }

    public var resolvedAccentRGBA: RGBAColor {
        useCustomAccentColor ? customAccentColor : RGBAColor(hex: accentPreset.hexColor)
    }

    public func clamped() -> ThemeConfig {
        var copy = self
        copy.ambiencePulseIntensity = min(max(ambiencePulseIntensity, 0), 1)
        return copy
    }
}
