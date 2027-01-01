import Foundation

public enum L10n {
    /// Looks up a localized string via `Bundle.main` (never `Bundle.module`) for `.app` compatibility.
    public static func tr(_ key: String, bundle: Bundle = .main, fallback: String? = nil) -> String {
        bundle.localizedString(forKey: key, value: fallback ?? key, table: nil)
    }

    /// Looks up and formats a localized string with an explicit array of arguments.
    public static func tr(_ key: String, bundle: Bundle = .main, fallback: String? = nil, arguments: [CVarArg]) -> String {
        let format = tr(key, bundle: bundle, fallback: fallback)
        return String(format: format, arguments: arguments)
    }

    /// Convenience variadic formatter with fallback.
    public static func fmt(_ key: String, fallback: String, _ args: CVarArg...) -> String {
        let format = tr(key, fallback: fallback)
        return String(format: format, arguments: args)
    }
}
