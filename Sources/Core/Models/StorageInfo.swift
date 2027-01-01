import Foundation

public struct APFSStorageInfo: Equatable, Sendable {
    public let volumeName: String
    public let mountPoint: String
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let importantAvailableBytes: Int64
    public let opportunisticAvailableBytes: Int64
    public let purgeableBytes: Int64
    public let usedBytes: Int64
    public let bootDiskIdentifier: String
    public let bootDiskMediaName: String?

    public init(
        volumeName: String,
        mountPoint: String,
        totalBytes: Int64,
        availableBytes: Int64,
        importantAvailableBytes: Int64,
        opportunisticAvailableBytes: Int64,
        purgeableBytes: Int64,
        usedBytes: Int64,
        bootDiskIdentifier: String,
        bootDiskMediaName: String?
    ) {
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.importantAvailableBytes = importantAvailableBytes
        self.opportunisticAvailableBytes = opportunisticAvailableBytes
        self.purgeableBytes = purgeableBytes
        self.usedBytes = usedBytes
        self.bootDiskIdentifier = bootDiskIdentifier
        self.bootDiskMediaName = bootDiskMediaName
    }
}

public enum SmartDataSource: String, Equatable, Sendable {
    case nativeNVMe
    case smartctl
    case diskutil
    case unavailable
}

public enum SmartOverallStatus: String, Equatable, Sendable {
    case verified
    case failing
    case notSupported
    case unknown
}

public struct SSDHealthReport: Equatable, Sendable {
    public let source: SmartDataSource
    public let overallStatus: SmartOverallStatus
    public let healthPercent: Int?
    public let percentageUsed: Int?
    public let availableSparePercent: Int?
    public let availableSpareThresholdPercent: Int?
    public let temperatureCelsius: Double?
    public let dataUnitsWritten: UInt64?
    public let dataWrittenTB: Double?
    public let dataUnitsRead: UInt64?
    public let dataReadTB: Double?
    public let powerCycles: UInt64?
    public let powerOnHours: UInt64?
    public let unsafeShutdowns: UInt64?
    public let mediaErrors: UInt64?
    public let criticalWarning: UInt8?
    public let modelName: String?
    public let nativeBridgeStatus: String?

    public init(
        source: SmartDataSource,
        overallStatus: SmartOverallStatus,
        healthPercent: Int? = nil,
        percentageUsed: Int? = nil,
        availableSparePercent: Int? = nil,
        availableSpareThresholdPercent: Int? = nil,
        temperatureCelsius: Double? = nil,
        dataUnitsWritten: UInt64? = nil,
        dataWrittenTB: Double? = nil,
        dataUnitsRead: UInt64? = nil,
        dataReadTB: Double? = nil,
        powerCycles: UInt64? = nil,
        powerOnHours: UInt64? = nil,
        unsafeShutdowns: UInt64? = nil,
        mediaErrors: UInt64? = nil,
        criticalWarning: UInt8? = nil,
        modelName: String? = nil,
        nativeBridgeStatus: String? = nil
    ) {
        self.source = source
        self.overallStatus = overallStatus
        self.healthPercent = healthPercent
        self.percentageUsed = percentageUsed
        self.availableSparePercent = availableSparePercent
        self.availableSpareThresholdPercent = availableSpareThresholdPercent
        self.temperatureCelsius = temperatureCelsius
        self.dataUnitsWritten = dataUnitsWritten
        self.dataWrittenTB = dataWrittenTB
        self.dataUnitsRead = dataUnitsRead
        self.dataReadTB = dataReadTB
        self.powerCycles = powerCycles
        self.powerOnHours = powerOnHours
        self.unsafeShutdowns = unsafeShutdowns
        self.mediaErrors = mediaErrors
        self.criticalWarning = criticalWarning
        self.modelName = modelName
        self.nativeBridgeStatus = nativeBridgeStatus
    }
}

public struct APFSSnapshot: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let dateString: String?

    public init(id: String, name: String, dateString: String?) {
        self.id = id
        self.name = name
        self.dateString = dateString
    }
}

public struct BootCampVolume: Identifiable, Equatable, Sendable {
    public let id: String
    public let deviceIdentifier: String
    public let volumeName: String
    public let contentType: String
    public let sizeBytes: Int64
    public let mountPoint: String?
    public let availableBytes: Int64?
    public let isMounted: Bool

    public init(
        id: String,
        deviceIdentifier: String,
        volumeName: String,
        contentType: String,
        sizeBytes: Int64,
        mountPoint: String?,
        availableBytes: Int64?,
        isMounted: Bool
    ) {
        self.id = id
        self.deviceIdentifier = deviceIdentifier
        self.volumeName = volumeName
        self.contentType = contentType
        self.sizeBytes = sizeBytes
        self.mountPoint = mountPoint
        self.availableBytes = availableBytes
        self.isMounted = isMounted
    }
}

public struct StorageOverview: Equatable, Sendable {
    public let apfs: APFSStorageInfo
    public let smart: SSDHealthReport
    public let snapshots: [APFSSnapshot]
    public let bootCampVolumes: [BootCampVolume]

    public init(
        apfs: APFSStorageInfo,
        smart: SSDHealthReport,
        snapshots: [APFSSnapshot],
        bootCampVolumes: [BootCampVolume]
    ) {
        self.apfs = apfs
        self.smart = smart
        self.snapshots = snapshots
        self.bootCampVolumes = bootCampVolumes
    }
}
