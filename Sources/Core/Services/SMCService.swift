import Foundation
import CSmartBridge

public enum SMCService {
    /// Decodes big-endian signed 7.8 fixed-point (`sp78`), used for Intel SMC temperatures.
    public static func decodeSP78(_ b0: UInt8, _ b1: UInt8) -> Double {
        let raw = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
        return Double(raw) / 256.0
    }

    /// Decodes big-endian unsigned 14.2 fixed-point (`fpe2`), used for Intel SMC fan RPM.
    public static func decodeFPE2(_ b0: UInt8, _ b1: UInt8) -> Double {
        let raw = (UInt16(b0) << 8) | UInt16(b1)
        return Double(raw) / 4.0
    }

    /// Decodes little-endian IEEE 754 float (`flt `), used on T2/Apple Silicon SMC keys.
    public static func decodeFloatLE(_ bytes: (UInt8, UInt8, UInt8, UInt8)) -> Double {
        let bits = UInt32(bytes.0)
            | (UInt32(bytes.1) << 8)
            | (UInt32(bytes.2) << 16)
            | (UInt32(bytes.3) << 24)
        return Double(Float(bitPattern: bits))
    }

    /// Reads CPU temperature and fan RPMs in strictly read-only mode via `AppleSMC`.
    public static func readSensors() -> ThermalSensorsInfo {
        let raw = csmart_read_smc_sensors()
        guard raw.isSupported else {
            return ThermalSensorsInfo(cpuTemperatureCelsius: nil, fans: [], isSupported: false)
        }

        let cpuTemp: Double? = raw.hasCPUTemp ? raw.cpuTempCelsius : nil
        var fans: [FanReading] = []
        let count = Int(min(4, max(0, raw.fanCount)))
        if count >= 1 { fans.append(FanReading(index: 0, rpm: Int(raw.fanRPMs.0))) }
        if count >= 2 { fans.append(FanReading(index: 1, rpm: Int(raw.fanRPMs.1))) }
        if count >= 3 { fans.append(FanReading(index: 2, rpm: Int(raw.fanRPMs.2))) }
        if count >= 4 { fans.append(FanReading(index: 3, rpm: Int(raw.fanRPMs.3))) }

        return ThermalSensorsInfo(
            cpuTemperatureCelsius: cpuTemp,
            fans: fans,
            isSupported: true
        )
    }
}
