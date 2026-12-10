import Foundation

public actor LRCLIBClient {
    private struct LRCLIBResponse: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
    }

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchLyrics(
        title: String,
        artist: String,
        album: String? = nil,
        duration: Double
    ) async throws -> LyricsDocument? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if let album, !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        components?.queryItems = items

        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("PrimeDonut/1.0 (personal research player)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 8

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }

        let decoded = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
        if decoded.instrumental == true {
            return LyricsDocument(lines: [], isInstrumental: true, sourceLabel: "LRCLIB")
        }
        if let synced = decoded.syncedLyrics, !synced.isEmpty {
            return LRCParser.parse(lrc: synced, sourceLabel: "LRCLIB")
        }
        if let plain = decoded.plainLyrics, !plain.isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .enumerated()
                .map { idx, text in LyricLine(time: Double(idx) * 3.0, text: text) }
            return LyricsDocument(lines: lines, isInstrumental: lines.isEmpty, sourceLabel: "LRCLIB")
        }
        return nil
    }
}
