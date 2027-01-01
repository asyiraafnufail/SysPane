import Foundation
import Darwin

public struct LargeFileItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let sizeBytes: Int64
    public let lastModified: Date?
    public let lastAccessed: Date?

    public init(
        id: String,
        url: URL,
        name: String,
        sizeBytes: Int64,
        lastModified: Date?,
        lastAccessed: Date?
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.sizeBytes = sizeBytes
        self.lastModified = lastModified
        self.lastAccessed = lastAccessed
    }
}

public enum LargeFileFilterPreset: String, CaseIterable, Identifiable, Equatable, Sendable {
    case over100MB
    case over500MB
    case over1GB
    case old6Months

    public var id: String { rawValue }

    public var minimumBytes: Int64 {
        switch self {
        case .over100MB: return 100_000_000
        case .over500MB: return 500_000_000
        case .over1GB: return 1_000_000_000
        case .old6Months: return 10_000_000
        }
    }

    public var title: String {
        switch self {
        case .over100MB: return L10n.tr("storage.preset_100mb", fallback: "> 100 MB")
        case .over500MB: return L10n.tr("storage.preset_500mb", fallback: "> 500 MB")
        case .over1GB: return L10n.tr("storage.preset_1gb", fallback: "> 1 GB")
        case .old6Months: return L10n.tr("storage.preset_old_6m", fallback: "Older than 6 mo")
        }
    }
}

public enum LargeFileFinderService {
    /// Scans a user-chosen folder read-only for large or old regular files, skipping symlinks, cloud placeholders, dataless files, and protected paths.
    public static func scan(
        directory: URL,
        preset: LargeFileFilterPreset,
        customExclusions: [String] = [],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        maxResults: Int = 50,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [LargeFileItem] {
        let normalizedExclusions = customExclusions
            .map { ExclusionStore.normalizePath($0) }
            .filter { !$0.isEmpty }

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isUbiquitousItemKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .contentAccessDateKey
        ]
        let keySet = Set(keys)

        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        let cutoffDate = Calendar.current.date(byAdding: .month, value: -6, to: now) ?? now.addingTimeInterval(-180 * 86400)
        var matches: [LargeFileItem] = []

        for case let itemURL as URL in enumerator {
            if Task.isCancelled { break }
            guard let values = try? itemURL.resourceValues(forKeys: keySet) else { continue }

            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isUbiquitousItem == true {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }

            if values.isDirectory == true {
                // Skip protected or excluded directories without descending into them.
                if !SafetyGuards.isAllowedForTrash(
                    url: itemURL,
                    customExclusions: normalizedExclusions,
                    preNormalizedExclusions: true,
                    homeDirectory: homeDirectory,
                    fileManager: fileManager
                ) {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard values.isRegularFile == true else { continue }

            let rawSize = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
            let sizeBytes = Int64(max(0, rawSize))
            guard sizeBytes >= preset.minimumBytes else { continue }

            let modified = values.contentModificationDate
            let accessed = values.contentAccessDate
            if preset == .old6Months {
                let referenceDate = accessed ?? modified
                guard let ref = referenceDate, ref < cutoffDate else { continue }
            }

            var st = stat()
            if lstat(itemURL.path, &st) == 0, (st.st_flags & UInt32(SF_DATALESS)) != 0 {
                continue
            }

            guard SafetyGuards.isAllowedForTrash(
                url: itemURL,
                customExclusions: normalizedExclusions,
                preNormalizedExclusions: true,
                homeDirectory: homeDirectory,
                fileManager: fileManager
            ) else {
                continue
            }

            matches.append(
                LargeFileItem(
                    id: itemURL.path,
                    url: itemURL,
                    name: itemURL.lastPathComponent,
                    sizeBytes: sizeBytes,
                    lastModified: modified,
                    lastAccessed: accessed
                )
            )
        }

        matches.sort { $0.sizeBytes > $1.sizeBytes }
        if matches.count > maxResults {
            return Array(matches.prefix(maxResults))
        }
        return matches
    }

    /// Safely moves a single discovered file to Trash after `SafetyGuards` validation and records it in `AuditLogService`.
    public static func moveToTrash(
        item: LargeFileItem,
        customExclusions: [String] = [],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        auditLog: AuditLogService? = nil,
        trashHandler: TrashHandler = CacheCleanerService.systemTrashHandler,
        fileManager: FileManager = .default
    ) -> CleanupReport {
        let validation = SafetyGuards.validateForTrash(
            url: item.url,
            customExclusions: customExclusions,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        )

        let report: CleanupReport
        switch validation {
        case .rejected(let reason):
            report = CleanupReport(
                movedCount: 0,
                movedBytes: 0,
                movedPaths: [],
                skipped: [TrashSkipDetail(id: item.url.path, path: item.url.path, reason: reason.description)]
            )
        case .allowed:
            do {
                try trashHandler(item.url)
                report = CleanupReport(
                    movedCount: 1,
                    movedBytes: item.sizeBytes,
                    movedPaths: [item.url.path],
                    skipped: []
                )
            } catch {
                report = CleanupReport(
                    movedCount: 0,
                    movedBytes: 0,
                    movedPaths: [],
                    skipped: [TrashSkipDetail(id: item.url.path, path: item.url.path, reason: error.localizedDescription)]
                )
            }
        }

        try? auditLog?.record(report)
        return report
    }
}
