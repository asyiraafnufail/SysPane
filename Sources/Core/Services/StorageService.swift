import Foundation
import CSmartBridge

public struct DiskutilInfo: Equatable, Sendable {
    public let deviceIdentifier: String?
    public let parentWholeDisk: String?
    public let apfsPhysicalStore: String?
    public let smartStatus: SmartOverallStatus
    public let mediaName: String?

    public init(
        deviceIdentifier: String?,
        parentWholeDisk: String?,
        apfsPhysicalStore: String?,
        smartStatus: SmartOverallStatus,
        mediaName: String?
    ) {
        self.deviceIdentifier = deviceIdentifier
        self.parentWholeDisk = parentWholeDisk
        self.apfsPhysicalStore = apfsPhysicalStore
        self.smartStatus = smartStatus
        self.mediaName = mediaName
    }
}

public enum StorageService {
    public static func parseSmartStatusString(_ value: String?) -> SmartOverallStatus {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else {
            return .unknown
        }
        if trimmed == "verified" {
            return .verified
        }
        if trimmed.contains("fail") {
            return .failing
        }
        if trimmed.contains("not supported") {
            return .notSupported
        }
        return .unknown
    }

    public static func parseDiskutilInfoPlist(_ data: Data) -> DiskutilInfo? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return nil
        }

        let deviceId = dict["DeviceIdentifier"] as? String
        let parentWhole = dict["ParentWholeDisk"] as? String
        let mediaNameRaw = dict["MediaName"] as? String
        let mediaName = (mediaNameRaw?.isEmpty == false) ? mediaNameRaw : nil
        let smartStatus = parseSmartStatusString(dict["SMARTStatus"] as? String)

        var physicalStore: String?
        if let stores = dict["APFSPhysicalStores"] as? [[String: Any]],
           let first = stores.first,
           let storeId = first["APFSPhysicalStore"] as? String,
           !storeId.isEmpty {
            physicalStore = storeId
        }

        return DiskutilInfo(
            deviceIdentifier: deviceId,
            parentWholeDisk: parentWhole,
            apfsPhysicalStore: physicalStore,
            smartStatus: smartStatus,
            mediaName: mediaName
        )
    }

    public static func parseLocalSnapshots(_ output: String) -> [APFSSnapshot] {
        var snapshots: [APFSSnapshot] = []
        let lines = output.split(whereSeparator: \.isNewline)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.lowercased().hasPrefix("snapshots for ") {
                continue
            }
            if line.hasPrefix("com.apple.") {
                let datePart: String?
                if line.hasPrefix("com.apple.TimeMachine.") {
                    let rest = String(line.dropFirst("com.apple.TimeMachine.".count))
                    datePart = rest.components(separatedBy: ".").first
                } else {
                    datePart = nil
                }
                snapshots.append(APFSSnapshot(id: line, name: line, dateString: datePart))
            }
        }
        return snapshots
    }

    public static func parseBootCampVolumes(
        plistData: Data,
        fileManager: FileManager = .default
    ) -> [BootCampVolume] {
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let dict = plist as? [String: Any],
              let disks = dict["AllDisksAndPartitions"] as? [[String: Any]] else {
            return []
        }

        var results: [BootCampVolume] = []
        for disk in disks {
            guard let partitions = disk["Partitions"] as? [[String: Any]] else { continue }
            for part in partitions {
                let content = (part["Content"] as? String) ?? ""
                let lowerContent = content.lowercased()
                let isWindowsCandidate = content == "Microsoft Basic Data"
                    || lowerContent.contains("ntfs")
                    || lowerContent.contains("windows")
                guard isWindowsCandidate else { continue }

                guard let devId = part["DeviceIdentifier"] as? String, !devId.isEmpty else { continue }
                let volName = (part["VolumeName"] as? String) ?? devId
                let sizeBytes = (part["Size"] as? NSNumber)?.int64Value ?? 0
                let mountPointRaw = part["MountPoint"] as? String
                let mountPoint = (mountPointRaw?.isEmpty == false) ? mountPointRaw : nil
                let isMounted = mountPoint != nil

                var availableBytes: Int64?
                if let mp = mountPoint, fileManager.fileExists(atPath: mp) {
                    let url = URL(fileURLWithPath: mp)
                    let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
                    if let avail = values?.volumeAvailableCapacity {
                        availableBytes = Int64(avail)
                    }
                }

                results.append(
                    BootCampVolume(
                        id: devId,
                        deviceIdentifier: devId,
                        volumeName: volName,
                        contentType: content,
                        sizeBytes: sizeBytes,
                        mountPoint: mountPoint,
                        availableBytes: availableBytes,
                        isMounted: isMounted
                    )
                )
            }
        }
        return results
    }

    public static func findSmartCtlExecutable(
        searchPaths: [String]? = nil,
        fileManager: FileManager = .default
    ) -> URL? {
        var candidates: [String] = [
            "/opt/homebrew/bin/smartctl",
            "/usr/local/bin/smartctl"
        ]
        if let custom = searchPaths {
            candidates = custom
        } else if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(String(dir) + "/smartctl")
            }
        }

        for path in candidates {
            if fileManager.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    public static func readAPFSStorage(
        bootDiskIdentifier: String,
        bootDiskMediaName: String?
    ) -> APFSStorageInfo {
        let rootURL = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityForOpportunisticUsageKey
        ]
        let values = try? rootURL.resourceValues(forKeys: keys)
        let volumeName = values?.volumeName ?? "Macintosh HD"
        let total = Int64(values?.volumeTotalCapacity ?? 0)
        let available = Int64(values?.volumeAvailableCapacity ?? 0)
        let important = values?.volumeAvailableCapacityForImportantUsage ?? available
        let opportunistic = values?.volumeAvailableCapacityForOpportunisticUsage ?? available
        let purgeable = max(0, important - available)
        let used = max(0, total - available)

        return APFSStorageInfo(
            volumeName: volumeName,
            mountPoint: "/",
            totalBytes: total,
            availableBytes: available,
            importantAvailableBytes: important,
            opportunisticAvailableBytes: opportunistic,
            purgeableBytes: purgeable,
            usedBytes: used,
            bootDiskIdentifier: bootDiskIdentifier,
            bootDiskMediaName: bootDiskMediaName
        )
    }

    /// Resolves the physical whole disk backing `/`, traversing `APFSPhysicalStores` on APFS volumes.
    public static func resolvePhysicalBootDisk() async -> (wholeDisk: String, smartStatus: SmartOverallStatus, mediaName: String?) {
        guard let rootPlist = await runDiskutilInfoPlist(target: "/"),
              let rootInfo = parseDiskutilInfoPlist(rootPlist) else {
            return ("unknown", .unknown, nil)
        }

        var candidateWholeDisk = rootInfo.parentWholeDisk ?? "unknown"
        var smartStatus = rootInfo.smartStatus
        var mediaName = rootInfo.mediaName

        if let storeId = rootInfo.apfsPhysicalStore {
            if let storePlist = await runDiskutilInfoPlist(target: "/dev/\(storeId)"),
               let storeInfo = parseDiskutilInfoPlist(storePlist) {
                if let physicalParent = storeInfo.parentWholeDisk, !physicalParent.isEmpty {
                    candidateWholeDisk = physicalParent
                }
                if storeInfo.smartStatus != .unknown {
                    smartStatus = storeInfo.smartStatus
                }
                if let storeMedia = storeInfo.mediaName {
                    mediaName = storeMedia
                }
            }
        }

        if candidateWholeDisk != "unknown",
           let wholePlist = await runDiskutilInfoPlist(target: "/dev/\(candidateWholeDisk)"),
           let wholeInfo = parseDiskutilInfoPlist(wholePlist) {
            if wholeInfo.smartStatus != .unknown {
                smartStatus = wholeInfo.smartStatus
            }
            if let wholeMedia = wholeInfo.mediaName {
                mediaName = wholeMedia
            }
        }

        return (candidateWholeDisk, smartStatus, mediaName)
    }

    /// Reads SSD SMART health using the 3-layer fallback: Native NVMe (`CSmartBridge`) -> optional `smartctl` -> OS `diskutil`.
    public static func readSmartHealth(
        wholeDisk: String,
        diskutilStatus: SmartOverallStatus,
        mediaName: String?
    ) async -> SSDHealthReport {
        // Layer 2: Native IOKit NVMeSMARTLib via CSmartBridge (zero dependencies, no sudo).
        let native = csmart_read_nvme_smart()
        let nativeStatusLabel: String
        switch native.status {
        case CSmartStatusSupported:
            nativeStatusLabel = "supported"
            let healthPercent = max(0, 100 - Int(native.percentageUsed))
            let tempC = native.temperatureKelvin > 0 ? (Double(native.temperatureKelvin) - 273.15) : nil
            let writtenTB = native.dataUnitsWrittenHigh == 0
                ? Double(native.dataUnitsWrittenLow) * 512_000.0 / 1_000_000_000_000.0
                : nil
            let readTB = native.dataUnitsReadHigh == 0
                ? Double(native.dataUnitsReadLow) * 512_000.0 / 1_000_000_000_000.0
                : nil
            let hasMediaErrors = native.mediaErrorsLow > 0 || native.mediaErrorsHigh > 0
            let overall: SmartOverallStatus
            if hasMediaErrors || native.criticalWarning != 0 || diskutilStatus == .failing {
                overall = .failing
            } else {
                overall = diskutilStatus == .unknown ? .verified : diskutilStatus
            }

            return SSDHealthReport(
                source: .nativeNVMe,
                overallStatus: overall,
                healthPercent: healthPercent,
                percentageUsed: Int(native.percentageUsed),
                availableSparePercent: Int(native.availableSpare),
                availableSpareThresholdPercent: Int(native.availableSpareThreshold),
                temperatureCelsius: tempC,
                dataUnitsWritten: native.dataUnitsWrittenHigh == 0 ? native.dataUnitsWrittenLow : nil,
                dataWrittenTB: writtenTB,
                dataUnitsRead: native.dataUnitsReadHigh == 0 ? native.dataUnitsReadLow : nil,
                dataReadTB: readTB,
                powerCycles: native.powerCycles,
                powerOnHours: native.powerOnHours,
                unsafeShutdowns: native.unsafeShutdowns,
                mediaErrors: native.mediaErrorsHigh == 0 ? native.mediaErrorsLow : UInt64.max,
                criticalWarning: native.criticalWarning,
                modelName: mediaName,
                nativeBridgeStatus: nativeStatusLabel
            )
        case CSmartStatusPermissionDenied:
            nativeStatusLabel = "permissionDenied"
        case CSmartStatusHeaderMissing:
            nativeStatusLabel = "headerMissing"
        default:
            nativeStatusLabel = "unavailable"
        }

        // Layer 3: Optional smartctl (if user installed smartmontools themselves).
        if wholeDisk != "unknown", let smartctlURL = findSmartCtlExecutable() {
            if let res = try? await ShellRunner.run(
                executable: smartctlURL,
                arguments: ["-a", "-j", "/dev/\(wholeDisk)"],
                timeout: 5.0
            ), !res.timedOut, !res.stdout.isEmpty {
                // smartctl exit code is a bitmask; always attempt JSON decode if stdout contains valid JSON.
                if let parsed = SmartCtlParser.parse(jsonData: res.stdout, fallbackDiskutilStatus: diskutilStatus) {
                    return parsed
                }
            }
        }

        // Layer 1: Native OS diskutil fallback.
        return SSDHealthReport(
            source: diskutilStatus == .unknown ? .unavailable : .diskutil,
            overallStatus: diskutilStatus,
            modelName: mediaName,
            nativeBridgeStatus: nativeStatusLabel
        )
    }

    public static func readLocalSnapshots() async -> [APFSSnapshot] {
        guard let res = try? await ShellRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/tmutil"),
            arguments: ["listlocalsnapshots", "/"],
            timeout: 5.0
        ), !res.timedOut else {
            return []
        }
        return parseLocalSnapshots(res.stdoutString)
    }

    public static func readBootCampVolumes() async -> [BootCampVolume] {
        guard let res = try? await ShellRunner.run(
            executable: URL(fileURLWithPath: "/usr/sbin/diskutil"),
            arguments: ["list", "-plist"],
            timeout: 5.0
        ), res.exitCode == 0 && !res.timedOut else {
            return []
        }
        return parseBootCampVolumes(plistData: res.stdout)
    }

    public static func loadOverview() async -> StorageOverview {
        async let bootTask = resolvePhysicalBootDisk()
        async let snapshotsTask = readLocalSnapshots()
        async let bootCampTask = readBootCampVolumes()

        let boot = await bootTask
        let apfs = readAPFSStorage(bootDiskIdentifier: boot.wholeDisk, bootDiskMediaName: boot.mediaName)
        async let smartTask = readSmartHealth(wholeDisk: boot.wholeDisk, diskutilStatus: boot.smartStatus, mediaName: boot.mediaName)

        let (smart, snapshots, bootCamp) = await (smartTask, snapshotsTask, bootCampTask)
        return StorageOverview(apfs: apfs, smart: smart, snapshots: snapshots, bootCampVolumes: bootCamp)
    }

    private static func runDiskutilInfoPlist(target: String) async -> Data? {
        guard let res = try? await ShellRunner.run(
            executable: URL(fileURLWithPath: "/usr/sbin/diskutil"),
            arguments: ["info", "-plist", target],
            timeout: 5.0
        ), res.exitCode == 0 && !res.timedOut && !res.stdout.isEmpty else {
            return nil
        }
        return res.stdout
    }
}
