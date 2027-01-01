import Foundation
import AppKit

public enum CacheCatalog {
    private static let excludedFromTier1AppDiscovery: Set<String> = [
        "com.apple.safari",
        "google",
        "bravesoftware",
        "microsoft edge",
        "firefox",
        "company.thebrowser.browser",
        "homebrew",
        "cocoapods",
        "yarn",
        "pnpm",
        "pip",
        "uv",
        "com.apple.bird",
        "cloudkit"
    ]

    private static let blockedCloudPrefixes = ["onedrive", "google drive", "dropbox"]

    public static func currentRunningApps() -> [RunningAppIdentity] {
        NSWorkspace.shared.runningApplications.map { app in
            RunningAppIdentity(
                bundleIdentifier: app.bundleIdentifier,
                localizedName: app.localizedName
            )
        }
    }

    public static func discover(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customExclusions: [String] = [],
        runningApps: [RunningAppIdentity]? = nil,
        bootCampVolumes: [BootCampVolume] = [],
        fileManager: FileManager = .default
    ) -> [CacheEntry] {
        let activeApps = runningApps ?? currentRunningApps()
        let normalizedExclusions = customExclusions
            .map { ExclusionStore.normalizePath($0) }
            .filter { !$0.isEmpty }

        var entries: [CacheEntry] = []
        var seenIDs = Set<String>()

        func appendIfUnique(_ entry: CacheEntry) {
            if seenIDs.insert(entry.id).inserted {
                entries.append(entry)
            }
        }

        func isExcluded(_ url: URL) -> Bool {
            let candidate = url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
            return normalizedExclusions.contains { raw in
                let exc = raw.lowercased()
                return candidate == exc || candidate.hasPrefix(exc + "/")
            }
        }

        // MARK: Tier 1 — Safe
        let tier1Static: [(name: String, relPath: String)] = [
            ("User Logs", "Library/Logs"),
            ("Xcode DerivedData", "Library/Developer/Xcode/DerivedData"),
            ("Cargo Registry Cache", ".cargo/registry/cache"),
            ("npm Cache", ".npm/_cacache")
        ]

        for item in tier1Static {
            let url = homeDirectory.appendingPathComponent(item.relPath, isDirectory: true)
            guard directoryExists(url, fileManager: fileManager), !isExcluded(url) else { continue }
            appendIfUnique(CacheEntry(
                id: "t1:\(url.path)",
                name: item.name,
                path: url,
                tier: .tier1Safe,
                impactNote: nil,
                status: .ready
            ))
        }

        // Auto-discover ~/Library/Caches subfolders (excluding Tier 2 browser/dev roots)
        let cachesRoot = homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true)
        if let children = try? fileManager.contentsOfDirectory(
            at: cachesRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) {
            let sortedChildren = children.sorted {
                $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
            }
            for child in sortedChildren {
                let name = child.lastPathComponent
                let lower = name.lowercased()
                if excludedFromTier1AppDiscovery.contains(lower) { continue }
                guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true,
                      values.isSymbolicLink != true,
                      !isExcluded(child) else {
                    continue
                }

                let status: CacheItemStatus
                if let matched = matchRunningApp(identifierOrName: name, in: activeApps) {
                    status = .runningApp(appName: matched)
                } else {
                    status = .ready
                }

                appendIfUnique(CacheEntry(
                    id: "t1:\(child.path)",
                    name: name,
                    path: child,
                    tier: .tier1Safe,
                    impactNote: nil,
                    status: status,
                    isAppCacheSubfolder: true
                ))
            }
        }

        // MARK: Tier 2 — Re-downloadable
        let tier2Browsers: [(name: String, relPath: String, bundleID: String, note: String)] = [
            ("Safari Cache", "Library/Caches/com.apple.Safari", "com.apple.Safari", "Web pages and media may reload slower once."),
            ("Chrome Cache", "Library/Caches/Google/Chrome", "com.google.Chrome", "Cached web assets will be re-downloaded as you browse."),
            ("Brave Cache", "Library/Caches/BraveSoftware/Brave-Browser", "com.brave.Browser", "Cached web assets will be re-downloaded as you browse."),
            ("Edge Cache", "Library/Caches/Microsoft Edge", "com.microsoft.edgemac", "Cached web assets will be re-downloaded as you browse."),
            ("Firefox Cache", "Library/Caches/Firefox", "org.mozilla.firefox", "Cached web assets will be re-downloaded as you browse."),
            ("Arc Cache", "Library/Caches/company.thebrowser.Browser", "company.thebrowser.Browser", "Cached web assets will be re-downloaded as you browse.")
        ]

        for browser in tier2Browsers {
            let url = homeDirectory.appendingPathComponent(browser.relPath, isDirectory: true)
            guard directoryExists(url, fileManager: fileManager), !isExcluded(url) else { continue }
            let status: CacheItemStatus
            if let matched = matchRunningApp(identifierOrName: browser.bundleID, in: activeApps) {
                status = .runningApp(appName: matched)
            } else {
                status = .ready
            }
            appendIfUnique(CacheEntry(
                id: "t2:\(url.path)",
                name: browser.name,
                path: url,
                tier: .tier2Redownloadable,
                impactNote: browser.note,
                status: status
            ))
        }

