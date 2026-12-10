import Foundation
import CryptoKit
import os

/// Temporary playback diagnostics — mirrored to Documents/ytdiag.log inside
/// the app sandbox so a failing session can be shared from the Files app
/// (On My iPhone → PrimeDonut → ytdiag.log) without a debugger attached.
internal let ytDiagLog = Logger(subsystem: "com.personal.primedonut", category: "YTDiag")

private let ytDiagFileQueue = DispatchQueue(label: "com.personal.primedonut.ytdiag")

internal func ytDiag(_ message: String) {
    ytDiagLog.info("\(message)")
    ytDiagFileQueue.async {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let fileURL = documents.appendingPathComponent("ytdiag.log")
        let line = "[\(Date())] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL, options: .atomic)
        }
        // Keep the log bounded (~200 KB, newest content wins on next launch).
        if let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? NSNumber,
           size.intValue > 200_000 {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}

public actor YouTubeMusicProvider: MusicPlatformProvider {
    public nonisolated let platform: MusicPlatform = .youtubeMusic

    private static let innerTubeOrigin = "https://music.youtube.com"
    private static let webUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private let keychain: KeychainStoring
    private let session: URLSession

    public init(keychain: KeychainStoring, session: URLSession = .shared) {
        self.keychain = keychain
        self.session = session
    }

    public var isAuthenticated: Bool {
        keychain.hasValue(.youtubeCookie) || keychain.hasValue(.youtubeAccessToken)
    }

    public func signOut() {
        try? keychain.delete(.youtubeCookie)
        try? keychain.delete(.youtubeAccessToken)
    }

    public func fetchAccountProfile() async throws -> PlatformAccountProfile? {
        guard isAuthenticated else { return nil }
        guard let cookie = try? keychain.get(.youtubeCookie), !cookie.isEmpty else {
            return PlatformAccountProfile(platform: .youtubeMusic, userID: "yt-oauth", nickname: "YouTube Music")
        }

        if let data = try? await postInnerTube(path: "/youtubei/v1/account/account_menu", body: ["context": Self.webContext()]),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let header = Self.findDictionary(named: "activeAccountHeaderRenderer", in: json) {
            let name = Self.extractRunsText(header["accountName"]) ?? "YouTube Music"
            let thumb = ((header["accountPhoto"] as? [String: Any])?["thumbnails"] as? [[String: Any]])?.last?["url"] as? String
            return PlatformAccountProfile(platform: .youtubeMusic, userID: name, nickname: name, avatarURLString: thumb)
        }
        return PlatformAccountProfile(platform: .youtubeMusic, userID: "yt-cookie", nickname: "YouTube Music")
    }

    public func fetchPlaylists() async throws -> [RemotePlaylistDTO] {
        if let cookie = try? keychain.get(.youtubeCookie), !cookie.isEmpty,
           let data = try? await postInnerTube(
                path: "/youtubei/v1/browse",
                body: ["context": Self.webContext(), "browseId": "FEmusic_liked_playlists"]
           ),
           let parsed = Self.parseInnerTubePlaylists(from: data), !parsed.isEmpty {
            return parsed
        }
        return try await fetchRecommendedPlaylists(limit: 15)
    }

    public func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] {
        let playlistID = externalPlaylistID.hasPrefix("VL") ? String(externalPlaylistID.dropFirst(2)) : externalPlaylistID
        guard let apiKey = try? keychain.get(.youtubeAPIKey), !apiKey.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.youtubeMusic)
        }
        let itemsData = try await getDataAPI(
            path: "/youtube/v3/playlistItems",
            query: ["part": "snippet", "playlistId": playlistID, "maxResults": "25", "key": apiKey]
        )
        let decoded = try JSONDecoder().decode(PlaylistItemsResponse.self, from: itemsData)
        let videoIDs = decoded.items.compactMap { $0.snippet?.resourceId?.videoId }
        guard !videoIDs.isEmpty else { return [] }
        let metadata = (try? await fetchVideoMetadata(videoIDs: videoIDs, apiKey: apiKey)) ?? [:]

        return decoded.items.compactMap { item in
            guard let snippet = item.snippet,
                  let videoID = snippet.resourceId?.videoId else {
                return nil
            }
            return RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: videoID,
                title: snippet.title,
                artist: snippet.videoOwnerChannelTitle ?? snippet.channelTitle ?? "YouTube Music",
                album: "",
                durationSeconds: metadata[videoID]?.duration ?? 0,
                artworkURLString: snippet.bestThumbnailURL
            )
        }
    }

    public func fetchTrendingTracks(limit: Int = 20) async throws -> [RemoteTrackDTO] {
        guard let apiKey = try? keychain.get(.youtubeAPIKey), !apiKey.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.youtubeMusic)
        }
        let data = try await getDataAPI(
            path: "/youtube/v3/videos",
            query: [
                "part": "snippet,contentDetails",
                "chart": "mostPopular",
                "videoCategoryId": "10",
                "maxResults": String(min(max(limit, 1), 30)),
                "key": apiKey
            ]
        )
        let decoded = try JSONDecoder().decode(VideosListResponse.self, from: data)
        return decoded.items.map {
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: $0.id,
                title: $0.snippet.title,
                artist: $0.snippet.channelTitle ?? "YouTube Music",
                album: "",
                durationSeconds: Self.parseISO8601Duration($0.contentDetails?.duration ?? ""),
                artworkURLString: $0.snippet.bestThumbnailURL
            )
        }
    }

    public func fetchRecommendedPlaylists(limit: Int = 12) async throws -> [RemotePlaylistDTO] {
        guard let apiKey = try? keychain.get(.youtubeAPIKey), !apiKey.isEmpty else {
            return []
        }
        let data = try await getDataAPI(
            path: "/youtube/v3/search",
            query: [
                "part": "snippet",
                "type": "playlist",
                "q": "YouTube Music Mix Hits",
                "maxResults": String(min(max(limit, 1), 25)),
                "key": apiKey
            ]
        )
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.items.compactMap { item in
            guard let id = item.id.playlistId else { return nil }
            return RemotePlaylistDTO(
                platform: .youtubeMusic,
                externalPlaylistID: id,
                name: item.snippet.title,
                summary: item.snippet.channelTitle,
                coverURLString: item.snippet.bestThumbnailURL
            )
        }
    }

    public func fetchHotSearchKeywords() async throws -> [String] {
        let tracks = try await fetchTrendingTracks(limit: 10)
        return tracks.prefix(10).map { track in
            let firstPart = track.title.split(separator: "-").first.map(String.init) ?? track.title
            return String(firstPart.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        }
    }

    public func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let clampedLimit = min(max(limit, 1), 25)

        let innerTubeSongs = (try? await searchTracksViaInnerTube(query: trimmed, limit: clampedLimit)) ?? []
        if innerTubeSongs.count >= min(clampedLimit, 3) {
            return Array(innerTubeSongs.prefix(clampedLimit))
        }

        if let apiKey = try? keychain.get(.youtubeAPIKey), !apiKey.isEmpty {
            do {
                let dataAPITracks = try await searchTracksViaDataAPI(
                    query: trimmed,
                    limit: clampedLimit,
                    apiKey: apiKey
                )
                if innerTubeSongs.isEmpty {
                    return dataAPITracks
                }
                var merged = innerTubeSongs
                var seenIDs = Set(innerTubeSongs.map(\.externalTrackID))
                for track in dataAPITracks where seenIDs.insert(track.externalTrackID).inserted {
                    merged.append(track)
                    if merged.count >= clampedLimit { break }
                }
                return merged
            } catch PlatformProviderError.httpError(403) {
                return innerTubeSongs
            } catch {
                if !innerTubeSongs.isEmpty {
                    return innerTubeSongs
                }
                throw error
            }
        }

        return innerTubeSongs
    }

    private func searchTracksViaDataAPI(
        query: String,
        limit: Int,
        apiKey: String
    ) async throws -> [RemoteTrackDTO] {
        let data = try await getDataAPI(
            path: "/youtube/v3/search",
            query: [
                "part": "snippet",
                "type": "video",
                "videoCategoryId": "10",
                "q": query,
                "maxResults": String(min(max(limit, 1), 25)),
                "key": apiKey
            ]
        )
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        let videoIDs = decoded.items.compactMap(\.id.videoId)
        let metadata = (try? await fetchVideoMetadata(videoIDs: videoIDs, apiKey: apiKey)) ?? [:]

        return decoded.items.compactMap { item in
            guard let videoID = item.id.videoId else { return nil }
            if metadata[videoID]?.embeddable == false {
                return nil
            }
            return RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: videoID,
                title: item.snippet.title,
                artist: item.snippet.channelTitle ?? "YouTube Music",
                album: "",
                durationSeconds: metadata[videoID]?.duration ?? 0,
                artworkURLString: item.snippet.bestThumbnailURL
            )
        }
    }

    public func searchTracksViaInnerTube(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        let data = try await postInnerTube(
            path: "/youtubei/v1/search?prettyPrint=false",
            body: [
                "context": Self.webContext(),
                "query": query,
                "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
            ]
        )
        return Self.parseInnerTubeSearchTracks(from: data, limit: limit)
    }

    public func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
        let data: Data
        do {
            data = try await postIOSPlayer(videoID: externalTrackID)
        } catch {
            ytDiag("YTDiag resolve: player request failed for \(externalTrackID): \(error.localizedDescription)")
            return nil
        }
        guard let playerResp = try? JSONDecoder().decode(InnerTubePlayerResponse.self, from: data) else {
            ytDiag("YTDiag resolve: player response undecodable for \(externalTrackID) (\(data.count) bytes)")
            return nil
        }
        ytDiag("YTDiag resolve: playability=\(playerResp.playabilityStatus?.status ?? "?") reason=\(playerResp.playabilityStatus?.reason ?? "-") formats=\(playerResp.streamingData?.adaptiveFormats?.count ?? -1)")
        guard let formats = playerResp.streamingData?.adaptiveFormats else {
            ytDiag("YTDiag resolve: no streamingData for \(externalTrackID)")
            return nil
        }
        for format in formats where (format.mimeType ?? "").lowercased().contains("audio/") {
            ytDiag("YTDiag resolve: audio format itag=\(format.itag ?? -1) mime=\(format.mimeType ?? "?") hasURL=\(format.url != nil)")
        }

        // Only formats AVPlayer can actually decode: AAC in an MP4 container
        // (itag 140 family). Opus/WebM or Vorbis audio URLs load as items that
        // fail with an opaque "unknown error", so they must never be picked —
        // returning nil lets the caller fall back to the web embed instead.
        let audioFormats = formats.filter {
            ($0.mimeType ?? "").lowercased().contains("audio/mp4")
        }
        let preferred = audioFormats.first(where: { $0.itag == 140 && $0.url != nil })
            ?? audioFormats.first(where: { $0.url != nil })
        ytDiag("YTDiag resolve: mp4AudioCandidates=\(audioFormats.count) chosenItag=\(preferred?.itag ?? -1)")
        guard let urlString = preferred?.url else { return nil }
        return URL(string: urlString)
    }

    /// User-Agent of the InnerTube iOS client used for player requests.
    /// Stream URLs returned for this client must be fetched with the same
    /// User-Agent — googlevideo rejects/resets range requests made with a
    /// different one, which shows up as burst-and-stall playback in AVPlayer.
    internal static let iosPlayerUserAgent = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    private func postIOSPlayer(videoID: String) async throws -> Data {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw PlatformProviderError.invalidGatewayURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            Self.iosPlayerUserAgent,
            forHTTPHeaderField: "User-Agent"
        )
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iOS",
                    "osVersion": "18.3.2.22D82",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlatformProviderError.decodingFailed
        }
        return data
    }

    public func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? {
        nil
    }

    // MARK: - Helpers

    internal static func makeSAPISIDHashHeader(
        cookieHeader: String,
        origin: String = innerTubeOrigin,
        timestamp: Int = Int(Date().timeIntervalSince1970)
    ) -> String? {
        guard let sapisid = extractCookieValue(named: "SAPISID", from: cookieHeader)
                ?? extractCookieValue(named: "__Secure-3PAPISID", from: cookieHeader) else {
            return nil
        }
        let raw = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(raw.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    internal static func parseISO8601Duration(_ iso: String) -> TimeInterval {
        guard iso.hasPrefix("PT") else { return 0 }
        var total: Double = 0
        var numberBuffer = ""
        for ch in iso.dropFirst(2) {
            if ch.isNumber {
                numberBuffer.append(ch)
            } else {
                let value = Double(numberBuffer) ?? 0
                numberBuffer = ""
                switch ch {
                case "H": total += value * 3600
                case "M": total += value * 60
                case "S": total += value
                default: break
                }
            }
        }
        return total
    }

    private static func extractCookieValue(named name: String, from cookieHeader: String) -> String? {
        for pair in cookieHeader.split(separator: ";") {
            let trimmed = pair.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("\(name)=") {
                return String(trimmed.dropFirst(name.count + 1))
            }
        }
        return nil
    }

    private func fetchVideoMetadata(
        videoIDs: [String],
        apiKey: String
    ) async throws -> [String: (duration: TimeInterval, embeddable: Bool?)] {
        guard !videoIDs.isEmpty else { return [:] }
        let data = try await getDataAPI(
            path: "/youtube/v3/videos",
            query: ["part": "contentDetails,status", "id": videoIDs.joined(separator: ","), "key": apiKey]
        )
        let decoded = try JSONDecoder().decode(VideosListResponse.self, from: data)
        var map: [String: (duration: TimeInterval, embeddable: Bool?)] = [:]
        for item in decoded.items {
            map[item.id] = (
                duration: Self.parseISO8601Duration(item.contentDetails?.duration ?? ""),
                embeddable: item.status?.embeddable
            )
        }
        return map
    }

    private func getDataAPI(path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents(string: "https://www.googleapis.com\(path)")!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw PlatformProviderError.invalidGatewayURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PlatformProviderError.decodingFailed }
        guard (200...299).contains(http.statusCode) else {
            throw PlatformProviderError.httpError(http.statusCode)
        }
        return data
    }

    private func postInnerTube(path: String, body: [String: Any]) async throws -> Data {
        guard let url = URL(string: "\(Self.innerTubeOrigin)\(path)") else {
            throw PlatformProviderError.invalidGatewayURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.innerTubeOrigin, forHTTPHeaderField: "Origin")
        request.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        if let cookie = try? keychain.get(.youtubeCookie), !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
            if let auth = Self.makeSAPISIDHashHeader(cookieHeader: cookie) {
                request.setValue(auth, forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PlatformProviderError.decodingFailed }
        guard (200...299).contains(http.statusCode) else {
            throw PlatformProviderError.httpError(http.statusCode)
        }
        return data
    }

    private static func webContext() -> [String: Any] {
        [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20250101.01.00",
                "hl": "zh-TW",
                "gl": "TW"
            ]
        ]
    }

    private static func findDictionary(named key: String, in object: Any) -> [String: Any]? {
        if let dict = object as? [String: Any] {
            if let found = dict[key] as? [String: Any] { return found }
            for value in dict.values {
                if let match = findDictionary(named: key, in: value) { return match }
            }
        } else if let array = object as? [Any] {
            for item in array {
                if let match = findDictionary(named: key, in: item) { return match }
            }
        }
        return nil
    }

    private static func extractRunsText(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String { return simple }
        if let runs = dict["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        return nil
    }

    private static func parseInnerTubeSearchTracks(from data: Data, limit: Int) -> [RemoteTrackDTO] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var renderers: [[String: Any]] = []
        collectResponsiveListItems(in: json, into: &renderers)

        var tracks: [RemoteTrackDTO] = []
        var seenIDs: Set<String> = []
        for item in renderers {
            guard let playlistData = item["playlistItemData"] as? [String: Any],
                  let videoID = playlistData["videoId"] as? String,
                  !videoID.isEmpty,
                  seenIDs.insert(videoID).inserted,
                  let columns = item["flexColumns"] as? [[String: Any]],
                  !columns.isEmpty else {
                continue
            }

            let title = extractRunsText((columns[0]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) ?? ""
            guard !title.isEmpty else { continue }

            var artist = "YouTube Music"
            var album = ""
            var duration: TimeInterval = 0
            if columns.count > 1,
               let subtitle = extractRunsText((columns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) {
                var parts = subtitle
                    .components(separatedBy: "•")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if let last = parts.last, let parsedDuration = parseClockDuration(last) {
                    duration = parsedDuration
                    parts.removeLast()
                }
                let ignoredTags: Set<String> = ["song", "video", "single", "ep", "歌曲", "影片", "视频"]
                parts.removeAll { ignoredTags.contains($0.lowercased()) }
                if let firstArtist = parts.first {
                    artist = firstArtist
                }
                if parts.count >= 2 {
                    album = parts[1]
                }
            }

            let thumbs = (((item["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
            let artwork = thumbs?.last?["url"] as? String

            tracks.append(RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: videoID,
                title: title,
                artist: artist,
                album: album,
                durationSeconds: duration,
                artworkURLString: artwork
            ))
            if tracks.count >= max(limit, 1) {
                break
            }
        }
        return tracks
    }

    private static func collectResponsiveListItems(in object: Any, into results: inout [[String: Any]]) {
        if let dict = object as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                results.append(renderer)
            }
            for value in dict.values {
                collectResponsiveListItems(in: value, into: &results)
            }
        } else if let array = object as? [Any] {
            for item in array {
                collectResponsiveListItems(in: item, into: &results)
            }
        }
    }

    internal static func parseClockDuration(_ raw: String) -> TimeInterval? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        if numbers.count == 2 {
            return TimeInterval(numbers[0] * 60 + numbers[1])
        }
        return TimeInterval(numbers[0] * 3600 + numbers[1] * 60 + numbers[2])
    }

    private static func parseInnerTubePlaylists(from data: Data) -> [RemotePlaylistDTO]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var results: [RemotePlaylistDTO] = []
        collectTwoRowRenderers(in: json, into: &results)
        return results
    }

    private static func collectTwoRowRenderers(in object: Any, into results: inout [RemotePlaylistDTO]) {
        if let dict = object as? [String: Any] {
            if let renderer = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let title = extractRunsText(renderer["title"]),
               let nav = renderer["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseID = browse["browseId"] as? String {
                let thumb = (((renderer["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
                results.append(RemotePlaylistDTO(
                    platform: .youtubeMusic,
                    externalPlaylistID: browseID,
                    name: title,
                    summary: extractRunsText(renderer["subtitle"]),
                    coverURLString: thumb?.last?["url"] as? String
                ))
            }
            for value in dict.values {
                collectTwoRowRenderers(in: value, into: &results)
            }
        } else if let array = object as? [Any] {
            for item in array {
                collectTwoRowRenderers(in: item, into: &results)
            }
        }
    }

    // MARK: - DTOs

    private struct Thumbnail: Decodable { let url: String? }
    private struct Thumbnails: Decodable {
        let medium: Thumbnail?
        let high: Thumbnail?
    }
    private struct Snippet: Decodable {
        struct ResourceID: Decodable { let videoId: String? }
        let title: String
        let channelTitle: String?
        let videoOwnerChannelTitle: String?
        let thumbnails: Thumbnails?
        let resourceId: ResourceID?

        var bestThumbnailURL: String? {
            thumbnails?.high?.url ?? thumbnails?.medium?.url
        }
    }

    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            struct ID: Decodable {
                let videoId: String?
                let playlistId: String?
            }
            let id: ID
            let snippet: Snippet
        }
        let items: [Item]
    }

    private struct PlaylistItemsResponse: Decodable {
        struct Item: Decodable { let snippet: Snippet? }
        let items: [Item]
    }

    private struct VideosListResponse: Decodable {
        struct ContentDetails: Decodable { let duration: String? }
        struct VideoStatus: Decodable { let embeddable: Bool? }
        struct Item: Decodable {
            let id: String
            let snippet: Snippet
            let contentDetails: ContentDetails?
            let status: VideoStatus?
        }
        let items: [Item]
    }

    private struct InnerTubePlayerResponse: Decodable {
        struct PlayabilityStatus: Decodable {
            let status: String?
            let reason: String?
        }
        struct StreamingData: Decodable {
            struct Format: Decodable {
                let itag: Int?
                let url: String?
                let mimeType: String?
            }
            let adaptiveFormats: [Format]?
        }
        let streamingData: StreamingData?
        let playabilityStatus: PlayabilityStatus?
    }
}
