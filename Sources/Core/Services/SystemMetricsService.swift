import Foundation
import Darwin

public enum SystemMetricsService {
    /// Reads VM memory usage dynamically using `host_page_size` (4096 B Intel, 16384 B Apple Silicon).
    public static func readMemoryInfo() -> MemoryInfo {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let pageSizeBytes = UInt64(pageSize)

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let kr = withUnsafeMutablePointer(to: &vmStats) { statsPtr in
            statsPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        let totalBytes = ProcessInfo.processInfo.physicalMemory
        guard kr == KERN_SUCCESS else {
            return MemoryInfo(
                pageSize: pageSizeBytes,
                totalBytes: totalBytes,
                activeBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                inactiveBytes: 0,
                freeBytes: 0,
                usedBytes: 0
            )
        }

        let activeBytes = UInt64(vmStats.active_count) * pageSizeBytes
        let wiredBytes = UInt64(vmStats.wire_count) * pageSizeBytes
        let compressedBytes = UInt64(vmStats.compressor_page_count) * pageSizeBytes
        let inactiveBytes = UInt64(vmStats.inactive_count) * pageSizeBytes
        let freeBytes = UInt64(vmStats.free_count) * pageSizeBytes
        let usedBytes = activeBytes + wiredBytes + compressedBytes

        return MemoryInfo(
            pageSize: pageSizeBytes,
            totalBytes: totalBytes,
            activeBytes: activeBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            inactiveBytes: inactiveBytes,
            freeBytes: freeBytes,
            usedBytes: usedBytes
        )
    }

    /// Reads swap statistics via `sysctlbyname("vm.swapusage", ...)`.
    public static func readSwapInfo() -> SwapInfo {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let result = sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        guard result == 0 else {
            return SwapInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0, encrypted: false)
        }
        return SwapInfo(
            totalBytes: swap.xsu_total,
            usedBytes: swap.xsu_used,
            freeBytes: swap.xsu_avail,
            encrypted: swap.xsu_encrypted != 0
        )
    }

    public static func readThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            return .nominal
        case .fair:
            return .fair
        case .serious:
            return .serious
        case .critical:
            return .critical
        @unknown default:
            return .nominal
        }
    }

    public static func parseSpotlightStatus(_ output: String) -> SpotlightStatus {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.contains("indexing enabled") {
            return .enabled
        }
        if lower.contains("indexing disabled") || lower.contains("indexing and searching disabled") {
            return .disabled
        }
        if lower.contains("indexing") {
            return .indexing
        }
        return .unknown(trimmed)
    }

    public static func readSpotlightStatus() async -> SpotlightStatus {
        do {
            let result = try await ShellRunner.run(
                executable: URL(fileURLWithPath: "/usr/bin/mdutil"),
                arguments: ["-s", "/"],
                timeout: 5.0
            )
            guard !result.timedOut else {
                return .unknown("Timed out")
            }
            return parseSpotlightStatus(result.stdoutString)
        } catch {
            return .unknown(error.localizedDescription)
        }
    }

    public static func readHardwareModel() -> String {
        var size: size_t = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else {
            return "Unknown"
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else {
            return "Unknown"
        }
        return String(cString: buffer)
    }

    public static var cpuArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static var osVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    public static func readSnapshot() async -> SystemMetricsSnapshot {
        let spotlight = await readSpotlightStatus()
        return SystemMetricsSnapshot(
            memory: readMemoryInfo(),
            swap: readSwapInfo(),
            thermal: readThermalLevel(),
            spotlight: spotlight,
            architecture: cpuArchitecture,
            osVersion: osVersionString,
            hardwareModel: readHardwareModel()
        )
    }
}
