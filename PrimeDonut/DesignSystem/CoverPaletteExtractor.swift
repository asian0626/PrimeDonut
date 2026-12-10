import Foundation
import CoreGraphics
import SwiftUI

public struct ColorComponents: Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }

    public var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }
}

public struct CoverPalette: Equatable, Sendable {
    public var dominant: ColorComponents
    public var secondary: ColorComponents
    public var highlight: ColorComponents
    public var prefersLightForeground: Bool

    public init(
        dominant: ColorComponents,
        secondary: ColorComponents,
        highlight: ColorComponents,
        prefersLightForeground: Bool
    ) {
        self.dominant = dominant
        self.secondary = secondary
        self.highlight = highlight
        self.prefersLightForeground = prefersLightForeground
    }

    public static let fallback = CoverPalette(
        dominant: ColorComponents(red: 0.14, green: 0.12, blue: 0.22),
        secondary: ColorComponents(red: 0.24, green: 0.16, blue: 0.34),
        highlight: ColorComponents(red: 0.96, green: 0.62, blue: 0.18),
        prefersLightForeground: true
    )
}

public struct CoverPaletteExtractor: Sendable {
    public static func extract(from cgImage: CGImage) -> CoverPalette {
        let size = 64
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &bytes,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        struct Bucket {
            var count: Int = 0
            var sumR: Double = 0
            var sumG: Double = 0
            var sumB: Double = 0
            var saturationSum: Double = 0
        }

        var buckets: [Int: Bucket] = [:]
        var totalR: Double = 0
        var totalG: Double = 0
        var totalB: Double = 0
        var pixelCount: Double = 0

        for idx in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Double(bytes[idx + 3]) / 255.0
            guard alpha > 0.2 else { continue }
            let r = Double(bytes[idx]) / 255.0
            let g = Double(bytes[idx + 1]) / 255.0
            let b = Double(bytes[idx + 2]) / 255.0

            totalR += r
            totalG += g
            totalB += b
            pixelCount += 1

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0

            let qR = Int((r * 7).rounded())
            let qG = Int((g * 7).rounded())
            let qB = Int((b * 7).rounded())
            let key = (qR << 6) | (qG << 3) | qB

            var bucket = buckets[key] ?? Bucket()
            bucket.count += 1
            bucket.sumR += r
            bucket.sumG += g
            bucket.sumB += b
            bucket.saturationSum += saturation
            buckets[key] = bucket
        }

        guard pixelCount > 0 else { return .fallback }

        let ranked = buckets.values.sorted { lhs, rhs in
            let lhsWeight = Double(lhs.count) * (1.0 + (lhs.saturationSum / Double(lhs.count)) * 0.8)
            let rhsWeight = Double(rhs.count) * (1.0 + (rhs.saturationSum / Double(rhs.count)) * 0.8)
            return lhsWeight > rhsWeight
        }

        let avg = ColorComponents(
            red: totalR / pixelCount,
            green: totalG / pixelCount,
            blue: totalB / pixelCount
        )

        func averageBucket(_ bucket: Bucket) -> ColorComponents {
            let c = Double(bucket.count)
            return ColorComponents(red: bucket.sumR / c, green: bucket.sumG / c, blue: bucket.sumB / c)
        }

        let dominant = ranked.first.map(averageBucket) ?? avg
        let secondary = ranked.dropFirst().first.map(averageBucket) ?? ColorComponents(
            red: max(0, dominant.red * 0.72),
            green: max(0, dominant.green * 0.72),
            blue: max(0, dominant.blue * 0.82)
        )
        let highlight = ranked.max { lhs, rhs in
            (lhs.saturationSum / Double(lhs.count)) < (rhs.saturationSum / Double(rhs.count))
        }.map(averageBucket) ?? dominant

        // WCAG contrast threshold: light background uses dark foreground; darker/rich covers use light foreground
        let prefersLight = dominant.relativeLuminance < 0.55
        return CoverPalette(
            dominant: dominant,
            secondary: secondary,
            highlight: highlight,
            prefersLightForeground: prefersLight
        )
    }
}
