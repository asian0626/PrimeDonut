import Foundation
import AVFoundation

public actor LocalAudioProvider {
    private struct DemoTrackManifestItem: Decodable {
        let externalTrackID: String
        let title: String
        let artist: String
        let album: String
        let durationSeconds: Double
        let lrcFile: String
        let wavFile: String
    }

    private let bundle: Bundle
    private let importedDirectory: URL

    public init(bundle: Bundle = AppBundle.resources, importedDirectory: URL? = nil) {
        self.bundle = bundle
        if let importedDirectory {
            self.importedDirectory = importedDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.importedDirectory = appSupport.appendingPathComponent("PrimeDonut/LocalAudio", isDirectory: true)
        }
    }

    public func loadDemoTracks() -> [RemoteTrackDTO] {
        guard let manifestURL = bundle.url(forResource: "demo_tracks", withExtension: "json", subdirectory: "DemoAudio")
                ?? bundle.url(forResource: "demo_tracks", withExtension: "json"),
              let data = try? Data(contentsOf: manifestURL),
              let items = try? JSONDecoder().decode([DemoTrackManifestItem].self, from: data)
        else {
            return []
        }

        return items.compactMap { item in
            let wavURL = bundle.url(forResource: item.wavFile, withExtension: "wav", subdirectory: "DemoAudio")
                ?? bundle.url(forResource: item.wavFile, withExtension: "wav")
            return RemoteTrackDTO(
                platform: .local,
                externalTrackID: item.externalTrackID,
                title: item.title,
                artist: item.artist,
                album: item.album,
                durationSeconds: item.durationSeconds,
                artworkURLString: nil,
                streamURLString: wavURL?.absoluteString
            )
        }
    }

    public func loadDemoPlaylistDTO() -> RemotePlaylistDTO {
        RemotePlaylistDTO(
            platform: .local,
            externalPlaylistID: "demo-playlist-starter",
            name: "PrimeDonut Starter Mix",
            summary: "Built-in multilingual demo audio & synced bilingual lyrics"
        )
    }

    public func loadLyrics(forExternalTrackID externalTrackID: String) -> LyricsDocument? {
        if let manifestURL = bundle.url(forResource: "demo_tracks", withExtension: "json", subdirectory: "DemoAudio")
            ?? bundle.url(forResource: "demo_tracks", withExtension: "json"),
           let data = try? Data(contentsOf: manifestURL),
           let items = try? JSONDecoder().decode([DemoTrackManifestItem].self, from: data),
           let matched = items.first(where: { $0.externalTrackID == externalTrackID }) {
            let lrcURL = bundle.url(forResource: matched.lrcFile, withExtension: "lrc", subdirectory: "DemoAudio")
                ?? bundle.url(forResource: matched.lrcFile, withExtension: "lrc")
            if let lrcURL, let lrcText = try? String(contentsOf: lrcURL, encoding: .utf8) {
                let transURL = bundle.url(forResource: "\(matched.lrcFile).trans", withExtension: "lrc", subdirectory: "DemoAudio")
                    ?? bundle.url(forResource: "\(matched.lrcFile).trans", withExtension: "lrc")
                let transText = transURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                return LRCParser.parse(lrc: lrcText, translationLRC: transText, sourceLabel: "Local Demo")
            }
        }

        let sidecarLRC = importedDirectory.appendingPathComponent("\(externalTrackID).lrc")
        if let lrcText = try? String(contentsOf: sidecarLRC, encoding: .utf8) {
            return LRCParser.parse(lrc: lrcText, sourceLabel: "Local File")
        }
        return nil
    }

    public func importAudioFile(from sourceURL: URL) async throws -> RemoteTrackDTO {
        try FileManager.default.createDirectory(at: importedDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let sanitizedID = "local-\(UUID().uuidString)"
        let destination = importedDirectory.appendingPathComponent("\(sanitizedID).\(ext)")

        let startedAccessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if startedAccessing {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)

        let sidecarSource = sourceURL.deletingPathExtension().appendingPathExtension("lrc")
        if FileManager.default.fileExists(atPath: sidecarSource.path) {
            let sidecarDest = importedDirectory.appendingPathComponent("\(sanitizedID).lrc")
            try? FileManager.default.copyItem(at: sidecarSource, to: sidecarDest)
        }

        let asset = AVURLAsset(url: destination)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let dto = RemoteTrackDTO(
            platform: .local,
            externalTrackID: sanitizedID,
            title: baseName,
            artist: "Local Audio",
            album: "",
            durationSeconds: duration.isFinite ? duration : 0,
            streamURLString: destination.absoluteString
        )
        var imported = loadImportedManifest()
        imported.removeAll(where: { $0.externalTrackID == sanitizedID })
        imported.append(ImportedTrackMetadata(
            externalTrackID: sanitizedID,
            title: dto.title,
            artist: dto.artist,
            durationSeconds: dto.durationSeconds,
            fileName: "\(sanitizedID).\(ext)"
        ))
        saveImportedManifest(imported)
        return dto
    }

    public func loadImportedTracks() -> [RemoteTrackDTO] {
        loadImportedManifest().compactMap { entry in
            let url = importedDirectory.appendingPathComponent(entry.fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return RemoteTrackDTO(
                platform: .local,
                externalTrackID: entry.externalTrackID,
                title: entry.title,
                artist: entry.artist,
                album: "",
                durationSeconds: entry.durationSeconds,
                streamURLString: url.absoluteString
            )
        }
    }

    private struct ImportedTrackMetadata: Codable {
        let externalTrackID: String
        let title: String
        let artist: String
        let durationSeconds: Double
        let fileName: String
    }

    private var importedManifestURL: URL {
        importedDirectory.appendingPathComponent("imported_tracks.json")
    }

    private func loadImportedManifest() -> [ImportedTrackMetadata] {
        guard let data = try? Data(contentsOf: importedManifestURL),
              let items = try? JSONDecoder().decode([ImportedTrackMetadata].self, from: data) else {
            return []
        }
        return items
    }

    private func saveImportedManifest(_ items: [ImportedTrackMetadata]) {
        try? FileManager.default.createDirectory(at: importedDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: importedManifestURL, options: .atomic)
        }
    }
}

extension LocalAudioProvider: MusicPlatformProvider {
    public nonisolated var platform: MusicPlatform { .local }

    public var isAuthenticated: Bool { true }

    public func fetchPlaylists() async throws -> [RemotePlaylistDTO] {
        [loadDemoPlaylistDTO()]
    }

    public func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] {
        loadDemoTracks()
    }

    public func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let combined = loadDemoTracks() + loadImportedTracks()
        guard !trimmed.isEmpty else { return Array(combined.prefix(limit)) }
        return Array(combined.filter {
            $0.title.lowercased().contains(trimmed)
                || $0.artist.lowercased().contains(trimmed)
                || $0.album.lowercased().contains(trimmed)
        }.prefix(limit))
    }

    public func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
        if let demo = loadDemoTracks().first(where: { $0.externalTrackID == externalTrackID }),
           let urlStr = demo.streamURLString {
            return URL(string: urlStr)
        }
        let exts = ["m4a", "mp3", "wav", "flac"]
        for ext in exts {
            let candidate = importedDirectory.appendingPathComponent("\(externalTrackID).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? {
        loadLyrics(forExternalTrackID: externalTrackID)
    }
}
