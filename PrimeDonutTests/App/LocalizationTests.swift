import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

/// Reads the *compiled* localization tables (Localizable.strings inside
/// each .lproj) from the app bundle.
///
/// The localization tests originally parsed Localizable.xcstrings (and
/// scanned Swift sources) through #filePath, which only works when the
/// test host can see the Mac's filesystem. On a real device neither the
/// source tree nor the .xcstrings file exists, so those tests failed
/// with NSCocoaErrorDomain 260. The compiled tables are what actually
/// ships, and reading them directly (bypassing Bundle's fallback chain)
/// means a missing translation cannot be masked by a fallback language.
enum L10nCatalog {
    static func table(for language: AppLanguage) -> [String: String]? {
        let code = language.rawValue
        let candidates = [code, code.replacingOccurrences(of: "-", with: "_")]
        for candidate in candidates {
            guard let path = AppBundle.resources.path(forResource: candidate, ofType: "lproj"),
                  let bundle = Bundle(path: path),
                  let url = bundle.url(forResource: "Localizable", withExtension: "strings"),
                  let data = try? Data(contentsOf: url),
                  let table = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: String]
            else { continue }
            return table
        }
        return nil
    }
}

struct LocalizationTests {
    @Test func xcstringsContainsAllFourLanguagesForCoreKeys() throws {
        let requiredKeys = [
            "tab.discover",
            "tab.search",
            "tab.library",
            "tab.profile",
            "player.sourceSwitcher.title",
            "player.preferPrimaryEngine",
            "lyrics.style.tiltX",
            "theme.preset.amberGold",
            "platform.appleMusic",
            "platform.spotify",
            "platform.youtubeMusic",
            "platform.netease",
            "settings.language.title",
            "settings.backup.export",
            "error.engine.youtubeRestricted"
        ]
        let languages: [AppLanguage] = [.en, .zhHant, .zhHans, .ja]

        for language in languages {
            let table = try #require(L10nCatalog.table(for: language), "Missing Localizable.strings for \(language.rawValue)")
            for key in requiredKeys {
                let value = try #require(table[key], "Missing key \(key) in \(language.rawValue)")
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty value for \(key) in \(language.rawValue)")
            }
        }
    }

    @MainActor
    @Test func localizationManagerResolvesEffectiveLocaleAndSwitchesLanguage() {
        let suiteName = "com.personal.primedonut.l10n.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let manager = LocalizationManager(defaults: defaults)
        manager.selectedLanguage = .zhHant
        #expect(manager.effectiveLocale.identifier.hasPrefix("zh-Hant") || manager.effectiveLocale.identifier == "zh_Hant")
        #expect(!manager.localized("tab.discover").isEmpty)

        manager.selectedLanguage = .ja
        #expect(manager.effectiveLocale.identifier.hasPrefix("ja"))
    }
}
