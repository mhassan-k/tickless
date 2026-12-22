import AppKit
import SwiftUI
import TicklessCore

/// Light or dark, or the one macOS is using.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return L("System")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }

    /// Nothing set means the app follows macOS, including its automatic change in the evening.
    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

extension LanguageChoice {
    private static let key = "AppleLanguages"

    /// Each language is named in itself, so it can be found by someone who cannot read the other.
    var label: String {
        switch self {
        case .system: return L("System")
        case .english: return "English"
        case .arabic: return "العربية"
        }
    }

    /// The language set for Tickless alone, here or under Language & Region in System Settings.
    static var saved: LanguageChoice {
        let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        return LanguageChoice(appLanguages: own?[key] as? [String])
    }

    func save() {
        if let language {
            UserDefaults.standard.set([language.rawValue], forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
    }
}

extension Language {
    /// The best match for what is set for Tickless, or else for macOS as a whole.
    static var preferred: Language {
        best(for: UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages)
    }

    /// The language macOS drew the menus in, settled when the app started.
    static let atLaunch = Language(rawValue: Bundle.main.preferredLocalizations.first ?? "") ?? .english

    var direction: LayoutDirection { isRightToLeft ? .rightToLeft : .leftToRight }

    /// Tells AppKit which side windows, scroll bars and native controls start from. On its own it
    /// goes by the language of the whole Mac, not the one set for Tickless. It asks once, as the
    /// app starts, and these settings last only as long as the app runs.
    func setWindowDirection() {
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleTextDirection"] = isRightToLeft
        arguments["NSForceRightToLeftWritingDirection"] = isRightToLeft
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}

extension L10n {
    /// Segmented controls keep the direction the app started in, so after a change of language
    /// their choices are turned round until Tickless opens again.
    @MainActor
    static func inSegmentOrder<Choice>(_ choices: [Choice]) -> [Choice] {
        let mirrored = NSApp.userInterfaceLayoutDirection == .rightToLeft
        return language.isRightToLeft == mirrored ? choices : choices.reversed()
    }
}

/// Shows a window's content in the language picked in Settings, and builds it again when that changes.
struct InChosenLanguage<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .id(model.language)
            .environment(\.locale, L10n.locale)
            .environment(\.layoutDirection, model.language.direction)
    }
}
