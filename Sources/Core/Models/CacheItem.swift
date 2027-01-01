import Foundation

public enum CacheTier: String, CaseIterable, Equatable, Sendable, Codable {
    case tier1Safe
    case tier2Redownloadable
    case tier3Protected
}

public enum CacheItemStatus: Equatable, Sendable {
    case ready
    case runningApp(appName: String)
    case protected
    case permissionDenied
    case missing
}

public struct RunningAppIdentity: Equatable, Sendable {
    public let bundleIdentifier: String?
    public let localizedName: String?

    public init(bundleIdentifier: String?, localizedName: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
    }
}

public struct CacheEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let path: URL
    public let tier: CacheTier
    public let impactNote: String?
    public var status: CacheItemStatus
    public var sizeBytes: Int64
    public var itemCount: Int
    public let isAppCacheSubfolder: Bool

    public var isSelectable: Bool {
        tier != .tier3Protected && status == .ready && itemCount > 0
    }

    public init(
        id: String,
        name: String,
        path: URL,
        tier: CacheTier,
        impactNote: String? = nil,
        status: CacheItemStatus = .ready,
        sizeBytes: Int64 = 0,
        itemCount: Int = 0,
        isAppCacheSubfolder: Bool = false
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.tier = tier
        self.impactNote = impactNote
        self.status = status
        self.sizeBytes = sizeBytes
        self.itemCount = itemCount
        self.isAppCacheSubfolder = isAppCacheSubfolder
    }
}

public struct TrashSkipDetail: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let path: String
    public let reason: String

    public init(id: String, path: String, reason: String) {
        self.id = id
        self.path = path
        self.reason = reason
    }
}

public struct CleanupReport: Equatable, Sendable {
    public let timestamp: Date
    public let movedCount: Int
    public let movedBytes: Int64
    public let movedPaths: [String]
    public let skipped: [TrashSkipDetail]
    public let cancelled: Bool

    public init(
        timestamp: Date = Date(),
        movedCount: Int,
        movedBytes: Int64,
        movedPaths: [String],
        skipped: [TrashSkipDetail],
        cancelled: Bool = false
    ) {
        self.timestamp = timestamp
        self.movedCount = movedCount
        self.movedBytes = movedBytes
        self.movedPaths = movedPaths
        self.skipped = skipped
        self.cancelled = cancelled
    }
}
