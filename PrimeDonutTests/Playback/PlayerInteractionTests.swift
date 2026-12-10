import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct PlayerInteractionTests {
    @Test func formatsSelectedLyricLinesWithAndWithoutTranslations() {
        let lines = [
            LyricLine(id: UUID(), time: 1.0, text: "First line", translation: "第一行"),
            LyricLine(id: UUID(), time: 5.0, text: "Second line", translation: nil),
            LyricLine(id: UUID(), time: 9.0, text: "Third line", translation: "第三行")
        ]
        let selected: Set<UUID> = [lines[0].id, lines[2].id]

        let withTranslation = PlayerInteractionHelpers.formatSelectedLyrics(
            lines: lines,
            selectedIDs: selected,
            includeTranslation: true
        )
        #expect(withTranslation == "First line\n第一行\n\nThird line\n第三行")

        let withoutTranslation = PlayerInteractionHelpers.formatSelectedLyrics(
            lines: lines,
            selectedIDs: selected,
            includeTranslation: false
        )
        #expect(withoutTranslation == "First line\nThird line")
    }

    @Test func computesBlurRadiusFromDistanceAndBlurStartDistance() {
        #expect(PlayerInteractionHelpers.blurRadius(lineDistance: 0, startDistance: 1, strength: 4.0) == 0)
        #expect(PlayerInteractionHelpers.blurRadius(lineDistance: 1, startDistance: 1, strength: 4.0) == 0)
        #expect(PlayerInteractionHelpers.blurRadius(lineDistance: 2, startDistance: 1, strength: 4.0) == 2.0)
        #expect(PlayerInteractionHelpers.blurRadius(lineDistance: 4, startDistance: 1, strength: 4.0) == 4.0)
    }

    @Test func clampsProgressFractionAndSeekTime() {
        #expect(PlayerInteractionHelpers.progressFraction(currentTime: -5, duration: 100) == 0)
        #expect(PlayerInteractionHelpers.progressFraction(currentTime: 50, duration: 100) == 0.5)
        #expect(PlayerInteractionHelpers.progressFraction(currentTime: 150, duration: 100) == 1.0)
        #expect(PlayerInteractionHelpers.progressFraction(currentTime: 10, duration: 0) == 0)
        #expect(PlayerInteractionHelpers.formattedTimestamp(125) == "02:05")
    }

    @Test func accumulatesClampedDragOffsetAndResolvesWallpaperSlot() {
        let base = ElementTransform(offsetX: 40, offsetY: -30, scale: 1.0)
        let accumulated = PlayerInteractionHelpers.accumulatedOffset(from: base, translation: CGSize(width: 150, height: -200))
        #expect(accumulated.offsetX == 160)
        #expect(accumulated.offsetY == -160)

        let lightURL = URL(fileURLWithPath: "/tmp/light.jpg")
        let darkURL = URL(fileURLWithPath: "/tmp/dark.jpg")
        let bothURL = URL(fileURLWithPath: "/tmp/both.jpg")
        let wallpapers = [
            WallpaperSnapshot(id: UUID(), fileName: "light.jpg", fileURL: lightURL, appearanceSlot: .light, isActive: true, createdAt: .now),
            WallpaperSnapshot(id: UUID(), fileName: "dark.jpg", fileURL: darkURL, appearanceSlot: .dark, isActive: true, createdAt: .now),
            WallpaperSnapshot(id: UUID(), fileName: "both.jpg", fileURL: bothURL, appearanceSlot: .both, isActive: false, createdAt: .now)
        ]
        #expect(WallpaperStorageService.resolveActiveURL(from: wallpapers, isDarkMode: false) == lightURL)
        #expect(WallpaperStorageService.resolveActiveURL(from: wallpapers, isDarkMode: true) == darkURL)
    }
}
