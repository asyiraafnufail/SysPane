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
            (L10n.tr("catalog.user_logs", fallback: "User Logs"), "Library/Logs"),
            (L10n.tr("catalog.xcode_derived_data", fallback: "Xcode DerivedData"), "Library/Developer/Xcode/DerivedData"),
            (L10n.tr("catalog.cargo_cache", fallback: "Cargo Registry Cache"), ".cargo/registry/cache"),
            (L10n.tr("catalog.npm_cache", fallback: "npm Cache"), ".npm/_cacache")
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
            (L10n.tr("catalog.safari_cache", fallback: "Safari Cache"), "Library/Caches/com.apple.Safari", "com.apple.Safari", L10n.tr("catalog.note.safari", fallback: "Web pages and media may reload slower once.")),
            (L10n.tr("catalog.chrome_cache", fallback: "Chrome Cache"), "Library/Caches/Google/Chrome", "com.google.Chrome", L10n.tr("catalog.note.browser", fallback: "Cached web assets will be re-downloaded as you browse.")),
            (L10n.tr("catalog.brave_cache", fallback: "Brave Cache"), "Library/Caches/BraveSoftware/Brave-Browser", "com.brave.Browser", L10n.tr("catalog.note.browser", fallback: "Cached web assets will be re-downloaded as you browse.")),
            (L10n.tr("catalog.edge_cache", fallback: "Edge Cache"), "Library/Caches/Microsoft Edge", "com.microsoft.edgemac", L10n.tr("catalog.note.browser", fallback: "Cached web assets will be re-downloaded as you browse.")),
            (L10n.tr("catalog.firefox_cache", fallback: "Firefox Cache"), "Library/Caches/Firefox", "org.mozilla.firefox", L10n.tr("catalog.note.browser", fallback: "Cached web assets will be re-downloaded as you browse.")),
            (L10n.tr("catalog.arc_cache", fallback: "Arc Cache"), "Library/Caches/company.thebrowser.Browser", "company.thebrowser.Browser", L10n.tr("catalog.note.browser", fallback: "Cached web assets will be re-downloaded as you browse."))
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
            (L10n.tr("catalog.pub_cache", fallback: "Dart / Flutter pub-cache"), ".pub-cache", L10n.tr("catalog.note.pub_cache", fallback: "Packages will be downloaded again on the next build.")),
            (L10n.tr("catalog.gradle_caches", fallback: "Gradle Caches"), ".gradle/caches", L10n.tr("catalog.note.gradle", fallback: "Dependencies will be downloaded again on the next Gradle build.")),
            (L10n.tr("catalog.coresimulator_caches", fallback: "CoreSimulator Caches"), "Library/Developer/CoreSimulator/Caches", L10n.tr("catalog.note.coresimulator", fallback: "Simulator runtime caches will rebuild on demand.")),
            (L10n.tr("catalog.homebrew_cache", fallback: "Homebrew Cache"), "Library/Caches/Homebrew", L10n.tr("catalog.note.homebrew", fallback: "Downloaded formulae bottles will be re-fetched if reinstalled.")),
            (L10n.tr("catalog.cocoapods_cache", fallback: "CocoaPods Cache"), "Library/Caches/CocoaPods", L10n.tr("catalog.note.cocoapods", fallback: "Pods will be downloaded again on the next pod install.")),
            (L10n.tr("catalog.yarn_cache", fallback: "Yarn Cache"), "Library/Caches/Yarn", L10n.tr("catalog.note.yarn", fallback: "Packages will be re-downloaded on the next install.")),
            (L10n.tr("catalog.pnpm_cache", fallback: "pnpm Cache"), "Library/Caches/pnpm", L10n.tr("catalog.note.pnpm", fallback: "Packages will be re-downloaded on the next install.")),
            (L10n.tr("catalog.pnpm_store", fallback: "pnpm Store"), "Library/pnpm/store", L10n.tr("catalog.note.pnpm_store", fallback: "Store packages will be re-fetched on the next install.")),
            (L10n.tr("catalog.pip_cache", fallback: "pip Cache"), "Library/Caches/pip", L10n.tr("catalog.note.pip", fallback: "Python wheels will be re-downloaded on the next install.")),
            (L10n.tr("catalog.uv_cache", fallback: "uv Cache"), "Library/Caches/uv", L10n.tr("catalog.note.uv", fallback: "Python packages will be re-downloaded on the next install."))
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
            (L10n.tr("catalog.pioneer_dj", fallback: "Pioneer DJ Library"), "Library/Pioneer", L10n.tr("catalog.note.audio_dj", fallback: "Protected audio/DJ database.")),
            (L10n.tr("catalog.audio_music_apps", fallback: "Logic / Audio Music Apps"), "Music/Audio Music Apps", L10n.tr("catalog.note.daw_presets", fallback: "Protected DAW presets and samples.")),
            (L10n.tr("catalog.fl_studio_projects", fallback: "FL Studio Projects"), "Documents/Image-Line", L10n.tr("catalog.note.daw_projects", fallback: "Protected DAW projects and user data.")),
            (L10n.tr("catalog.fl_studio_support", fallback: "FL Studio Support Data"), "Library/Application Support/Image-Line", L10n.tr("catalog.note.daw_support", fallback: "Protected DAW plugins and support data.")),
            (L10n.tr("catalog.icloud_drive", fallback: "iCloud Drive"), "Library/Mobile Documents", L10n.tr("catalog.note.cloud_sync", fallback: "Protected cloud sync folder.")),
            (L10n.tr("catalog.cloud_storage", fallback: "CloudStorage"), "Library/CloudStorage", L10n.tr("catalog.note.cloud_mount", fallback: "Protected cloud provider mount.")),
            (L10n.tr("catalog.dropbox", fallback: "Dropbox"), "Dropbox", L10n.tr("catalog.note.cloud_sync", fallback: "Protected cloud sync folder.")),
            (L10n.tr("catalog.onedrive", fallback: "OneDrive"), "OneDrive", L10n.tr("catalog.note.cloud_sync", fallback: "Protected cloud sync folder.")),
            (L10n.tr("catalog.google_drive", fallback: "Google Drive"), "Google Drive", L10n.tr("catalog.note.cloud_sync", fallback: "Protected cloud sync folder."))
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
                    impactNote: L10n.tr("catalog.note.cloud_sync", fallback: "Protected cloud sync folder."),
                    status: .protected
                ))
            }
        }

        for bc in bootCampVolumes {
            let path = bc.mountPoint ?? "/dev/\(bc.deviceIdentifier)"
            appendIfUnique(CacheEntry(
                id: "t3:bootcamp:\(bc.deviceIdentifier)",
                name: L10n.fmt("catalog.bootcamp_format", fallback: "Boot Camp (%@)", bc.volumeName),
                path: URL(fileURLWithPath: path),
                tier: .tier3Protected,
                impactNote: L10n.tr("catalog.note.bootcamp", fallback: "Protected Windows partition (read-only)."),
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
                impactNote: L10n.tr("catalog.note.custom_exclusion", fallback: "Custom exclusion configured by user."),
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
