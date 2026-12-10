import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@Suite(.serialized)
struct NetEaseProviderTests {
    private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.unknown))
                return
            }
            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test func parsesPlaylistsStreamURLAndBilingualLyrics() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .neteaseGatewayBaseURL: "http://localhost:3000",
            .neteaseCookie: "MUSIC_U=mocktoken123"
        ])

        MockURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path
            let payload: String
            if path.contains("/user/account") {
                payload = #"{"code":200,"profile":{"userId":42,"nickname":"DonutUser"}}"#
            } else if path.contains("/user/playlist") {
                payload = #"{"code":200,"playlist":[{"id":101,"name":"我喜歡的音樂","description":"Fav","coverImgUrl":"https://img/1.jpg"}]}"#
            } else if path.contains("/song/url/v1") {
                payload = #"{"code":200,"data":[{"id":555,"url":"https://stream.example.com/555.mp3","code":200}]}"#
            } else if path.contains("/lyric/new") {
                payload = #"{"code":200,"lrc":{"lyric":"[00:05.00]Hello"},"tlyric":{"lyric":"[00:05.00]你好"}}"#
            } else {
                payload = #"{"code":200}"#
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let provider = NetEaseProvider(keychain: keychain, session: makeSession())
        let playlists = try await provider.fetchPlaylists()
        #expect(playlists.count == 1)
        #expect(playlists.first?.externalPlaylistID == "101")
        #expect(playlists.first?.name == "我喜歡的音樂")

        let streamURL = try await provider.resolvePlayableStreamURL(externalTrackID: "555", quality: .exhigh)
        #expect(streamURL?.absoluteString == "https://stream.example.com/555.mp3")

        let lyrics = try #require(try await provider.fetchLyrics(externalTrackID: "555"))
        #expect(lyrics.lines.count == 1)
        #expect(lyrics.lines.first?.text == "Hello")
        #expect(lyrics.lines.first?.translation == "你好")
    }

    @Test func missingGatewayThrowsStructuredConfigurationError() async {
        let keychain = InMemoryKeychainStore()
        let provider = NetEaseProvider(keychain: keychain, session: makeSession())
        await #expect(throws: PlatformProviderError.missingGatewayURL) {
            _ = try await provider.fetchPlaylists()
        }
    }

    @Test func rejectsMissingSchemeAndMapsNetEaseCode301ToNotAuthenticated() async throws {
        let badKeychain = InMemoryKeychainStore(initialValues: [.neteaseGatewayBaseURL: "localhost:3000"])
        let badProvider = NetEaseProvider(keychain: badKeychain, session: makeSession())
        await #expect(throws: PlatformProviderError.invalidGatewayURL) {
            _ = try await badProvider.fetchPlaylists()
        }

        let validKeychain = InMemoryKeychainStore(initialValues: [.neteaseGatewayBaseURL: "https://api.example.com"])
        MockURLProtocol.handler = { request in
            let payload = #"{"code":301,"message":"需要登录"}"#.data(using: .utf8)!
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload)
        }
        let provider = NetEaseProvider(keychain: validKeychain, session: makeSession())
        await #expect(throws: PlatformProviderError.notAuthenticated(.netease)) {
            _ = try await provider.fetchPlaylists()
        }
    }

    @Test func directWebFallbackParsesAccountRecommendedPlaylistsHotSearchAndUpgradesHTTPS() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .neteaseCookie: "MUSIC_U=directcookie"
        ])
        MockURLProtocol.handler = { request in
            let url = request.url!
            #expect(url.host == "music.163.com")
            let path = url.path
            let payload: String
            if path == "/api/nuser/account/get" {
                payload = #"{"code":200,"profile":{"userId":77,"nickname":"DirectDonut","avatarUrl":"http://p1.music.126.net/a.jpg"}}"#
            } else if path == "/api/personalized/playlist" {
                payload = #"{"code":200,"result":[{"id":909,"name":"每日私人推薦","copywriter":"Daily Mix","picUrl":"http://p2.music.126.net/p.jpg"}]}"#
            } else if path == "/api/search/hot/detail" {
                payload = #"{"code":200,"data":[{"searchWord":"我們的歌"},{"searchWord":"鄧紫棋"}]}"#
            } else if path == "/api/song/enhance/player/url/v1" {
                payload = #"{"code":200,"data":[{"id":123,"url":"http://m701.music.126.net/song.mp3","code":200}]}"#
            } else {
                payload = #"{"code":200}"#
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let directProvider = NetEaseProvider(keychain: keychain, session: makeSession(), allowDirectWebFallback: true)
        let profile = try #require(try await directProvider.fetchAccountProfile())
        #expect(profile.nickname == "DirectDonut")
        #expect(profile.avatarURLString == "https://p1.music.126.net/a.jpg")

        let playlists = try await directProvider.fetchRecommendedPlaylists(limit: 5)
        #expect(playlists.first?.coverURLString == "https://p2.music.126.net/p.jpg")

        let hot = try await directProvider.fetchHotSearchKeywords()
        #expect(hot == ["我們的歌", "鄧紫棋"])

        let stream = try await directProvider.resolvePlayableStreamURL(externalTrackID: "123", quality: .standard)
        #expect(stream?.absoluteString == "https://m701.music.126.net/song.mp3")
    }
}
