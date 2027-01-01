import Foundation
import Darwin

public typealias TrashHandler = @Sendable (URL) throws -> Void

public enum CacheCleanerService {
    /// Production trash handler using macOS Trash (`FileManager.trashItem`). Never deletes permanently.
    public static let systemTrashHandler: TrashHandler = { url in
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
    }

    /// Scans Tier 1 and Tier 2 cache entries asynchronously (cancellable).
    /// Tier 3 Protected entries are never enumerated to avoid cloud hydration or TCC prompts.
    public static func scan(
        entries: [CacheEntry],
        fileManager: FileManager = .default
    ) async -> [CacheEntry] {
        var updated: [CacheEntry] = []
        updated.reserveCapacity(entries.count)

        for var entry in entries {
            if Task.isCancelled {
                updated.append(entry)
                continue
            }

            if entry.tier == .tier3Protected || entry.status == .protected {
                entry.status = .protected
                updated.append(entry)
                continue
            }

            let directChildren: [URL]
            do {
                directChildren = try fileManager.contentsOfDirectory(
                    at: entry.path,
                    includingPropertiesForKeys: nil,
                    options: []
                )
            } catch let error as NSError {
                if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                    entry.status = .permissionDenied
                } else if error.domain == NSPOSIXErrorDomain && (error.code == EACCES || error.code == EPERM) {
                    entry.status = .permissionDenied
                } else if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                    entry.status = .missing
                }
                entry.sizeBytes = 0
                entry.itemCount = 0
                updated.append(entry)
                continue
            }

            var totalBytes: Int64 = 0
            for child in directChildren {
                if Task.isCancelled { break }
                totalBytes += safeAllocatedSize(of: child, fileManager: fileManager)
            }

            entry.sizeBytes = totalBytes
            entry.itemCount = directChildren.count
            updated.append(entry)
        }

        return updated
    }

    /// Moves direct children of each selected whitelisted cache entry to Trash after validating EVERY child via `SafetyGuards`.
    public static func moveSelectedToTrash(
        entries: [CacheEntry],
        customExclusions: [String] = [],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        auditLog: AuditLogService? = nil,
        trashHandler: TrashHandler = CacheCleanerService.systemTrashHandler,
        fileManager: FileManager = .default
    ) async -> CleanupReport {
        var movedCount = 0
        var movedBytes: Int64 = 0
        var movedPaths: [String] = []
        var skipped: [TrashSkipDetail] = []
        var cancelled = false

        for entry in entries {
            if Task.isCancelled {
                cancelled = true
                break
            }

            if entry.tier == .tier3Protected || entry.status == .protected {
                skipped.append(TrashSkipDetail(
                    id: "protected:\(entry.path.path)",
                    path: entry.path.path,
                    reason: "Protected entry cannot be moved to Trash."
                ))
                continue
            }

            if case .runningApp(let appName) = entry.status {
                skipped.append(TrashSkipDetail(
                    id: "running:\(entry.path.path)",
                    path: entry.path.path,
                    reason: "Locked because \(appName) is currently running."
                ))
                continue
            }

            guard entry.status == .ready else {
                continue
            }

            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(
                    at: entry.path,
                    includingPropertiesForKeys: nil,
                    options: []
                )
            } catch {
                skipped.append(TrashSkipDetail(
                    id: "read:\(entry.path.path)",
                    path: entry.path.path,
                    reason: error.localizedDescription
                ))
                continue
            }

            for childURL in children {
                if Task.isCancelled {
                    cancelled = true
                    break
                }

                let validation = SafetyGuards.validateForTrash(
                    url: childURL,
                    customExclusions: customExclusions,
                    homeDirectory: homeDirectory,
                    fileManager: fileManager
                )

                switch validation {
                case .rejected(let reason):
                    skipped.append(TrashSkipDetail(
                        id: "guard:\(childURL.path)",
                        path: childURL.path,
                        reason: reason.description
                    ))
                case .allowed:
                    let itemBytes = safeAllocatedSize(of: childURL, fileManager: fileManager)
                    do {
                        try trashHandler(childURL)
                        movedCount += 1
                        movedBytes += itemBytes
                        movedPaths.append(childURL.path)
                    } catch {
                        skipped.append(TrashSkipDetail(
                            id: "trash:\(childURL.path)",
                            path: childURL.path,
                            reason: error.localizedDescription
                        ))
                    }
                }
            }

            if cancelled { break }
        }

        let report = CleanupReport(
            timestamp: Date(),
            movedCount: movedCount,
            movedBytes: movedBytes,
            movedPaths: movedPaths,
            skipped: skipped,
            cancelled: cancelled
        )

        if let auditLog = auditLog {
            try? auditLog.record(report)
        }

        return report
    }

    private static func safeAllocatedSize(of url: URL, fileManager: FileManager) -> Int64 {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return 0 }

        // Skip symlinks and dataless placeholders immediately.
        if (st.st_mode & S_IFMT) == S_IFLNK { return 0 }
        if (st.st_flags & UInt32(SF_DATALESS)) != 0 { return 0 }

        let keys: [URLResourceKey] = [
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .isRegularFileKey,
            .isUbiquitousItemKey,
            .isSymbolicLinkKey
        ]

        if (st.st_mode & S_IFMT) == S_IFREG {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isUbiquitousItem == true { return 0 }
            let size = values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? Int(st.st_size)
            return Int64(max(0, size))
        }

        guard (st.st_mode & S_IFMT) == S_IFDIR,
              let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: keys,
                options: []
              ) else {
            return 0
        }

        var sum: Int64 = 0
        for case let itemURL as URL in enumerator {
            if Task.isCancelled { break }
            var itemStat = stat()
            guard lstat(itemURL.path, &itemStat) == 0 else { continue }
            if (itemStat.st_mode & S_IFMT) == S_IFLNK {
                enumerator.skipDescendants()
                continue
            }
            if (itemStat.st_flags & UInt32(SF_DATALESS)) != 0 {
                continue
            }
            let values = try? itemURL.resourceValues(forKeys: Set(keys))
            if values?.isUbiquitousItem == true { continue }
            if values?.isRegularFile == true {
                let size = values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? Int(itemStat.st_size)
                sum += Int64(max(0, size))
            }
        }
        return sum
    }
}
