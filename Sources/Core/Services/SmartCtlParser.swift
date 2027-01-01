import Foundation

public enum SmartCtlParser {
    private struct SmartCtlOutput: Decodable {
        let model_name: String?
        let smart_status: SmartStatusField?
        let nvme_smart_health_information_log: NVMeSmartLog?
        let temperature: TemperatureField?
        let power_on_time: PowerOnTimeField?
        let power_cycle_count: UInt64?
    }

    private struct SmartStatusField: Decodable {
        let passed: Bool?
    }

    private struct TemperatureField: Decodable {
        let current: Double?
    }

    private struct PowerOnTimeField: Decodable {
        let hours: UInt64?
    }

    private struct NVMeSmartLog: Decodable {
        let critical_warning: UInt8?
        let temperature: Double?
        let available_spare: Int?
        let available_spare_threshold: Int?
        let percentage_used: Int?
        let data_units_read: UInt64?
        let data_units_written: UInt64?
        let power_cycles: UInt64?
        let power_on_hours: UInt64?
        let unsafe_shutdowns: UInt64?
        let media_errors: UInt64?
    }

    /// Defensively parses `smartctl -a -j` JSON output where every field is optional.
    /// Returns `nil` when JSON is malformed or contains neither `smart_status` nor NVMe log fields.
    public static func parse(
        jsonData: Data,
        fallbackDiskutilStatus: SmartOverallStatus = .unknown
    ) -> SSDHealthReport? {
        guard let decoded = try? JSONDecoder().decode(SmartCtlOutput.self, from: jsonData) else {
            return nil
        }
        guard decoded.smart_status != nil || decoded.nvme_smart_health_information_log != nil else {
            return nil
        }

        let nvme = decoded.nvme_smart_health_information_log
        let percentageUsed = nvme?.percentage_used
        let healthPercent = percentageUsed.map { max(0, 100 - $0) }

        let dataUnitsWritten = nvme?.data_units_written
        let dataWrittenTB = dataUnitsWritten.map { Double($0) * 512_000.0 / 1_000_000_000_000.0 }

        let dataUnitsRead = nvme?.data_units_read
        let dataReadTB = dataUnitsRead.map { Double($0) * 512_000.0 / 1_000_000_000_000.0 }

        let mediaErrors = nvme?.media_errors
        let criticalWarning = nvme?.critical_warning

        let overallStatus: SmartOverallStatus
        if (mediaErrors ?? 0) > 0 || decoded.smart_status?.passed == false || (criticalWarning ?? 0) != 0 {
            overallStatus = .failing
        } else if decoded.smart_status?.passed == true {
            overallStatus = .verified
        } else {
            overallStatus = fallbackDiskutilStatus
        }

        let temperatureC = nvme?.temperature ?? decoded.temperature?.current
        let powerOnHours = nvme?.power_on_hours ?? decoded.power_on_time?.hours
        let powerCycles = nvme?.power_cycles ?? decoded.power_cycle_count

        return SSDHealthReport(
            source: .smartctl,
            overallStatus: overallStatus,
            healthPercent: healthPercent,
            percentageUsed: percentageUsed,
            availableSparePercent: nvme?.available_spare,
            availableSpareThresholdPercent: nvme?.available_spare_threshold,
            temperatureCelsius: temperatureC,
            dataUnitsWritten: dataUnitsWritten,
            dataWrittenTB: dataWrittenTB,
            dataUnitsRead: dataUnitsRead,
            dataReadTB: dataReadTB,
            powerCycles: powerCycles,
            powerOnHours: powerOnHours,
            unsafeShutdowns: nvme?.unsafe_shutdowns,
            mediaErrors: mediaErrors,
            criticalWarning: criticalWarning,
            modelName: decoded.model_name,
            nativeBridgeStatus: nil
        )
    }
}