        let tier2Dev: [(name: String, relPath: String, note: String)] = [
            ("Dart / Flutter pub-cache", ".pub-cache", "Packages will be downloaded again on the next build."),
            ("Gradle Caches", ".gradle/caches", "Dependencies will be downloaded again on the next Gradle build."),
            ("CoreSimulator Caches", "Library/Developer/CoreSimulator/Caches", "Simulator runtime caches will rebuild on demand."),
            ("Homebrew Cache", "Library/Caches/Homebrew", "Downloaded formulae bottles will be re-fetched if reinstalled."),
            ("CocoaPods Cache", "Library/Caches/CocoaPods", "Pods will be downloaded again on the next pod install."),
            ("Yarn Cache", "Library/Caches/Yarn", "Packages will be re-downloaded on the next install."),
            ("pnpm Cache", "Library/Caches/pnpm", "Packages will be re-downloaded on the next install."),
            ("pnpm Store", "Library/pnpm/store", "Store packages will be re-fetched on the next install."),
            ("pip Cache", "Library/Caches/pip", "Python wheels will be re-downloaded on the next install."),
            ("uv Cache", "Library/Caches/uv", "Python packages will be re-downloaded on the next install.")
        ]

        for dev in tier2Dev {
            let url = homeDirectory.appendingPathComponent(dev.relPath, isDirectory: true)
            guard directoryExists(url, fileManager: fileManager), !isExcluded(url) else { continue }
            appendIfUnique(CacheEntry(
                id: "t2:\(url.path)",
                name: dev.name,
                path: url,
                tier: .tier2Redownloadable,
                impactNote: dev.note,
                status: .ready
            ))
        }

        // MARK: Tier 3 — Protected (read-only)
        let tier3Defaults: [(name: String, relPath: String, note: String)] = [
            ("Pioneer DJ Library", "Library/Pioneer", "Protected audio/DJ database."),
            ("Logic / Audio Music Apps", "Music/Audio Music Apps", "Protected DAW presets and samples."),
            ("FL Studio Projects", "Documents/Image-Line", "Protected DAW projects and user data."),
            ("FL Studio Support Data", "Library/Application Support/Image-Line", "Protected DAW plugins and support data."),
            ("iCloud Drive", "Library/Mobile Documents", "Protected cloud sync folder."),
            ("CloudStorage", "Library/CloudStorage", "Protected cloud provider mount."),
            ("Dropbox", "Dropbox", "Protected cloud sync folder."),
            ("OneDrive", "OneDrive", "Protected cloud sync folder."),
            ("Google Drive", "Google Drive", "Protected cloud sync folder.")
        ]

        for item in tier3Defaults {
            let url = homeDirectory.appendingPathComponent(item.relPath, isDirectory: true)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            appendIfUnique(CacheEntry(
                id: "t3:\(url.path)",
                name: item.name,
                path: url,
                tier: .tier3Protected,
                impactNote: item.note,
                status: .protected
            ))
        }

        // Top-level cloud sync variants (e.g. ~/OneDrive - Personal)
        if let homeChildren = try? fileManager.contentsOfDirectory(
            at: homeDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in homeChildren {
                let name = child.lastPathComponent
                let lower = name.lowercased()
                let isCloudVariant = blockedCloudPrefixes.contains { prefix in
                    lower.hasPrefix(prefix + " ") || lower.hasPrefix(prefix + "-") || lower.hasPrefix(prefix + "_")
                }
                guard isCloudVariant else { continue }
                appendIfUnique(CacheEntry(
                    id: "t3:\(child.path)",
                    name: name,
                    path: child,
                    tier: .tier3Protected,
                    impactNote: "Protected cloud sync folder.",
                    status: .protected
                ))
            }
        }

        for bc in bootCampVolumes {
            let path = bc.mountPoint ?? "/dev/\(bc.deviceIdentifier)"
            appendIfUnique(CacheEntry(
                id: "t3:bootcamp:\(bc.deviceIdentifier)",
                name: "Boot Camp (\(bc.volumeName))",
                path: URL(fileURLWithPath: path),
                tier: .tier3Protected,
                impactNote: "Protected Windows partition (read-only).",
                status: .protected
            ))
        }

        for custom in normalizedExclusions {
            let url = URL(fileURLWithPath: custom)
            appendIfUnique(CacheEntry(
                id: "t3:custom:\(custom.lowercased())",
                name: url.lastPathComponent.isEmpty ? custom : url.lastPathComponent,
                path: url,
                tier: .tier3Protected,
                impactNote: "Custom exclusion configured by user.",
                status: .protected
            ))
        }

        return entries
    }

    private static func matchRunningApp(identifierOrName: String, in runningApps: [RunningAppIdentity]) -> String? {
        let target = identifierOrName.lowercased()
        for app in runningApps {
            if let bid = app.bundleIdentifier, bid.lowercased() == target {
                return app.localizedName ?? bid
            }
            if let name = app.localizedName, name.lowercased() == target {
                return name
            }
        }
        return nil
    }

    private static func directoryExists(_ url: URL, fileManager: FileManager) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
