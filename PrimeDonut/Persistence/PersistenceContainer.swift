import Foundation
import SwiftData

public enum PersistenceContainer {
    public static let schema = Schema([
        UnifiedTrack.self,
        UnifiedPlaylist.self,
        PlaylistEntry.self,
        PlaybackHistoryItem.self,
        SavedWallpaper.self
    ])

    public static func makeContainer(inMemoryOnly: Bool = false) throws -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemoryOnly)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
