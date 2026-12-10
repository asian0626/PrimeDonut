import Foundation

public actor CrossPlatformMatcher {
    public init() {}

    public func match(
        track: UnifiedTrackSnapshot,
        targetPlatform: MusicPlatform,
        using provider: MusicPlatformProvider
    ) async -> TrackSourceBinding? {
        if targetPlatform == track.primarySource,
           let existing = track.binding(for: targetPlatform) {
            return existing
        }
        return await matchCandidates(track: track, targetPlatform: targetPlatform, using: provider, maxResults: 1).first
    }

    public func matchCandidates(
        track: UnifiedTrackSnapshot,
        targetPlatform: MusicPlatform,
        using provider: MusicPlatformProvider,
        maxResults: Int = 3
    ) async -> [TrackSourceBinding] {
        let query = "\(track.title) \(track.artist)"
        guard let candidates = try? await provider.searchTracks(query: query, limit: 10),
              !candidates.isEmpty else {
            return []
        }

        let capped = max(1, maxResults)
        if targetPlatform == .youtubeMusic {
            return bestYouTubeMatches(for: track, among: candidates, maxResults: capped)
        }
        return bestMatches(for: track, among: candidates, targetPlatform: targetPlatform, maxResults: capped)
    }

    public func searchCandidates(
        for track: UnifiedTrackSnapshot,
        across providers: [MusicPlatformProvider]
    ) async -> [TrackSourceBinding] {
        await withTaskGroup(of: TrackSourceBinding?.self) { group in
            for provider in providers {
                group.addTask {
                    await self.match(track: track, targetPlatform: provider.platform, using: provider)
                }
            }
            var results: [TrackSourceBinding] = []
            for await binding in group {
                if let binding {
                    results.append(binding)
                }
            }
            return results.sorted { $0.confidence > $1.confidence }
        }
    }

    private func bestMatches(
        for source: UnifiedTrackSnapshot,
        among candidates: [RemoteTrackDTO],
        targetPlatform: MusicPlatform,
        maxResults: Int
    ) -> [TrackSourceBinding] {
        var matches: [TrackSourceBinding] = []
        var seenIDs: Set<String> = []

        // 1. Exact ISRC match (confidence = 1.0)
        if let srcISRC = source.isrc?.trimmingCharacters(in: .whitespacesAndNewlines),
           !srcISRC.isEmpty {
            for exact in candidates where exact.isrc?.caseInsensitiveCompare(srcISRC) == .orderedSame {
                if seenIDs.insert(exact.externalTrackID).inserted {
                    matches.append(TrackSourceBinding(
                        platform: targetPlatform,
                        externalTrackID: exact.externalTrackID,
                        streamURLString: exact.streamURLString,
                        isrc: exact.isrc,
                        durationSeconds: exact.durationSeconds,
                        confidence: 1.0
                    ))
                }
            }
        }

        // 2. Normalized title + artist + duration tolerance <= 4.0s
        let targetTitle = Self.normalize(source.title)
        let targetArtist = Self.normalize(source.artist)

        var scored: [(RemoteTrackDTO, Double)] = []
        for candidate in candidates {
            if seenIDs.contains(candidate.externalTrackID) { continue }
            if source.durationSeconds > 0 && candidate.durationSeconds > 0 {
                let delta = abs(source.durationSeconds - candidate.durationSeconds)
                if delta > 4.0 {
                    continue
                }
            }

            let candTitle = Self.normalize(candidate.title)
            let candArtist = Self.normalize(candidate.artist)
            let titleSim = Self.similarity(targetTitle, candTitle)
            let artistSim = targetArtist.isEmpty || candArtist.isEmpty
                ? 0.9
                : Self.similarity(targetArtist, candArtist)

            let durationBonus: Double
            if source.durationSeconds > 0 && candidate.durationSeconds > 0 {
                let delta = abs(source.durationSeconds - candidate.durationSeconds)
                durationBonus = max(0, 1.0 - (delta / 4.0)) * 0.1
            } else {
                durationBonus = 0.05
            }

            let score = min(1.0, titleSim * 0.65 + artistSim * 0.25 + durationBonus)
            if score >= 0.85 {
                scored.append((candidate, score))
            }
        }

        for (candidate, score) in scored.sorted(by: { $0.1 > $1.1 }) {
            if seenIDs.insert(candidate.externalTrackID).inserted {
                matches.append(TrackSourceBinding(
                    platform: targetPlatform,
                    externalTrackID: candidate.externalTrackID,
                    streamURLString: candidate.streamURLString,
                    isrc: candidate.isrc,
                    durationSeconds: candidate.durationSeconds,
                    confidence: score
                ))
            }
        }
        return Array(matches.prefix(maxResults))
    }

    private func bestYouTubeMatches(
        for source: UnifiedTrackSnapshot,
        among candidates: [RemoteTrackDTO],
        maxResults: Int
    ) -> [TrackSourceBinding] {
        let targetTitle = Self.normalize(source.title)
        let primaryArtistRaw = source.artist
            .split(whereSeparator: { $0 == "," || $0 == "/" || $0 == "&" })
            .first
            .map(String.init) ?? source.artist
        let normalizedPrimaryArtist = Self.normalize(primaryArtistRaw)
        let normalizedFullArtist = Self.normalize(source.artist)

        let sourceLowerTitle = source.title.lowercased()
        let blockedTerms = ["伴奏", "instrumental", "karaoke", "off vocal", "backing track"]
        let allowInstrumental = blockedTerms.contains { sourceLowerTitle.contains($0) }
        let targetIsCJK = Self.containsCJK(source.title)

        var scored: [(RemoteTrackDTO, Double)] = []
        for candidate in candidates {
            if !allowInstrumental {
                let candLower = candidate.title.lowercased()
                if blockedTerms.contains(where: { candLower.contains($0) }) {
                    continue
                }
            }

            if source.durationSeconds > 0 && candidate.durationSeconds > 0 {
                let delta = abs(source.durationSeconds - candidate.durationSeconds)
                if delta > 12.0 {
                    continue
                }
            }

            let cleanedChannel = Self.cleanYouTubeChannel(candidate.artist)
            let cleanedVideoTitle = Self.cleanYouTubeTitle(candidate.title)
            var rawSegments = [cleanedVideoTitle]
            if let dashRange = cleanedVideoTitle.range(of: " - ") {
                rawSegments.append(String(cleanedVideoTitle[dashRange.upperBound...]))
            }
            for pattern in [#"《([^》]+)》"#, #"「([^」]+)」"#, #"\[([^\]]+)\]"#] {
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    let ns = cleanedVideoTitle as NSString
                    for match in regex.matches(in: cleanedVideoTitle, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                        rawSegments.append(ns.substring(with: match.range(at: 1)))
                    }
                }
            }

            var titleCandidates: [String] = []
            for segment in rawSegments {
                let norm = Self.normalize(segment)
                if !norm.isEmpty {
                    titleCandidates.append(norm)
                }
                if targetIsCJK {
                    let cjkOnly = Self.cjkScalarsOnly(norm)
                    if !cjkOnly.isEmpty {
                        titleCandidates.append(cjkOnly)
                    }
                }
            }
            let titleSim = titleCandidates.map { Self.similarity(targetTitle, $0) }.max() ?? 0

            let normChannel = Self.normalize(cleanedChannel)
            let normRawTitle = Self.normalize(candidate.title)
            var artistSim = max(
                Self.similarity(normalizedFullArtist, normChannel),
                Self.similarity(normalizedPrimaryArtist, normChannel)
            )
            if !normalizedPrimaryArtist.isEmpty,
               (normChannel.contains(normalizedPrimaryArtist) || normRawTitle.contains(normalizedPrimaryArtist)) {
                artistSim = max(artistSim, 0.95)
            }

            let durationBonus: Double
            if source.durationSeconds > 0 && candidate.durationSeconds > 0 {
                let delta = abs(source.durationSeconds - candidate.durationSeconds)
                durationBonus = max(0, 1.0 - (delta / 12.0)) * 0.1
            } else {
                durationBonus = 0.05
            }

            let lowerTitle = candidate.title.lowercased()
            let lowerArtist = candidate.artist.lowercased()
            let isAudioOrTopic = lowerArtist.hasSuffix("- topic")
                || lowerTitle.contains("audio")
                || lowerTitle.contains("lyric")
            let embedPreferenceBonus = isAudioOrTopic ? 0.03 : 0.0

            let score = min(1.0, titleSim * 0.65 + artistSim * 0.25 + durationBonus + embedPreferenceBonus)
            if score >= 0.80 {
                scored.append((candidate, score))
            }
        }

        var seenIDs: Set<String> = []
        var results: [TrackSourceBinding] = []
        for (candidate, score) in scored.sorted(by: { $0.1 > $1.1 }) {
            if seenIDs.insert(candidate.externalTrackID).inserted {
                results.append(TrackSourceBinding(
                    platform: .youtubeMusic,
                    externalTrackID: candidate.externalTrackID,
                    streamURLString: candidate.streamURLString,
                    isrc: candidate.isrc,
                    durationSeconds: candidate.durationSeconds,
                    confidence: score
                ))
                if results.count >= maxResults { break }
            }
        }
        return results
    }

    private static func cleanYouTubeChannel(_ channel: String) -> String {
        channel
            .replacingOccurrences(of: #"\s*-\s*Topic$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"VEVO$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanYouTubeTitle(_ title: String) -> String {
        let patterns = [
            #"\s*【[^】]*】"#,
            #"\s*[\(\[（【《]\s*(?:歌詞(?:版|拼音)?|歌词(?:版|拼音)?|動態歌詞|动态歌词|完整版|高清|official\s*(?:music\s*)?(?:video|audio|lyric\s*video|visualizer)|lyrics?|audio|visualizer|mv|hd|4k)[^\)\]）】》]*[\)\]）】》]"#
        ]
        var cleaned = title
        for pattern in patterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func containsCJK(_ string: String) -> Bool {
        string.unicodeScalars.contains(where: isCJKScalar)
    }

    private static func cjkScalarsOnly(_ string: String) -> String {
        String(String.UnicodeScalarView(string.unicodeScalars.filter(isCJKScalar)))
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, // Hiragana & Katakana
             0x4E00...0x9FFF, // CJK Unified Ideographs
             0x3400...0x4DBF, // CJK Extension A
             0xAC00...0xD7AF: // Hangul Syllables
            return true
        default:
            return false
        }
    }

    public static func normalize(_ raw: String) -> String {
        let mutable = NSMutableString(string: raw)
        CFStringTransform(mutable, nil, "Hant-Hans" as CFString, false)
        CFStringTransform(mutable, nil, kCFStringTransformFullwidthHalfwidth, false)
        var cleaned = (mutable as String).lowercased()

        // Strip trailing parenthetical metadata tags like (Remastered), (Live), [feat. X]
        let patterns = [
            #"\s*[\(\[（【](?:remaster(?:ed)?|live|ver\.?|version|feat\.?[^)\]]*|ft\.?[^)\]]*|explicit|mono|stereo|deluxe|radio edit)[^\)\]）】]*[\)\]）】]"#,
            #"\s*-\s*(?:remaster(?:ed)?|live|single|mono|stereo).*$"#
        ]
        for pattern in patterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }

        let scalars = cleaned.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func similarity(_ lhs: String, _ rhs: String) -> Double {
        if lhs == rhs { return 1.0 }
        if lhs.isEmpty || rhs.isEmpty { return 0.0 }
        let dist = levenshtein(Array(lhs), Array(rhs))
        let maxLen = max(lhs.count, rhs.count)
        return max(0.0, 1.0 - Double(dist) / Double(maxLen))
    }

    private static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        var prev = Array(0...b.count)
        for (i, ca) in a.enumerated() {
            var curr = [i + 1] + Array(repeating: 0, count: b.count)
            for (j, cb) in b.enumerated() {
                if ca == cb {
                    curr[j + 1] = prev[j]
                } else {
                    curr[j + 1] = min(prev[j], prev[j + 1], curr[j]) + 1
                }
            }
            prev = curr
        }
        return prev[b.count]
    }
}
