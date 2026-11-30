import Foundation

enum L10n {
    /// Resolves whether Chinese should be displayed:
    /// 1. Explicit `APPLESTOREBOX_LANG` env override (`zh` / `en`) for CLI users and tests.
    /// 2. For `.app` GUI bundles, `Bundle.main.preferredLocalizations` (respects macOS
    ///    System Settings -> Language & Region AND per-app language overrides).
    /// 3. Fallback to `Locale.preferredLanguages` (respects macOS `AppleLanguages` even
    ///    when Terminal sets `LANG=C.UTF-8`).
    static var isChinese: Bool {
        if let env = ProcessInfo.processInfo.environment["APPLESTOREBOX_LANG"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
           !env.isEmpty {
            if env.hasPrefix("zh") { return true }
            if env.hasPrefix("en") { return false }
        }

        if Bundle.main.bundlePath.hasSuffix(".app"),
           let preferred = Bundle.main.preferredLocalizations.first?.lowercased() {
            return preferred.hasPrefix("zh")
        }

        if let first = Locale.preferredLanguages.first?.lowercased() {
            return first.hasPrefix("zh")
        }
        return Locale.current.identifier.lowercased().hasPrefix("zh")
    }

    /// Short canonical language code (`"zh"` or `"en"`) passed to privileged helpers.
    static var languageCode: String {
        isChinese ? "zh" : "en"
    }

    static var locale: Locale {
        Locale(identifier: isChinese ? "zh-Hans" : "en")
    }

    static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }
}
