import Testing
import CoreGraphics
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct CoverPaletteTests {
    private func makeSolidCGImage(red: UInt8, green: UInt8, blue: UInt8) throws -> CGImage {
        let width = 64
        let height = 64
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = red
            bytes[i + 1] = green
            bytes[i + 2] = blue
            bytes[i + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try #require(context.makeImage())
    }

    @Test func extractsDominantHueAndSafeForegroundContrast() throws {
        let redImage = try makeSolidCGImage(red: 220, green: 30, blue: 40)
        let redPalette = CoverPaletteExtractor.extract(from: redImage)
        #expect(redPalette.dominant.red > 0.7)
        #expect(redPalette.dominant.green < 0.25)
        #expect(redPalette.prefersLightForeground == true)

        let whiteImage = try makeSolidCGImage(red: 250, green: 250, blue: 250)
        let whitePalette = CoverPaletteExtractor.extract(from: whiteImage)
        #expect(whitePalette.dominant.red > 0.9)
        #expect(whitePalette.dominant.green > 0.9)
        #expect(whitePalette.dominant.blue > 0.9)
        #expect(whitePalette.prefersLightForeground == false)
    }
}
