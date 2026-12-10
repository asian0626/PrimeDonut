import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct LocalizationCoverageTests {
    @MainActor
    @Test func localizationManagerReturnsExactFourLanguageStrings() {
        let suite = "com.personal.primedonut.l10ncov.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let manager = LocalizationManager(defaults: defaults)

        manager.selectedLanguage = .en
        #expect(manager.localized("tab.discover") == "Discover")
        #expect(manager.localized("settings.accounts.youtubeAPIKey") == "YouTube Data API v3 Key")

        manager.selectedLanguage = .zhHant
        #expect(manager.localized("tab.discover") == "發現")

        manager.selectedLanguage = .zhHans
        #expect(manager.localized("tab.discover") == "发现")

        manager.selectedLanguage = .ja
        #expect(manager.localized("tab.discover") == "見つける")
    }

    @Test func allUIKeysUsedInSwiftSourcesExistInAllFourLanguages() throws {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let repoRoot = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let xcstringsURL = repoRoot.appendingPathComponent("PrimeDonut/Resources/Localizable.xcstrings")

        // When the source tree is reachable (Mac / simulator test hosts),
        // run the original scan: every localized("...") key used in the
        // Swift sources must exist in Localizable.xcstrings with a
        // non-empty value in all four languages.
        if FileManager.default.fileExists(atPath: xcstringsURL.path) {
            let data = try Data(contentsOf: xcstringsURL)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try #require(json["strings"] as? [String: [String: Any]])

            let sourceRoot = repoRoot.appendingPathComponent("PrimeDonut")
            let enumerator = try #require(FileManager.default.enumerator(at: sourceRoot, includingPropertiesForKeys: nil))
            let regex = try NSRegularExpression(pattern: #"\blocalized\(\s*"([^"]+)"\s*\)"#)

            var referencedKeys: Set<String> = []
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                let ns = content as NSString
                for match in regex.matches(in: content, range: NSRange(location: 0, length: ns.length)) {
                    referencedKeys.insert(ns.substring(with: match.range(at: 1)))
                }
            }

            let languages = ["en", "zh-Hant", "zh-Hans", "ja"]
            for key in referencedKeys.sorted() {
                let entry = try #require(strings[key], "Missing key in Localizable.xcstrings: \(key)")
                let localizations = try #require(entry["localizations"] as? [String: [String: Any]], "Missing localizations for \(key)")
                for lang in languages {
                    let langObj = try #require(localizations[lang], "Missing \(lang) for \(key)")
                    let stringUnit = try #require(langObj["stringUnit"] as? [String: Any])
                    let val = try #require(stringUnit["value"] as? String)
                    #expect(!val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty value for \(key) in \(lang)")
                }
            }
            return
        }

        // On a real device there is no source tree to scan. Verify the
        // shipped catalog instead: every key in the English table must
        // exist with a non-empty value in the other three languages.
        let english = try #require(L10nCatalog.table(for: .en), "Missing en Localizable.strings")
        #expect(!english.isEmpty)
        let languages: [AppLanguage] = [.zhHant, .zhHans, .ja]
        for language in languages {
            let table = try #require(L10nCatalog.table(for: language), "Missing Localizable.strings for \(language.rawValue)")
            for key in english.keys {
                let value = try #require(table[key], "Missing key \(key) in \(language.rawValue)")
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty value for \(key) in \(language.rawValue)")
            }
        }
    }
}
