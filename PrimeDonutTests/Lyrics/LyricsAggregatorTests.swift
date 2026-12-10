import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@Suite(.serialized)
struct LyricsAggregatorTests {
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

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    @Test func prefersPlatformNativeLyricsBeforeLRCLIBFallback() async throws {
        MockURLProtocol.handler = { _ in
            Issue.record("LRCLIB should not be called when platform lyrics exist")
            throw URLError(.cancelled)
        }
        let client = LRCLIBClient(session: makeMockSession())
        let service = LyricsAggregatorService(lrclibClient: client)

        let track = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "nc-1",
            title: "Song",
            artist: "Singer",
            album: "Album",
            durationSeconds: 180,
            primarySource: .netease,
            bindings: []
        )

        let nativeDoc = LyricsDocument(lines: [LyricLine(time: 1.0, text: "Native line")], sourceLabel: "NetEase")
        let result = await service.loadLyrics(for: track) { _ in nativeDoc }
        #expect(result.lines.count == 1)
        #expect(result.lines.first?.text == "Native line")
        #expect(result.sourceLabel == "NetEase")
    }

    @Test func fallsBackToLRCLIBWhenPlatformLyricsUnavailable() async throws {
        let json = """
        {
          "syncedLyrics": "[00:05.00]From LRCLIB\\n[00:10.00]Second line",
          "plainLyrics": "From LRCLIB\\nSecond line",
          "instrumental": false
        }
        """.data(using: .utf8)!
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, json)
        }
        let client = LRCLIBClient(session: makeMockSession())
        let service = LyricsAggregatorService(lrclibClient: client)

        let track = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "am-1",
            title: "Starlight",
            artist: "Donut",
            album: "Sky",
            durationSeconds: 200,
            primarySource: .appleMusic,
            bindings: []
        )

        let result = await service.loadLyrics(for: track) { _ in nil }
        #expect(result.lines.count == 2)
        #expect(result.lines[0].text == "From LRCLIB")
        #expect(result.sourceLabel == "LRCLIB")
    }

    @Test func localAudioProviderLoadsThreeDemoTracksAndBilingualLyrics() async throws {
        let provider = LocalAudioProvider()
        let tracks = await provider.loadDemoTracks()
        #expect(tracks.count == 3)
        #expect(tracks.allSatisfy { $0.streamURLString != nil })

        let lyrics = try #require(await provider.loadLyrics(forExternalTrackID: "demo-01-glazed-dawn"))
        #expect(lyrics.lines.count == 4)
        #expect(lyrics.hasTranslation == true)
    }

    @Test func localAudioProviderImportsUppercaseExtensionAndSearchesImportedFiles() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sourceDir = tempRoot.appendingPathComponent("src", isDirectory: true)
        let importDir = tempRoot.appendingPathComponent("imported", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let demoWav = try #require(AppBundle.resources.url(forResource: "demo_en", withExtension: "wav", subdirectory: "DemoAudio") ?? AppBundle.resources.url(forResource: "demo_en", withExtension: "wav"))
        let uppercaseAudio = sourceDir.appendingPathComponent("MyCustomSong.WAV")
        try FileManager.default.copyItem(at: demoWav, to: uppercaseAudio)

        let provider = LocalAudioProvider(importedDirectory: importDir)
        let dto = try await provider.importAudioFile(from: uppercaseAudio)
        #expect(dto.streamURLString?.hasSuffix(".wav") == true)

        let resolved = try await provider.resolvePlayableStreamURL(externalTrackID: dto.externalTrackID, quality: .standard)
        #expect(resolved != nil)

        let matches = try await provider.searchTracks(query: "MyCustomSong", limit: 10)
        #expect(matches.contains(where: { $0.externalTrackID == dto.externalTrackID }))
    }
}
