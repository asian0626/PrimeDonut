import Foundation

public struct LRCParser: Sendable {
    private static let timestampPattern = #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#

    public static func parse(
        lrc: String,
        translationLRC: String? = nil,
        sourceLabel: String = ""
    ) -> LyricsDocument {
        let primaryEntries = parseTimedLines(from: lrc)
        if primaryEntries.isEmpty {
            return LyricsDocument(lines: [], isInstrumental: true, sourceLabel: sourceLabel)
        }

        let isInstrumentalOnly = primaryEntries.count == 1 && isInstrumentalHint(primaryEntries[0].text)
        var parsedLines = primaryEntries.map { LyricLine(time: $0.time, text: $0.text) }

        if let translationLRC, !translationLRC.isEmpty {
            let transEntries = parseTimedLines(from: translationLRC)
            for idx in parsedLines.indices {
                let targetTime = parsedLines[idx].time
                if let match = transEntries.min(by: { abs($0.time - targetTime) < abs($1.time - targetTime) }),
                   abs(match.time - targetTime) <= 0.25,
                   !match.text.isEmpty {
                    parsedLines[idx].translation = match.text
                }
            }
        }

        return LyricsDocument(
            lines: parsedLines,
            isInstrumental: isInstrumentalOnly,
            sourceLabel: sourceLabel
        )
    }

    public static func activeLineIndex(in lines: [LyricLine], at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count - 1
        var best: Int?

        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= time + 0.05 {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }

    private struct TimedEntry {
        var time: TimeInterval
        var text: String
    }

    private static func parseTimedLines(from raw: String) -> [TimedEntry] {
        guard let regex = try? NSRegularExpression(pattern: timestampPattern) else {
            return []
        }

        var entries: [TimedEntry] = []
        let lines = raw.components(separatedBy: .newlines)

        for rawLine in lines {
            let nsLine = rawLine as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = regex.matches(in: rawLine, range: fullRange)
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.location + matches.last!.range.length
            let lyricText = nsLine.substring(from: lastEnd)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !lyricText.isEmpty else { continue }

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                guard let minutes = Double(minStr), let seconds = Double(secStr) else { continue }

                var fraction: Double = 0
                if match.range(at: 3).location != NSNotFound {
                    let msStr = nsLine.substring(with: match.range(at: 3))
                    if let rawMs = Double(msStr) {
                        fraction = msStr.count == 3 ? rawMs / 1000.0 : rawMs / pow(10.0, Double(msStr.count))
                    }
                }
                entries.append(TimedEntry(time: minutes * 60.0 + seconds + fraction, text: lyricText))
            }
        }

        return entries.sorted { $0.time < $1.time }
    }

    private static func isInstrumentalHint(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("純音樂")
            || lower.contains("纯音乐")
            || lower.contains("instrumental")
            || lower.contains("インストゥルメンタル")
    }
}
