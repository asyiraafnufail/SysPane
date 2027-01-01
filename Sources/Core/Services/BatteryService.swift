import Foundation
import IOKit

public enum BatteryService {
    /// Normalizes a raw `AppleSmartBattery` snapshot into a `BatteryInfo` value.
    public static func normalize(_ raw: BatteryRawSnapshot) -> BatteryInfo {
        let healthPercent: Double?
        if raw.designCapacityMah > 0 {
            healthPercent = max(0.0, Double(raw.maxCapacityMah) / Double(raw.designCapacityMah) * 100.0)
        } else {
            healthPercent = nil
        }

        let chargePercent: Double?
        if raw.maxCapacityMah > 0 {
            let pct = Double(raw.currentCapacityMah) / Double(raw.maxCapacityMah) * 100.0
            chargePercent = min(100.0, max(0.0, pct))
        } else {
            chargePercent = nil
        }

        let powerWatts = Double(raw.instantAmperageMA.magnitude) * Double(max(0, raw.voltageMV)) / 1_000_000.0

        let timeEstimate: Int?
        if let minutes = raw.timeRemainingMinutes, minutes > 0 && minutes != 65535 {
            timeEstimate = minutes
        } else {
            timeEstimate = nil
        }

        // AppleSmartBattery.Temperature is deci-Kelvin (0.1 K) per AppleSmartBatteryManager (kBTemperatureCmd).
        let temperatureCelsius: Double?
        if let rawTemp = raw.rawTemperatureDeciKelvin, rawTemp > 0 {
            let celsius = Double(rawTemp) / 10.0 - 273.15
            temperatureCelsius = (-20.0...100.0).contains(celsius) ? celsius : nil
        } else {
            temperatureCelsius = nil
        }

        let chargingState: BatteryChargingState
        if raw.isCharging {
            chargingState = .charging
        } else if raw.fullyCharged && raw.externalConnected {
            chargingState = .full
        } else if raw.externalConnected {
            chargingState = .acConnected
        } else if !raw.externalConnected || raw.instantAmperageMA < 0 {
            chargingState = .discharging
        } else {
            chargingState = .unknown
        }

        return BatteryInfo(
            healthPercent: healthPercent,
            chargePercent: chargePercent,
            currentCapacityMah: raw.currentCapacityMah,
            maxCapacityMah: raw.maxCapacityMah,
            designCapacityMah: raw.designCapacityMah,
            cycleCount: raw.cycleCount,
            chargingState: chargingState,
            voltageMV: raw.voltageMV,
            amperageMA: raw.instantAmperageMA,
            powerWatts: powerWatts,
            adapterWatts: raw.adapterWatts,
            adapterName: raw.adapterName,
            timeEstimateMinutes: timeEstimate,
            temperatureCelsius: temperatureCelsius
        )
    }

    /// Reads the internal battery via IOKit `AppleSmartBattery`.
    /// Returns `nil` safely on desktop Macs without an internal battery.
    public static func readCurrentBattery() -> BatteryInfo? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return nil
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return nil
        }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0)
        guard kr == KERN_SUCCESS, let props = propertiesRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let currentCap = intValue(props["AppleRawCurrentCapacity"])
            ?? intValue(props["CurrentCapacity"])
            ?? 0
        let maxCap = intValue(props["AppleRawMaxCapacity"])
            ?? intValue(props["NominalChargeCapacity"])
            ?? intValue(props["MaxCapacity"])
            ?? 0
        let designCap = intValue(props["DesignCapacity"]) ?? 0
        let cycleCount = intValue(props["CycleCount"]) ?? 0
        let voltageMV = intValue(props["Voltage"]) ?? 0

        // Cast via NSNumber.int64Value so negative discharging currents never overflow UInt64.
        let amperageMA = int64Value(props["InstantAmperage"])
            ?? int64Value(props["Amperage"])
            ?? 0

        let isCharging = (props["IsCharging"] as? Bool) ?? false
        let externalConnected = (props["ExternalConnected"] as? Bool) ?? false
        let fullyCharged = (props["FullyCharged"] as? Bool) ?? false

        let rawTemp = intValue(props["Temperature"])

        let timeEstimate: Int?
        if isCharging {
            timeEstimate = intValue(props["AvgTimeToFull"]) ?? intValue(props["TimeRemaining"])
        } else if !externalConnected {
            timeEstimate = intValue(props["AvgTimeToEmpty"]) ?? intValue(props["TimeRemaining"])
        } else {
            timeEstimate = intValue(props["TimeRemaining"])
        }

        var adapterWatts: Int?
        var adapterName: String?
        if let rawList = props["AppleRawAdapterDetails"] as? [[String: Any]],
           let chosen = rawList.first(where: { (intValue($0["Watts"]) ?? 0) > 0 }) ?? rawList.first {
            adapterWatts = intValue(chosen["Watts"])
            adapterName = chosen["Name"] as? String
        } else if let details = props["AdapterDetails"] as? [String: Any] {
            adapterWatts = intValue(details["Watts"])
            adapterName = details["Name"] as? String
        }

        let snapshot = BatteryRawSnapshot(
            currentCapacityMah: currentCap,
            maxCapacityMah: maxCap,
            designCapacityMah: designCap,
            cycleCount: cycleCount,
            voltageMV: voltageMV,
            instantAmperageMA: amperageMA,
            isCharging: isCharging,
            externalConnected: externalConnected,
            fullyCharged: fullyCharged,
            adapterWatts: adapterWatts,
            adapterName: adapterName,
            timeRemainingMinutes: timeEstimate,
            rawTemperatureDeciKelvin: rawTemp
        )
        return normalize(snapshot)
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let num = any as? NSNumber {
            return num.intValue
        }
        return nil
    }

    private static func int64Value(_ any: Any?) -> Int64? {
        if let num = any as? NSNumber {
            return num.int64Value
        }
        return nil
    }
}
