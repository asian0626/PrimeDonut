import Foundation

public struct NetEaseQRSession: Sendable, Equatable {
    public var unikey: String
    public var qrURLString: String
}

public enum NetEaseQRCheckStatus: Sendable, Equatable {
    case expired
    case waitingScan
    case waitingConfirm(nickname: String?)
    case authorized(cookie: String)
}

public actor NetEaseProvider: MusicPlatformProvider {
    public nonisolated let platform: MusicPlatform = .netease

    private enum TransportMode {
        case gateway(baseURL: String)
        case directWeb

        var isDirect: Bool {
            if case .directWeb = self { return true }
            return false
        }
    }

    private static let directBaseURL = "https://music.163.com"
    private static let desktopSafariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private let keychain: KeychainStoring
    private let session: URLSession
    private let allowDirectWebFallback: Bool

    public init(
        keychain: KeychainStoring,
        session: URLSession = .shared,
        allowDirectWebFallback: Bool = false
    ) {
        self.keychain = keychain
        self.session = session
        self.allowDirectWebFallback = allowDirectWebFallback
    }

    public var isAuthenticated: Bool {
        keychain.hasValue(.neteaseCookie) && (allowDirectWebFallback || keychain.hasValue(.neteaseGatewayBaseURL))
    }

    public func signOut() {
        try? keychain.delete(.neteaseCookie)
    }

    public func fetchAccountProfile() async throws -> PlatformAccountProfile? {
        let mode = try resolveTransportMode()
        let path: String
        switch mode {
        case .gateway: path = "/user/account"
        case .directWeb: path = "/api/nuser/account/get"
        }
        let (data, _) = try await requestData(method: "GET", path: path)
        let decoded = try JSONDecoder().decode(AccountResponse.self, from: data)
        guard let profile = decoded.profile else { return nil }
        return PlatformAccountProfile(
            platform: .netease,
            userID: String(profile.userId),
            nickname: profile.nickname ?? "NetEase User",
            avatarURLString: Self.normalizeImageURL(profile.avatarUrl)
        )
    }

    public func fetchAccountNickname() async throws -> String? {
        try await fetchAccountProfile()?.nickname
    }

    public func createQRSession() async throws -> NetEaseQRSession {
        let mode = try resolveTransportMode()
        switch mode {
        case .gateway:
            let (keyData, _) = try await requestData(method: "GET", path: "/login/qr/key", query: ["timestamp": timestampString()])
            let keyResp = try JSONDecoder().decode(QRKeyResponse.self, from: keyData)
            guard let unikey = keyResp.resolvedUnikey else { throw PlatformProviderError.decodingFailed }

            let (createData, _) = try await requestData(
                method: "GET",
                path: "/login/qr/create",
                query: ["key": unikey, "qrimg": "false", "timestamp": timestampString()]
            )
            let createResp = try JSONDecoder().decode(QRCreateResponse.self, from: createData)
            guard let qrurl = createResp.data?.qrurl else { throw PlatformProviderError.decodingFailed }
            return NetEaseQRSession(unikey: unikey, qrURLString: qrurl)

        case .directWeb:
            let (keyData, _) = try await requestData(
                method: "GET",
                path: "/api/login/qrcode/unikey",
                query: ["type": "1", "timestamp": timestampString()]
            )
            let keyResp = try JSONDecoder().decode(QRKeyResponse.self, from: keyData)
            guard let unikey = keyResp.resolvedUnikey else { throw PlatformProviderError.decodingFailed }
            return NetEaseQRSession(unikey: unikey, qrURLString: "https://music.163.com/login?codekey=\(unikey)")
        }
    }

    public func checkQRSession(unikey: String) async throws -> NetEaseQRCheckStatus {
        let mode = try resolveTransportMode()
        let data: Data
        let response: HTTPURLResponse
        switch mode {
        case .gateway:
            (data, response) = try await requestData(
                method: "GET",
                path: "/login/qr/check",
                query: ["key": unikey, "timestamp": timestampString()]
            )
        case .directWeb:
            (data, response) = try await requestData(
                method: "POST",
                path: "/api/login/qrcode/client/login",
                query: ["type": "1", "key": unikey, "timestamp": timestampString()]
            )
        }
        let resp = try JSONDecoder().decode(QRCheckResponse.self, from: data)
        switch resp.code {
        case 800:
            return .expired
        case 801:
            return .waitingScan
        case 802:
            return .waitingConfirm(nickname: resp.nickname)
        case 803:
            let headerCookie = Self.extractCookieHeader(from: response)
            let cookie = (resp.cookie?.isEmpty == false ? resp.cookie : headerCookie) ?? ""
            if !cookie.isEmpty {
                try? keychain.set(cookie, for: .neteaseCookie)
            }
            return .authorized(cookie: cookie)
        default:
            return .waitingScan
        }
    }

    public func fetchPlaylists() async throws -> [RemotePlaylistDTO] {
        guard let profile = try await fetchAccountProfile() else {
            throw PlatformProviderError.notAuthenticated(.netease)
        }
        let mode = try resolveTransportMode()
        let path: String
        var query = ["uid": profile.userID, "limit": "100"]
        switch mode {
        case .gateway:
            path = "/user/playlist"
        case .directWeb:
            path = "/api/user/playlist"
            query["offset"] = "0"
        }
        let (data, _) = try await requestData(method: "GET", path: path, query: query)
        let resp = try JSONDecoder().decode(UserPlaylistsResponse.self, from: data)
        return resp.playlist.map {
            RemotePlaylistDTO(
                platform: .netease,
                externalPlaylistID: String($0.id),
                name: $0.name,
                summary: $0.description,
                coverURLString: Self.normalizeImageURL($0.coverImgUrl)
            )
        }
    }

    public func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] {
        let mode = try resolveTransportMode()
        switch mode {
        case .gateway:
            let (data, _) = try await requestData(
                method: "GET",
                path: "/playlist/track/all",
                query: ["id": externalPlaylistID, "limit": "200"]
            )
            let resp = try JSONDecoder().decode(PlaylistTracksResponse.self, from: data)
            return resp.songs.map(Self.mapSong)
        case .directWeb:
            let (data, _) = try await requestData(
                method: "GET",
                path: "/api/v6/playlist/detail",
                query: ["id": externalPlaylistID, "n": "200"]
            )
            let resp = try JSONDecoder().decode(DirectPlaylistDetailResponse.self, from: data)
            return (resp.playlist?.tracks ?? []).map(Self.mapSong)
        }
    }

    public func fetchDailyRecommendations() async throws -> [RemoteTrackDTO] {
        let mode = try resolveTransportMode()
        if isAuthenticated {
            let path = (mode.isDirect) ? "/api/v3/discovery/recommend/songs" : "/recommend/songs"
            if let (data, _) = try? await requestData(method: "GET", path: path),
               let resp = try? JSONDecoder().decode(DailyRecommendResponse.self, from: data),
               let songs = resp.data?.dailySongs,
               !songs.isEmpty {
                return songs.map(Self.mapSong)
            }
        }
        // Public fallback for guest browsing ("免登錄")
        let fallbackPath = mode.isDirect ? "/api/personalized/newsong" : "/personalized/newsong"
        let (data, _) = try await requestData(method: "GET", path: fallbackPath, query: ["limit": "30"])
        let resp = try JSONDecoder().decode(PersonalizedNewSongResponse.self, from: data)
        return resp.result.compactMap { item in
            guard let song = item.song else { return nil }
            var mapped = Self.mapSong(song)
            if mapped.artworkURLString == nil {
                mapped.artworkURLString = Self.normalizeImageURL(item.picUrl)
            }
            return mapped
        }
    }

    public func fetchPersonalFM() async throws -> [RemoteTrackDTO] {
        let mode = try resolveTransportMode()
        if isAuthenticated {
            let path = mode.isDirect ? "/api/v1/radio/get" : "/personal_fm"
            if let (data, _) = try? await requestData(method: "GET", path: path),
               let resp = try? JSONDecoder().decode(PersonalFMResponse.self, from: data),
               !resp.data.isEmpty {
                return resp.data.map(Self.mapSong)
            }
        }
        return try await fetchDailyRecommendations().shuffled()
    }

    public func fetchRecommendedPlaylists(limit: Int = 12) async throws -> [RemotePlaylistDTO] {
        let mode = try resolveTransportMode()
        let path = mode.isDirect ? "/api/personalized/playlist" : "/personalized"
        let (data, _) = try await requestData(method: "GET", path: path, query: ["limit": String(limit)])
        let resp = try JSONDecoder().decode(PersonalizedPlaylistsResponse.self, from: data)
        return resp.result.map {
            RemotePlaylistDTO(
                platform: .netease,
                externalPlaylistID: String($0.id),
                name: $0.name,
                summary: $0.copywriter,
                coverURLString: Self.normalizeImageURL($0.picUrl)
            )
        }
    }

    public func searchPlaylists(query: String, limit: Int = 20) async throws -> [RemotePlaylistDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return try await fetchRecommendedPlaylists(limit: limit)
        }
        let mode = try resolveTransportMode()
        let (data, _) = try await searchRequest(query: trimmed, type: "1000", limit: limit, mode: mode)
        let resp = try JSONDecoder().decode(PlaylistSearchResponse.self, from: data)
        return (resp.result?.playlists ?? []).map {
            RemotePlaylistDTO(
                platform: .netease,
                externalPlaylistID: String($0.id),
                name: $0.name,
                summary: $0.description,
                coverURLString: Self.normalizeImageURL($0.coverImgUrl)
            )
        }
    }

    public func fetchHotSearchKeywords() async throws -> [String] {
        let mode = try resolveTransportMode()
        let detailPath = mode.isDirect ? "/api/search/hot/detail" : "/search/hot/detail"
        if let (data, _) = try? await requestData(method: "GET", path: detailPath),
           let detail = try? JSONDecoder().decode(HotSearchDetailResponse.self, from: data),
           !detail.data.isEmpty {
            return Array(detail.data.prefix(10).map(\.searchWord))
        }
        let simplePath = mode.isDirect ? "/api/search/hot" : "/search/hot"
        let (data, _) = try await requestData(method: "GET", path: simplePath)
        let simple = try JSONDecoder().decode(HotSearchSimpleResponse.self, from: data)
        return Array((simple.result?.hots ?? []).prefix(10).map(\.first))
    }

    public func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let mode = try resolveTransportMode()
        let (data, _) = try await searchRequest(query: trimmed, type: "1", limit: limit, mode: mode)
        let resp = try JSONDecoder().decode(CloudSearchResponse.self, from: data)
        return (resp.result?.songs ?? []).map(Self.mapSong)
    }

    public func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
        let mode = try resolveTransportMode()
        let (data, _) = try await {
            switch mode {
            case .gateway:
                return try await requestData(
                    method: "GET",
                    path: "/song/url/v1",
                    query: ["id": externalTrackID, "level": quality.neteaseLevel]
                )
            case .directWeb:
                return try await requestData(
                    method: "GET",
                    path: "/api/song/enhance/player/url/v1",
                    query: [
                        "ids": "[\(externalTrackID)]",
                        "level": quality.neteaseLevel,
                        "encodeType": "mp3"
                    ]
                )
            }
        }()

        let resp = try JSONDecoder().decode(SongURLResponse.self, from: data)
        if let urlStr = resp.data.first?.url, !urlStr.isEmpty {
            return Self.normalizeStreamURL(urlStr)
        }

        if mode.isDirect {
            return await resolveOuterFallbackURL(externalTrackID: externalTrackID)
        }
        return nil
    }

    public func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? {
        let mode = try resolveTransportMode()
        let (data, _) = try await {
            switch mode {
            case .gateway:
                return try await requestData(method: "GET", path: "/lyric/new", query: ["id": externalTrackID])
            case .directWeb:
                return try await requestData(
                    method: "GET",
                    path: "/api/song/lyric",
                    query: ["id": externalTrackID, "lv": "-1", "tv": "-1"]
                )
            }
        }()
        let resp = try JSONDecoder().decode(LyricResponse.self, from: data)
        guard let rawLRC = resp.lrc?.lyric, !rawLRC.isEmpty else {
            return nil
        }
        return LRCParser.parse(
            lrc: rawLRC,
            translationLRC: resp.tlyric?.lyric,
            sourceLabel: "NetEase"
        )
    }

    // MARK: - Private Transport

    private func resolveTransportMode() throws -> TransportMode {
        let rawBase = (try? keychain.get(.neteaseGatewayBaseURL))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if rawBase.isEmpty {
            if allowDirectWebFallback {
                return .directWeb
            }
            throw PlatformProviderError.missingGatewayURL
        }
        let normalized = rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let baseURL = URL(string: normalized),
              let scheme = baseURL.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = baseURL.host, !host.isEmpty else {
            throw PlatformProviderError.invalidGatewayURL
        }
        return .gateway(baseURL: normalized)
    }

    private func searchRequest(
        query: String,
        type: String,
        limit: Int,
        mode: TransportMode
    ) async throws -> (Data, HTTPURLResponse) {
        let clampedLimit = String(min(max(limit, 1), 50))
        switch mode {
        case .gateway:
            return try await requestData(
                method: "GET",
                path: "/cloudsearch",
                query: ["keywords": query, "type": type, "limit": clampedLimit]
            )
        case .directWeb:
            return try await requestData(
                method: "POST",
                path: "/api/cloudsearch/pc",
                formBody: ["s": query, "type": type, "limit": clampedLimit, "offset": "0"]
            )
        }
    }

    private func requestData(
        method: String,
        path: String,
        query: [String: String] = [:],
        formBody: [String: String]? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let mode = try resolveTransportMode()
        let baseString: String
        switch mode {
        case .gateway(let baseURL):
            baseString = baseURL
        case .directWeb:
            baseString = Self.directBaseURL
        }

        guard var components = URLComponents(string: "\(baseString)\(path)") else {
            throw PlatformProviderError.invalidGatewayURL
        }

        let cookie = (try? keychain.get(.neteaseCookie))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !mode.isDirect && !cookie.isEmpty {
            items.append(URLQueryItem(name: "cookie", value: cookie))
        }
        components.queryItems = items.isEmpty ? nil : items

        guard let url = components.url else {
            throw PlatformProviderError.invalidGatewayURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 12

        if mode.isDirect {
            request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            request.setValue("https://music.163.com", forHTTPHeaderField: "Origin")
            request.setValue(Self.desktopSafariUserAgent, forHTTPHeaderField: "User-Agent")
            let effectiveCookie = cookie.isEmpty ? "os=pc; appver=2.9.7" : "os=pc; appver=2.9.7; \(cookie)"
            request.setValue(effectiveCookie, forHTTPHeaderField: "Cookie")
        } else if !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        if let formBody {
            var formComponents = URLComponents()
            formComponents.queryItems = formBody.map { URLQueryItem(name: $0.key, value: $0.value) }
            request.httpBody = formComponents.percentEncodedQuery?.data(using: .utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformProviderError.decodingFailed
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 301 || http.statusCode == 401 {
                throw PlatformProviderError.notAuthenticated(.netease)
            }
            throw PlatformProviderError.httpError(http.statusCode)
        }
        if let envelope = try? JSONDecoder().decode(GatewayCodeEnvelope.self, from: data),
           let code = envelope.code {
            let allowedCodes: Set<Int> = [200, 800, 801, 802, 803]
            if code == 301 {
                throw PlatformProviderError.notAuthenticated(.netease)
            }
            if !allowedCodes.contains(code) {
                throw PlatformProviderError.httpError(code)
            }
        }
        return (data, http)
    }

    private func resolveOuterFallbackURL(externalTrackID: String) async -> URL? {
        guard let candidate = URL(string: "https://music.163.com/song/media/outer/url?id=\(externalTrackID).mp3") else {
            return nil
        }
        var request = URLRequest(url: candidate)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 8
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue(Self.desktopSafariUserAgent, forHTTPHeaderField: "User-Agent")

        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...399).contains(http.statusCode),
              let finalURL = http.url,
              !finalURL.path.contains("404") else {
            return nil
        }
        return Self.normalizeStreamURL(finalURL.absoluteString) ?? finalURL
    }

    private static func extractCookieHeader(from response: HTTPURLResponse) -> String? {
        guard let url = response.url,
              let headerFields = response.allHeaderFields as? [String: String] else {
            return nil
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        guard !cookies.isEmpty else { return nil }
        return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private static func normalizeImageURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") {
            return "https://" + raw.dropFirst("http://".count)
        }
        return raw
    }

    private static func normalizeStreamURL(_ raw: String) -> URL? {
        if raw.hasPrefix("http://") {
            return URL(string: "https://" + raw.dropFirst("http://".count))
        }
        return URL(string: raw)
    }

    private func timestampString() -> String {
        String(Int(Date().timeIntervalSince1970 * 1000))
    }

    private static func mapSong(_ song: SongDTO) -> RemoteTrackDTO {
        let artists = (song.ar ?? song.artists ?? []).map(\.name).joined(separator: ", ")
        let albumObj = song.al ?? song.album
        let ms = song.dt ?? song.duration ?? 0
        return RemoteTrackDTO(
            platform: .netease,
            externalTrackID: String(song.id),
            title: song.name,
            artist: artists,
            album: albumObj?.name ?? "",
            durationSeconds: Double(ms) / 1000.0,
            artworkURLString: normalizeImageURL(albumObj?.picUrl)
        )
    }

    // MARK: - DTOs

    private struct GatewayCodeEnvelope: Decodable {
        let code: Int?
    }

    private struct AccountResponse: Decodable {
        struct Profile: Decodable {
            let userId: Int
            let nickname: String?
            let avatarUrl: String?
        }
        let code: Int
        let profile: Profile?
    }

    private struct QRKeyResponse: Decodable {
        struct Body: Decodable { let unikey: String }
        let unikey: String?
        let data: Body?

        var resolvedUnikey: String? {
            if let unikey, !unikey.isEmpty { return unikey }
            return data?.unikey
        }
    }

    private struct QRCreateResponse: Decodable {
        struct Body: Decodable { let qrurl: String }
        let data: Body?
    }

    private struct QRCheckResponse: Decodable {
        let code: Int
        let cookie: String?
        let nickname: String?
    }

    private struct UserPlaylistsResponse: Decodable {
        struct PlaylistDTO: Decodable {
            let id: Int
            let name: String
            let description: String?
            let coverImgUrl: String?
        }
        let playlist: [PlaylistDTO]
    }

    private struct PersonalizedPlaylistsResponse: Decodable {
        struct Item: Decodable {
            let id: Int
            let name: String
            let copywriter: String?
            let picUrl: String?
        }
        let result: [Item]
    }

    private struct PlaylistSearchResponse: Decodable {
        struct PlaylistDTO: Decodable {
            let id: Int
            let name: String
            let description: String?
            let coverImgUrl: String?
        }
        struct Body: Decodable {
            let playlists: [PlaylistDTO]?
        }
        let result: Body?
    }

    private struct SongDTO: Decodable {
        struct Artist: Decodable { let name: String }
        struct Album: Decodable {
            let name: String?
            let picUrl: String?
        }
        let id: Int
        let name: String
        let ar: [Artist]?
        let artists: [Artist]?
        let al: Album?
        let album: Album?
        let dt: Int?
        let duration: Int?
    }

    private struct PlaylistTracksResponse: Decodable {
        let songs: [SongDTO]
    }

    private struct DirectPlaylistDetailResponse: Decodable {
        struct Body: Decodable {
            let tracks: [SongDTO]?
        }
        let playlist: Body?
    }

    private struct DailyRecommendResponse: Decodable {
        struct Body: Decodable { let dailySongs: [SongDTO] }
        let data: Body?
    }

    private struct PersonalizedNewSongResponse: Decodable {
        struct Item: Decodable {
            let picUrl: String?
            let song: SongDTO?
        }
        let result: [Item]
    }

    private struct PersonalFMResponse: Decodable {
        let data: [SongDTO]
    }

    private struct CloudSearchResponse: Decodable {
        struct Body: Decodable { let songs: [SongDTO]? }
        let result: Body?
    }

    private struct HotSearchDetailResponse: Decodable {
        struct Item: Decodable { let searchWord: String }
        let data: [Item]
    }

    private struct HotSearchSimpleResponse: Decodable {
        struct Item: Decodable { let first: String }
        struct Body: Decodable { let hots: [Item]? }
        let result: Body?
    }

    private struct SongURLResponse: Decodable {
        struct Item: Decodable {
            let id: Int
            let url: String?
        }
        let data: [Item]
    }

    private struct LyricResponse: Decodable {
        struct LyricBody: Decodable { let lyric: String? }
        let lrc: LyricBody?
        let tlyric: LyricBody?
    }
}
