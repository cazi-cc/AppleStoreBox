import Foundation

enum L10n {
    static var isChinese: Bool {
        if let first = Locale.preferredLanguages.first?.lowercased() {
            return first.hasPrefix("zh")
        }
        return Locale.current.identifier.lowercased().hasPrefix("zh")
    }

    static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }
}
