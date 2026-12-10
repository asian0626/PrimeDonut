import Foundation

public enum ITunesPreviewFallbackResolver {
    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            let trackName: String?
            let artistName: String?
            let previewUrl: String?
            let trackTimeMillis: Int?
        }
        let results: [Item]
    }

    public static func resolvePreviewURL(
        for track: UnifiedTrackSnapshot,
        session: URLSession = .shared
    ) async -> URL? {
        let primaryArtist = track.artist
            .split(whereSeparator: { $0 == "," || $0 == "/" || $0 == "&" })
            .first
            .map(String.init) ?? track.artist
        let rawTerm = "\(track.title) \(primaryArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTerm.isEmpty else { return nil }

        let targetTitle = CrossPlatformMatcher.normalize(track.title)
        let targetArtist = CrossPlatformMatcher.normalize(primaryArtist)

        for country in preferredStorefronts(for: rawTerm) {
            var components = URLComponents(string: "https://itunes.apple.com/search")
            var items = [
                URLQueryItem(name: "term", value: rawTerm),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "5")
            ]
            if let country, !country.isEmpty {
                items.append(URLQueryItem(name: "country", value: country))
            }
            components?.queryItems = items
            guard let url = components?.url else { continue }

            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
                continue
            }

            for item in decoded.results {
                guard let previewStr = item.previewUrl,
                      let previewURL = URL(string: previewStr),
                      let itemTitle = item.trackName,
                      let itemArtist = item.artistName else {
                    continue
                }
                let normItemTitle = CrossPlatformMatcher.normalize(itemTitle)
                let normItemArtist = CrossPlatformMatcher.normalize(itemArtist)
                let titleMatches = normItemTitle == targetTitle
                    || (!targetTitle.isEmpty && normItemTitle.contains(targetTitle))
                let artistMatches = targetArtist.isEmpty
                    || normItemArtist.contains(targetArtist)
                    || targetArtist.contains(normItemArtist)
                let romanizedDurationMatch: Bool = {
                    guard normItemTitle == targetTitle,
                          track.durationSeconds > 0,
                          let ms = item.trackTimeMillis else {
                        return false
                    }
                    return abs(track.durationSeconds - Double(ms) / 1000.0) <= 3.0
                }()
                if titleMatches && (artistMatches || romanizedDurationMatch) {
                    return previewURL
                }
            }
        }
        return nil
    }

    private static func preferredStorefronts(for text: String) -> [String?] {
        let scalars = text.unicodeScalars
        let hasKana = scalars.contains { (0x3040...0x30FF).contains($0.value) }
        if hasKana {
            return ["JP", "TW", nil]
        }
        let hasHan = scalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
        if hasHan {
            return ["TW", "HK", nil]
        }
        var seen: Set<String> = []
        var list: [String?] = []
        if let region = Locale.current.region?.identifier, !region.isEmpty, seen.insert(region).inserted {
            list.append(region)
        }
        list.append(nil)
        return list
    }
}
