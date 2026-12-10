import Foundation
import Observation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case zhHant = "zh-Hant"
    case zhHans = "zh-Hans"
    case en
    case ja

    public var id: String { rawValue }
}

@Observable
@MainActor
public final class LocalizationManager {
    private static let storageKey = "PrimeDonut.SelectedLanguage"
    private let defaults: UserDefaults

    public var selectedLanguage: AppLanguage {
        didSet {
            defaults.set(selectedLanguage.rawValue, forKey: Self.storageKey)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.storageKey),
           let parsed = AppLanguage(rawValue: raw) {
            self.selectedLanguage = parsed
        } else {
            self.selectedLanguage = .system
        }
    }

    public var effectiveLocale: Locale {
        switch selectedLanguage {
        case .system:
            return Locale.autoupdatingCurrent
        case .zhHant:
            return Locale(identifier: "zh-Hant")
        case .zhHans:
            return Locale(identifier: "zh-Hans")
        case .en:
            return Locale(identifier: "en")
        case .ja:
            return Locale(identifier: "ja")
        }
    }

    public func localized(_ key: String) -> String {
        let bundle = resolvedBundle()
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    private func resolvedBundle() -> Bundle {
        let resourceBundle = AppBundle.resources
        if selectedLanguage == .system {
            return resourceBundle
        }
        let code = selectedLanguage.rawValue
        let candidates = [code, code.replacingOccurrences(of: "-", with: "_")]
        for candidate in candidates {
            if let path = resourceBundle.path(forResource: candidate, ofType: "lproj"),
               let localizedBundle = Bundle(path: path) {
                return localizedBundle
            }
        }
        return resourceBundle
    }
}
