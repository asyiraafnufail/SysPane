import Foundation

public enum BatteryChargingState: String, Equatable, Sendable {
    case charging
    case discharging
    case acConnected
    case full
    case unknown
}

public struct BatteryRawSnapshot: Equatable, Sendable {
    public let currentCapacityMah: Int
    public let maxCapacityMah: Int
    public let designCapacityMah: Int
    public let cycleCount: Int
    public let voltageMV: Int
    public let instantAmperageMA: Int64
    public let isCharging: Bool
    public let externalConnected: Bool
    public let fullyCharged: Bool
    public let adapterWatts: Int?
    public let adapterName: String?
    public let timeRemainingMinutes: Int?
    public let rawTemperatureDeciKelvin: Int?

    public init(
        currentCapacityMah: Int,
        maxCapacityMah: Int,
        designCapacityMah: Int,
        cycleCount: Int,
        voltageMV: Int,
        instantAmperageMA: Int64,
        isCharging: Bool,
        externalConnected: Bool,
        fullyCharged: Bool,
        adapterWatts: Int? = nil,
        adapterName: String? = nil,
        timeRemainingMinutes: Int? = nil,
        rawTemperatureDeciKelvin: Int? = nil
    ) {
        self.currentCapacityMah = currentCapacityMah
        self.maxCapacityMah = maxCapacityMah
        self.designCapacityMah = designCapacityMah
        self.cycleCount = cycleCount
        self.voltageMV = voltageMV
        self.instantAmperageMA = instantAmperageMA
        self.isCharging = isCharging
        self.externalConnected = externalConnected
        self.fullyCharged = fullyCharged
        self.adapterWatts = adapterWatts
        self.adapterName = adapterName
        self.timeRemainingMinutes = timeRemainingMinutes
        self.rawTemperatureDeciKelvin = rawTemperatureDeciKelvin
    }
}

public struct BatteryInfo: Equatable, Sendable {
    public let healthPercent: Double?
    public let chargePercent: Double?
    public let currentCapacityMah: Int
    public let maxCapacityMah: Int
    public let designCapacityMah: Int
    public let cycleCount: Int
    public let chargingState: BatteryChargingState
    public let voltageMV: Int
    public let amperageMA: Int64
    public let powerWatts: Double
    public let adapterWatts: Int?
    public let adapterName: String?
    public let timeEstimateMinutes: Int?
    public let temperatureCelsius: Double?

    public init(
        healthPercent: Double?,
        chargePercent: Double?,
        currentCapacityMah: Int,
        maxCapacityMah: Int,
        designCapacityMah: Int,
        cycleCount: Int,
        chargingState: BatteryChargingState,
        voltageMV: Int,
        amperageMA: Int64,
        powerWatts: Double,
        adapterWatts: Int?,
        adapterName: String?,
        timeEstimateMinutes: Int?,
        temperatureCelsius: Double?
    ) {
        self.healthPercent = healthPercent
        self.chargePercent = chargePercent
        self.currentCapacityMah = currentCapacityMah
        self.maxCapacityMah = maxCapacityMah
        self.designCapacityMah = designCapacityMah
        self.cycleCount = cycleCount
        self.chargingState = chargingState
        self.voltageMV = voltageMV
        self.amperageMA = amperageMA
        self.powerWatts = powerWatts
        self.adapterWatts = adapterWatts
        self.adapterName = adapterName
        self.timeEstimateMinutes = timeEstimateMinutes
        self.temperatureCelsius = temperatureCelsius
    }
}
