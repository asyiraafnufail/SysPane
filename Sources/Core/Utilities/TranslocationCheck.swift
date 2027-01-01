import Foundation

public enum TranslocationCheck {
    /// Returns `true` when the given bundle path is inside macOS AppTranslocation quarantine.
    public static func isTranslocated(bundlePath: String = Bundle.main.bundlePath) -> Bool {
        bundlePath.contains("/AppTranslocation/")
    }

    public static var isCurrentAppTranslocated: Bool {
        isTranslocated()
    }
}
