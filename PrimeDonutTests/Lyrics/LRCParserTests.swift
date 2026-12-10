import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct LRCParserTests {
    @Test func parsesStandardAndThreeDigitAndColonMilliseconds() {
        let lrc = """
        [01:02.34]Standard two-digit
        [01:03.345]Three-digit ms
        [01:04:50]Colon separator
        """
        let doc = LRCParser.parse(lrc: lrc)
        #expect(doc.lines.count == 3)
        #expect(abs(doc.lines[0].time - 62.34) < 0.001)
        #expect(abs(doc.lines[1].time - 63.345) < 0.001)
        #expect(abs(doc.lines[2].time - 64.50) < 0.001)
    }

    @Test func expandsMultipleTimestampsOnSingleLineAndSortsChronologically() {
        let lrc = """
        [00:40.00][00:10.00]Chorus line
        [00:25.50]Verse line
        """
        let doc = LRCParser.parse(lrc: lrc)
        #expect(doc.lines.count == 3)
        #expect(doc.lines.map(\.time) == [10.0, 25.5, 40.0])
        #expect(doc.lines[0].text == "Chorus line")
        #expect(doc.lines[2].text == "Chorus line")
    }

    @Test func mergesTranslationLinesByMatchingTimestampTolerance() {
        let lrc = """
        [00:12.00]Hello world
        [00:20.00]Under the stars
        """
        let trans = """
        [00:12.18]你好世界
        [00:20.00]星空之下
        """
        let doc = LRCParser.parse(lrc: lrc, translationLRC: trans)
        #expect(doc.lines.count == 2)
        #expect(doc.lines[0].translation == "你好世界")
        #expect(doc.lines[1].translation == "星空之下")
        #expect(doc.hasTranslation == true)
    }

    @Test func malformedAndInstrumentalInputsNeverCrash() {
        let emptyDoc = LRCParser.parse(lrc: "   \n[invalid]garbage\n")
        #expect(emptyDoc.lines.isEmpty)
        #expect(emptyDoc.isInstrumental == true)

        let instDoc = LRCParser.parse(lrc: "[00:00.00]純音樂，請欣賞")
        #expect(instDoc.isInstrumental == true)
    }

    @Test func activeLineIndexTracksPlaybackTime() {
        let doc = LRCParser.parse(lrc: "[00:05.00]A\n[00:10.00]B\n[00:15.00]C")
        #expect(LRCParser.activeLineIndex(in: doc.lines, at: 2.0) == nil)
        #expect(LRCParser.activeLineIndex(in: doc.lines, at: 5.0) == 0)
        #expect(LRCParser.activeLineIndex(in: doc.lines, at: 12.4) == 1)
        #expect(LRCParser.activeLineIndex(in: doc.lines, at: 20.0) == 2)
    }
}
