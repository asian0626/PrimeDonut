import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@Suite(.serialized)
struct YouTubeMusicProviderTests {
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

    @Test func parsesISO8601DurationAndGeneratesSAPISIDHash() {
        #expect(YouTubeMusicProvider.parseISO8601Duration("PT3M42S") == 222)
        #expect(YouTubeMusicProvider.parseISO8601Duration("PT1H2M5S") == 3725)

        let header = YouTubeMusicProvider.makeSAPISIDHashHeader(
            cookieHeader: "SID=abc; SAPISID=my_sapisid_value; HSID=xyz",
            origin: "https://music.youtube.com",
            timestamp: 1_700_000_000
        )
        #expect(header?.hasPrefix("SAPISIDHASH 1700000000_") == true)
    }

    @Test func searchesTracksAndResolvesAdaptiveAudioStream() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .youtubeAPIKey: "test-yt-key"
        ])
        MockURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path
            let payload: String
            if path == "/youtube/v3/search" {
                payload = #"{"items":[{"id":{"videoId":"vid123"},"snippet":{"title":"Neon Song","channelTitle":"ArtistVEVO","thumbnails":{"high":{"url":"https://i.ytimg.com/vi/vid123/hq.jpg"}}}}]}"#
            } else if path == "/youtube/v3/videos" {
                payload = #"{"items":[{"id":"vid123","snippet":{"title":"Neon Song","channelTitle":"ArtistVEVO"},"contentDetails":{"duration":"PT2M48S"}}]}"#
            } else if path == "/youtubei/v1/player" {
                payload = #"{"streamingData":{"adaptiveFormats":[{"itag":140,"mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","url":"https://rr1.googlevideo.com/audio.m4a"}]}}"#
            } else {
                payload = #"{}"#
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let provider = YouTubeMusicProvider(keychain: keychain, session: makeSession())
        let tracks = try await provider.searchTracks(query: "Neon Song", limit: 10)
        #expect(tracks.count == 1)
        #expect(tracks.first?.externalTrackID == "vid123")
        #expect(tracks.first?.durationSeconds == 168)

        let stream = try await provider.resolvePlayableStreamURL(externalTrackID: "vid123", quality: .standard)
        #expect(stream?.absoluteString == "https://rr1.googlevideo.com/audio.m4a")
    }

    @Test func filtersNonEmbeddableVideosAndFallsBackToInnerTubeOnQuotaError() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .youtubeAPIKey: "test-yt-key"
        ])

        // 1. Filters embeddable == false
        MockURLProtocol.handler = { request in
            let url = request.url!
            let payload: String
            if url.path == "/youtube/v3/search" {
                payload = #"{"items":[{"id":{"videoId":"vid-blocked"},"snippet":{"title":"Blocked Song","channelTitle":"ArtistVEVO"}},{"id":{"videoId":"vid-ok"},"snippet":{"title":"Playable Song","channelTitle":"Artist - Topic"}}]}"#
            } else if url.path == "/youtube/v3/videos" {
                payload = #"{"items":[{"id":"vid-blocked","snippet":{"title":"Blocked Song"},"contentDetails":{"duration":"PT3M00S"},"status":{"embeddable":false}},{"id":"vid-ok","snippet":{"title":"Playable Song"},"contentDetails":{"duration":"PT3M05S"},"status":{"embeddable":true}}]}"#
            } else {
                payload = #"{}"#
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let provider = YouTubeMusicProvider(keychain: keychain, session: makeSession())
        let filtered = try await provider.searchTracks(query: "Song", limit: 10)
        #expect(filtered.map(\.externalTrackID) == ["vid-ok"])

        // 2. Falls back to InnerTube /youtubei/v1/search when Data API returns 403 quota error
        MockURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/youtube/v3/search" {
                let resp = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            if url.path == "/youtubei/v1/search" {
                let payload = #"""
                {"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"musicShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"yt-inner-1"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Love Is Gone"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"SLANDER"},{"text":" • "},{"text":"Love Is Gone"},{"text":" • "},{"text":"4:16"}]}}}],"thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/vi/yt-inner-1/hq.jpg"}]}}}}}]}}]}}}}]}}}
                """#
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, payload.data(using: .utf8)!)
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{}".utf8))
        }

        let innerTubeTracks = try await provider.searchTracks(query: "Love Is Gone", limit: 10)
        #expect(innerTubeTracks.count == 1)
        #expect(innerTubeTracks.first?.externalTrackID == "yt-inner-1")
        #expect(innerTubeTracks.first?.title == "Love Is Gone")
        #expect(innerTubeTracks.first?.artist == "SLANDER")
        #expect(innerTubeTracks.first?.durationSeconds == 256)
    }
}
