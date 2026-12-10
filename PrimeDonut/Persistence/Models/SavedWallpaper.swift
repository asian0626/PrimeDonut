import Foundation
import SwiftData

public enum WallpaperAppearanceSlot: String, Codable, CaseIterable, Sendable {
    case light
    case dark
    case both
}

@Model
public final class SavedWallpaper {
    @Attribute(.unique) public var id: UUID
    public var fileName: String
    public var appearanceSlotRaw: String
    public var isActive: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        fileName: String,
        appearanceSlot: WallpaperAppearanceSlot = .both,
        isActive: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.fileName = fileName
        self.appearanceSlotRaw = appearanceSlot.rawValue
        self.isActive = isActive
        self.createdAt = createdAt
    }

    public var appearanceSlot: WallpaperAppearanceSlot {
        get { WallpaperAppearanceSlot(rawValue: appearanceSlotRaw) ?? .both }
        set { appearanceSlotRaw = newValue.rawValue }
    }
}
