import Foundation

public struct MemoryInfo: Equatable, Sendable {
    public let pageSize: UInt64
    public let totalBytes: UInt64
    public let activeBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let inactiveBytes: UInt64
    public let freeBytes: UInt64
    public let usedBytes: UInt64

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    public init(
        pageSize: UInt64,
        totalBytes: UInt64,
        activeBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        inactiveBytes: UInt64,
        freeBytes: UInt64,
        usedBytes: UInt64
    ) {
        self.pageSize = pageSize
        self.totalBytes = totalBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.inactiveBytes = inactiveBytes
        self.freeBytes = freeBytes
        self.usedBytes = usedBytes
    }
}

public struct SwapInfo: Equatable, Sendable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let freeBytes: UInt64
    public let encrypted: Bool

    public init(totalBytes: UInt64, usedBytes: UInt64, freeBytes: UInt64, encrypted: Bool) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.encrypted = encrypted
    }
}

public enum ThermalLevel: String, Equatable, Sendable {
    case nominal
    case fair
    case serious
    case critical
}

public enum SpotlightStatus: Equatable, Sendable {
    case enabled
    case disabled
    case indexing
    case unknown(String)
}

public struct SystemMetricsSnapshot: Equatable, Sendable {
    public let memory: MemoryInfo
    public let swap: SwapInfo
    public let thermal: ThermalLevel
    public let spotlight: SpotlightStatus
    public let architecture: String
    public let osVersion: String
    public let hardwareModel: String

    public init(
        memory: MemoryInfo,
        swap: SwapInfo,
        thermal: ThermalLevel,
        spotlight: SpotlightStatus,
        architecture: String,
        osVersion: String,
        hardwareModel: String
    ) {
        self.memory = memory
        self.swap = swap
        self.thermal = thermal
        self.spotlight = spotlight
        self.architecture = architecture
        self.osVersion = osVersion
        self.hardwareModel = hardwareModel
    }
}

public struct FanReading: Identifiable, Equatable, Sendable {
    public let id: Int
    public let index: Int
    public let rpm: Int

    public init(index: Int, rpm: Int) {
        self.id = index
        self.index = index
        self.rpm = rpm
    }
}

public struct ThermalSensorsInfo: Equatable, Sendable {
    public let cpuTemperatureCelsius: Double?
    public let fans: [FanReading]
    public let isSupported: Bool

    public init(cpuTemperatureCelsius: Double?, fans: [FanReading], isSupported: Bool) {
        self.cpuTemperatureCelsius = cpuTemperatureCelsius
        self.fans = fans
        self.isSupported = isSupported
    }
}
