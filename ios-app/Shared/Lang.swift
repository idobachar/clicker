import SwiftUI

/// In-app language choice (Settings), independent of the device language.
/// Strings are written inline as L("עברית", "English") so both versions sit side by side.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, he, en
    var id: String { rawValue }

    /// Shown in the picker; each language names itself so it is readable in either UI.
    var title: String {
        switch self {
        case .system: return L("לפי המכשיר", "Device language")
        case .he: return "עברית"
        case .en: return "English"
        }
    }
}

enum Lang {
    static let key = "appLanguage"

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    static var isEnglish: Bool {
        switch current {
        case .he: return false
        case .en: return true
        case .system: return !(Locale.preferredLanguages.first ?? "he").hasPrefix("he")
        }
    }

    static var direction: LayoutDirection { isEnglish ? .leftToRight : .rightToLeft }
}

/// Picks the Hebrew or English text for the current in-app language.
func L(_ he: String, _ en: String) -> String { Lang.isEnglish ? en : he }
