import Foundation
import Darwin

public enum SafetyRejectionReason: Equatable, Sendable, CustomStringConvertible {
    case invalidFileURL
    case emptyPath
    case outsideHomeDirectory(path: String)
    case isHomeDirectoryItself
    case symlinkEscapesHome(linkPath: String, targetPath: String)
    case systemOrVolumePath(path: String)
    case protectedPath(path: String)
    case customExclusion(path: String)
    case cloudPlaceholder(path: String)
    case datalessItem(path: String)

    public var description: String {
        switch self {
        case .invalidFileURL:
            return L10n.tr("safety.reject.invalid_url", fallback: "Target is not a valid local file URL.")
        case .emptyPath:
            return L10n.tr("safety.reject.empty_path", fallback: "Target path is empty.")
        case .outsideHomeDirectory(let path):
            return "\(L10n.tr("safety.reject.outside_home", fallback: "Target path is outside your home directory.")) (\(path))"
        case .isHomeDirectoryItself:
            return L10n.tr("safety.reject.is_home_directory", fallback: "Home directory itself cannot be moved to Trash.")
        case .symlinkEscapesHome(let linkPath, let targetPath):
            return "\(L10n.tr("safety.reject.symlink_escape", fallback: "Symlink resolves outside your home directory or into a protected location.")) (\(linkPath) -> \(targetPath))"
        case .systemOrVolumePath(let path):
            return "\(L10n.tr("safety.reject.system_path", fallback: "System and external volume paths are permanently protected.")) (\(path))"
        case .protectedPath(let path):
            return "\(L10n.tr("safety.reject.protected_path", fallback: "Cloud, audio/DAW, and Boot Camp paths are permanently protected.")) (\(path))"
        case .customExclusion(let path):
            return "\(L10n.tr("safety.reject.custom_exclusion", fallback: "Path is excluded by your Custom Exclusions list.")) (\(path))"
        case .cloudPlaceholder(let path):
            return "\(L10n.tr("safety.reject.cloud_placeholder", fallback: "Cloud placeholder or dataless item cannot be moved to Trash.")) (\(path))"
        case .datalessItem(let path):
            return "\(L10n.tr("safety.reject.cloud_placeholder", fallback: "Cloud placeholder or dataless item cannot be moved to Trash.")) (\(path))"
        }
    }
}

public enum SafetyValidationResult: Equatable, Sendable {
    case allowed(resolvedURL: URL)
    case rejected(SafetyRejectionReason)
}

