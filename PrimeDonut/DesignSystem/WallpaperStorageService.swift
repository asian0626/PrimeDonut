import Foundation
import SwiftData

public struct WallpaperSnapshot: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var fileName: String
    public var fileURL: URL
    public var appearanceSlot: WallpaperAppearanceSlot
    public var isActive: Bool
    public var createdAt: Date
}

@ModelActor
public actor WallpaperStorageService {
    private var wallpapersDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("PrimeDonut/Wallpapers", isDirectory: true)
    }

    public func saveWallpaper(imageData: Data, slot: WallpaperAppearanceSlot, activate: Bool = true) throws -> WallpaperSnapshot {
        try FileManager.default.createDirectory(at: wallpapersDirectory, withIntermediateDirectories: true)
        let id = UUID()
        let fileName = "wallpaper-\(id.uuidString).jpg"
        let destination = wallpapersDirectory.appendingPathComponent(fileName)
        try imageData.write(to: destination, options: .atomic)

        if activate {
            try deactivateSlot(slot)
        }

        let record = SavedWallpaper(id: id, fileName: fileName, appearanceSlot: slot, isActive: activate)
        modelContext.insert(record)
        try modelContext.save()

        return WallpaperSnapshot(
            id: record.id,
            fileName: record.fileName,
            fileURL: destination,
            appearanceSlot: slot,
            isActive: record.isActive,
            createdAt: record.createdAt
        )
    }

    public func fetchAllWallpapers() throws -> [WallpaperSnapshot] {
        let descriptor = FetchDescriptor<SavedWallpaper>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let records = try modelContext.fetch(descriptor)
        return records.map { record in
            WallpaperSnapshot(
                id: record.id,
                fileName: record.fileName,
                fileURL: wallpapersDirectory.appendingPathComponent(record.fileName),
                appearanceSlot: record.appearanceSlot,
                isActive: record.isActive,
                createdAt: record.createdAt
            )
        }
    }

    public func activateWallpaper(id: UUID) throws {
        let descriptor = FetchDescriptor<SavedWallpaper>(predicate: #Predicate { $0.id == id })
        guard let target = try modelContext.fetch(descriptor).first else { return }
        try deactivateSlot(target.appearanceSlot)
        target.isActive = true
        try modelContext.save()
    }

    public func deleteWallpaper(id: UUID) throws {
        let descriptor = FetchDescriptor<SavedWallpaper>(predicate: #Predicate { $0.id == id })
        guard let target = try modelContext.fetch(descriptor).first else { return }
        let fileURL = wallpapersDirectory.appendingPathComponent(target.fileName)
        try? FileManager.default.removeItem(at: fileURL)
        modelContext.delete(target)
        try modelContext.save()
    }

    private func deactivateSlot(_ slot: WallpaperAppearanceSlot) throws {
        let all = try modelContext.fetch(FetchDescriptor<SavedWallpaper>())
        for item in all where item.appearanceSlot == slot || slot == .both || item.appearanceSlot == .both {
            item.isActive = false
        }
    }

    public nonisolated static func resolveActiveURL(
        from wallpapers: [WallpaperSnapshot],
        isDarkMode: Bool
    ) -> URL? {
        let active = wallpapers.filter { $0.isActive }
        let preferredSlot: WallpaperAppearanceSlot = isDarkMode ? .dark : .light
        if let exact = active.first(where: { $0.appearanceSlot == preferredSlot }) {
            return exact.fileURL
        }
        return active.first(where: { $0.appearanceSlot == .both })?.fileURL
            ?? active.first?.fileURL
    }
}
