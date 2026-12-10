import Foundation

public struct LyricWordToken: Identifiable, Hashable, Sendable {
    public var id: String { "\(startTime):\(text)" }
    public var startTime: TimeInterval
    public var duration: TimeInterval
    public var text: String

    public init(startTime: TimeInterval, duration: TimeInterval, text: String) {
        self.startTime = startTime
        self.duration = duration
        self.text = text
    }
}

public struct LyricLine: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var time: TimeInterval
    public var text: String
    public var translation: String?
    public var wordTokens: [LyricWordToken]

    public init(
        id: UUID = UUID(),
        time: TimeInterval,
        text: String,
        translation: String? = nil,
        wordTokens: [LyricWordToken] = []
    ) {
        self.id = id
        self.time = time
        self.text = text
        self.translation = translation
        self.wordTokens = wordTokens
    }
}

public struct LyricsDocument: Hashable, Sendable {
    public var lines: [LyricLine]
    public var isInstrumental: Bool
    public var sourceLabel: String

    public init(
        lines: [LyricLine] = [],
        isInstrumental: Bool = false,
        sourceLabel: String = ""
    ) {
        self.lines = lines
        self.isInstrumental = isInstrumental
        self.sourceLabel = sourceLabel
    }

    public var hasTranslation: Bool {
        lines.contains { $0.translation != nil && !($0.translation?.isEmpty ?? true) }
    }
}