public enum SafetyGuards {
    private static let blockedAbsolutePrefixes: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/Library",
        "/private",
        "/Volumes",
        "/Applications",
        "/dev",
        "/etc",
        "/var",
        "/cores",
        "/opt"
    ]

    private static let blockedHomeRelativePrefixes: [String] = [
        "Library/Mobile Documents",
        "Library/CloudStorage",
        "Library/Pioneer",
        "Music/Audio Music Apps",
        "Documents/Image-Line",
        "Library/Application Support/Image-Line",
        "Dropbox",
        "OneDrive",
        "Google Drive"
    ]

    private static let blockedHomeTopLevelPrefixes: [String] = [
        "onedrive",
        "google drive",
        "dropbox"
    ]

    public static func isAllowedForTrash(
        url: URL,
        customExclusions: [String] = [],
        preNormalizedExclusions: Bool = false,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> Bool {
        if case .allowed = validateForTrash(
            url: url,
            customExclusions: customExclusions,
            preNormalizedExclusions: preNormalizedExclusions,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        ) {
            return true
        }
        return false
    }

    public static func validateForTrash(
        url: URL,
        customExclusions: [String] = [],
        preNormalizedExclusions: Bool = false,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> SafetyValidationResult {
        guard url.isFileURL else {
            return .rejected(.invalidFileURL)
        }

        let rawPath = url.path
        guard !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .rejected(.emptyPath)
        }

        let originalStandardized = url.standardizedFileURL
        let originalPath = stripTrailingSlash(originalStandardized.path)

        let canonicalHomeURL = homeDirectory.resolvingSymlinksInPath().standardizedFileURL
        let canonicalHomePath = stripTrailingSlash(canonicalHomeURL.path)
        let rawHomePath = stripTrailingSlash(homeDirectory.standardizedFileURL.path)

        // Strict trailing-slash prefix prevents /Users/alice matching /Users/alice2.
        let canonicalHomePrefix = canonicalHomePath + "/"
        let rawHomePrefix = rawHomePath + "/"

        let originalInsideHome = hasPathPrefix(originalPath, homePrefix: canonicalHomePrefix)
            || hasPathPrefix(originalPath, homePrefix: rawHomePrefix)

        // Resolve symlinks explicitly (including broken symlinks via destinationOfSymbolicLink).
        let isSymlink = isSymbolicLink(atPath: originalPath)
        var effectiveResolvedURL = originalStandardized.resolvingSymlinksInPath().standardizedFileURL
        if isSymlink, let rawTarget = try? fileManager.destinationOfSymbolicLink(atPath: originalPath) {
            let targetURL: URL
            if rawTarget.hasPrefix("/") {
                targetURL = URL(fileURLWithPath: rawTarget)
            } else {
                targetURL = originalStandardized.deletingLastPathComponent().appendingPathComponent(rawTarget)
            }
            effectiveResolvedURL = targetURL.resolvingSymlinksInPath().standardizedFileURL
        }

        let resolvedPath = stripTrailingSlash(effectiveResolvedURL.path)

        // Reject home directory itself before prefix checks.
        if pathsEqualCaseInsensitive(originalPath, canonicalHomePath)
            || pathsEqualCaseInsensitive(resolvedPath, canonicalHomePath)
            || pathsEqualCaseInsensitive(originalPath, rawHomePath)
            || pathsEqualCaseInsensitive(resolvedPath, rawHomePath) {
            return .rejected(.isHomeDirectoryItself)
        }

        // Enforce $HOME/ boundary strictly with trailing slash.
        let resolvedInsideHome = hasPathPrefix(resolvedPath, homePrefix: canonicalHomePrefix)
        guard resolvedInsideHome else {
            if isSymlink && originalInsideHome {
                return .rejected(.symlinkEscapesHome(linkPath: originalPath, targetPath: resolvedPath))
            }
            if isSystemOrVolumePath(resolvedPath) {
                return .rejected(.systemOrVolumePath(path: resolvedPath))
            }
            if isSystemOrVolumePath(originalPath) {
                return .rejected(.systemOrVolumePath(path: originalPath))
            }
            return .rejected(.outsideHomeDirectory(path: resolvedPath))
        }

        guard originalInsideHome else {
            if isSystemOrVolumePath(originalPath) {
                return .rejected(.systemOrVolumePath(path: originalPath))
            }
            return .rejected(.outsideHomeDirectory(path: originalPath))
        }

        // Check if symlink explicitly points to a system/volume prefix even when canonical home is inside /var/folders (tests).
        if isSymlink, let rawTarget = try? fileManager.destinationOfSymbolicLink(atPath: originalPath) {
            let absTarget = rawTarget.hasPrefix("/")
                ? URL(fileURLWithPath: rawTarget).standardizedFileURL.path
                : originalStandardized.deletingLastPathComponent().appendingPathComponent(rawTarget).standardizedFileURL.path
            if isSystemOrVolumePath(absTarget) && !hasPathPrefix(absTarget, homePrefix: canonicalHomePrefix) {
                return .rejected(.symlinkEscapesHome(linkPath: originalPath, targetPath: absTarget))
            }
        }

        // Check protected home-relative directories on both original and resolved paths.
        if isProtectedHomePath(resolvedPath, homePath: canonicalHomePath)
            || isProtectedHomePath(originalPath, homePath: rawHomePath)
            || isProtectedHomePath(originalPath, homePath: canonicalHomePath) {
            return .rejected(.protectedPath(path: resolvedPath))
        }

        // Check user Custom Exclusions.
        let normalizedExclusions = preNormalizedExclusions
            ? customExclusions.filter { !$0.isEmpty }
            : customExclusions.map { ExclusionStore.normalizePath($0) }.filter { !$0.isEmpty }
        for exclusion in normalizedExclusions {
            let cleanExclusion = stripTrailingSlash(exclusion)
            if isEqualOrInside(resolvedPath, directory: cleanExclusion)
                || isEqualOrInside(originalPath, directory: cleanExclusion) {
                return .rejected(.customExclusion(path: resolvedPath))
            }
        }

        // Check ubiquitous/cloud placeholder and SF_DATALESS flag if item exists on disk.
        var st = stat()
        if lstat(originalPath, &st) == 0 {
            if (st.st_flags & UInt32(SF_DATALESS)) != 0 {
                return .rejected(.datalessItem(path: originalPath))
            }
            if let values = try? originalStandardized.resourceValues(forKeys: [.isUbiquitousItemKey]),
               values.isUbiquitousItem == true {
                return .rejected(.cloudPlaceholder(path: originalPath))
            }
        }

        if resolvedPath != originalPath && lstat(resolvedPath, &st) == 0 {
            if (st.st_flags & UInt32(SF_DATALESS)) != 0 {
                return .rejected(.datalessItem(path: resolvedPath))
            }
            if let values = try? effectiveResolvedURL.resourceValues(forKeys: [.isUbiquitousItemKey]),
               values.isUbiquitousItem == true {
                return .rejected(.cloudPlaceholder(path: resolvedPath))
            }
        }

        return .allowed(resolvedURL: effectiveResolvedURL)
    }

    private static func isSymbolicLink(atPath path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    private static func isSystemOrVolumePath(_ path: String) -> Bool {
        let clean = stripTrailingSlash(path)
        return blockedAbsolutePrefixes.contains { prefix in
            isEqualOrInside(clean, directory: prefix)
        }
    }

    private static func isProtectedHomePath(_ path: String, homePath: String) -> Bool {
        let cleanHome = stripTrailingSlash(homePath)
        let cleanPath = stripTrailingSlash(path)

        for relative in blockedHomeRelativePrefixes {
            let full = cleanHome + "/" + relative
            if isEqualOrInside(cleanPath, directory: full) {
                return true
            }
        }

        // Also block renamed/variant top-level cloud sync folders (e.g. ~/OneDrive - Personal).
        let homePrefix = cleanHome + "/"
        if cleanPath.lowercased().hasPrefix(homePrefix.lowercased()) {
            let suffix = String(cleanPath.dropFirst(homePrefix.count))
            if let firstComponent = suffix.split(separator: "/").first?.lowercased() {
                for prefix in blockedHomeTopLevelPrefixes {
                    if firstComponent == prefix
                        || firstComponent.hasPrefix(prefix + " ")
                        || firstComponent.hasPrefix(prefix + "-")
                        || firstComponent.hasPrefix(prefix + "_") {
                        return true
                    }
                }
            }
        }

        return false
    }

    private static func hasPathPrefix(_ path: String, homePrefix: String) -> Bool {
        let cleanPrefix = homePrefix.hasSuffix("/") ? homePrefix : (homePrefix + "/")
        return path.lowercased().hasPrefix(cleanPrefix.lowercased())
    }

    private static func isEqualOrInside(_ path: String, directory: String) -> Bool {
        let p = stripTrailingSlash(path).lowercased()
        let d = stripTrailingSlash(directory).lowercased()
        return p == d || p.hasPrefix(d + "/")
    }

    private static func pathsEqualCaseInsensitive(_ lhs: String, _ rhs: String) -> Bool {
        stripTrailingSlash(lhs).caseInsensitiveCompare(stripTrailingSlash(rhs)) == .orderedSame
    }

    private static func stripTrailingSlash(_ path: String) -> String {
        if path.count > 1 && path.hasSuffix("/") {
            return String(path.dropLast(path.reversed().prefix(while: { $0 == "/" }).count))
        }
        return path
    }
}
