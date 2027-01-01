import Foundation
import SysPaneCore

private var passed = 0
private var failed = 0

private func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if condition {
        passed += 1
        print("[PASS] \(name)")
    } else {
        failed += 1
        let suffix = detail.isEmpty ? "" : " — \(detail)"
        print("[FAIL] \(name)\(suffix)")
    }
}

private final class AsyncBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<T, Error>?

    func set(_ value: Result<T, Error>) {
        lock.lock()
        result = value
        lock.unlock()
    }

    func get() throws -> T {
        lock.lock()
        let value = result!
        lock.unlock()
        return try value.get()
    }
}

private func runAsync<T>(_ block: @escaping @Sendable () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    let box = AsyncBox<T>()
    Task {
        do {
            box.set(.success(try await block()))
        } catch {
            box.set(.failure(error))
        }
        semaphore.signal()
    }
    semaphore.wait()
    return try box.get()
}

let fm = FileManager.default
let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("SysPaneCoreSelfCheck-\(UUID().uuidString)", isDirectory: true)
let fakeHome = tempRoot.appendingPathComponent("home_alice", isDirectory: true)
let prefixTrapHome = tempRoot.appendingPathComponent("home_alice2", isDirectory: true)
let outsideDir = tempRoot.appendingPathComponent("outside", isDirectory: true)

defer {
    try? fm.removeItem(at: tempRoot)
}

do {
    try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Logs"), withIntermediateDirectories: true)
    try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Caches/com.example.app"), withIntermediateDirectories: true)
    try fm.createDirectory(at: fakeHome.appendingPathComponent(".npm/_cacache"), withIntermediateDirectories: true)
    try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Pioneer"), withIntermediateDirectories: true)
    try fm.createDirectory(at: prefixTrapHome.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
    try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)

    // 1. Hard-blocked system & volume paths
    let hardBlocked = [
        "/System",
        "/System/Library/CoreServices",
        "/SYSTEM/Library",
        "/usr",
        "/usr/local/bin/foo",
        "/bin",
        "/sbin",
        "/Library",
        "/private",
        "/Volumes/BOOTCAMP",
        "/Volumes/BOOTCAMP/Windows/System32",
        fakeHome.appendingPathComponent("Library/Pioneer").path,
        fakeHome.appendingPathComponent("Library/Pioneer/rekordbox.db").path,
        fakeHome.appendingPathComponent("Music/Audio Music Apps").path,
        fakeHome.appendingPathComponent("Documents/Image-Line").path,
        fakeHome.appendingPathComponent("Library/Application Support/Image-Line").path,
        fakeHome.appendingPathComponent("Library/Mobile Documents").path,
        fakeHome.appendingPathComponent("Library/CloudStorage").path,
        fakeHome.appendingPathComponent("Dropbox").path,
        fakeHome.appendingPathComponent("OneDrive").path,
        fakeHome.appendingPathComponent("OneDrive - Personal/file.txt").path,
        fakeHome.appendingPathComponent("Google Drive").path
    ]

    for path in hardBlocked {
        let result = SafetyGuards.validateForTrash(
            url: URL(fileURLWithPath: path),
            homeDirectory: fakeHome,
            fileManager: fm
        )
        let rejected: Bool
        if case .rejected = result { rejected = true } else { rejected = false }
        check("Reject blocked path: \(path)", rejected, "\(result)")
    }

    // 2. Prefix trap (/Users/alice2 vs /Users/alice) & home dir itself
    let trapURL = prefixTrapHome.appendingPathComponent("Library/Caches/item.tmp")
    check(
        "Reject prefix trap (home_alice2 vs home_alice)",
        !SafetyGuards.isAllowedForTrash(url: trapURL, homeDirectory: fakeHome, fileManager: fm)
    )
    check(
        "Reject synthetic /Users/alice2 against /Users/alice",
        !SafetyGuards.isAllowedForTrash(
            url: URL(fileURLWithPath: "/Users/alice2/Library/Caches/foo"),
            homeDirectory: URL(fileURLWithPath: "/Users/alice"),
            fileManager: fm
        )
    )
    check(
        "Reject home directory itself",
        SafetyGuards.validateForTrash(url: fakeHome, homeDirectory: fakeHome, fileManager: fm)
            == .rejected(.isHomeDirectoryItself)
    )

    // 3. Symlink escapes
    let outsideFile = outsideDir.appendingPathComponent("secret.txt")
    try Data("secret".utf8).write(to: outsideFile)

    let pioneerFile = fakeHome.appendingPathComponent("Library/Pioneer/rekordbox.db")
    try Data("db".utf8).write(to: pioneerFile)

    let symlinkToSystem = fakeHome.appendingPathComponent("Library/Caches/escape_sys")
    try fm.createSymbolicLink(at: symlinkToSystem, withDestinationURL: URL(fileURLWithPath: "/System"))

    let symlinkToOutside = fakeHome.appendingPathComponent("Library/Caches/escape_outside")
    try fm.createSymbolicLink(at: symlinkToOutside, withDestinationURL: outsideFile)

    let symlinkToPioneer = fakeHome.appendingPathComponent("Library/Caches/escape_pioneer")
    try fm.createSymbolicLink(at: symlinkToPioneer, withDestinationURL: pioneerFile)

    let brokenEscape = fakeHome.appendingPathComponent("Library/Caches/broken_escape")
    try fm.createSymbolicLink(atPath: brokenEscape.path, withDestinationPath: "/Volumes/BOOTCAMP/Windows")

    for link in [symlinkToSystem, symlinkToOutside, symlinkToPioneer, brokenEscape] {
        let result = SafetyGuards.validateForTrash(url: link, homeDirectory: fakeHome, fileManager: fm)
        let rejected: Bool
        if case .rejected = result { rejected = true } else { rejected = false }
        check("Reject symlink escape: \(link.lastPathComponent)", rejected, "\(result)")
    }

    // 4. Normal child files accepted
    let logFile = fakeHome.appendingPathComponent("Library/Logs/app.log")
    let npmFile = fakeHome.appendingPathComponent(".npm/_cacache/index.json")
    let cacheFile = fakeHome.appendingPathComponent("Library/Caches/com.example.app/data.bin")
    try Data("log".utf8).write(to: logFile)
    try Data("{}".utf8).write(to: npmFile)
    try Data("bin".utf8).write(to: cacheFile)

    for file in [logFile, npmFile, cacheFile] {
        let result = SafetyGuards.validateForTrash(url: file, homeDirectory: fakeHome, fileManager: fm)
        let allowed: Bool
        if case .allowed = result { allowed = true } else { allowed = false }
        check("Allow normal cache file: \(file.lastPathComponent)", allowed, "\(result)")
    }

    // 5. ExclusionStore round-trip & SafetyGuards custom exclusion check
    let storeURL = tempRoot.appendingPathComponent("config/exclusions.json")
    let store = ExclusionStore(fileURL: storeURL, fileManager: fm)
    let customDir = fakeHome.appendingPathComponent("Library/Caches/com.example.app")
    let added = try store.add(customDir.path)
    check("ExclusionStore add persisted", added.count == 1 && store.load().count == 1)
    check(
        "Reject file inside Custom Exclusion",
        !SafetyGuards.isAllowedForTrash(url: cacheFile, customExclusions: store.load(), homeDirectory: fakeHome, fileManager: fm)
    )
    let removed = try store.remove(customDir.path)
    check("ExclusionStore remove persisted", removed.isEmpty && store.load().isEmpty)

    // 6. ShellRunner: timeout, path with spaces & metacharacters, large stdout
    let start = Date()
    let timeoutRes = try runAsync {
        try await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["5"],
            timeout: 0.3
        )
    }
    let elapsed = Date().timeIntervalSince(start)
    check(
        "ShellRunner timeout terminates subprocess",
        timeoutRes.timedOut && elapsed < 2.0,
        "timedOut=\(timeoutRes.timedOut) elapsed=\(elapsed)s"
    )

    let trickyDir = tempRoot.appendingPathComponent("dir with spaces; echo INJECTED", isDirectory: true)
    try fm.createDirectory(at: trickyDir, withIntermediateDirectories: true)
    let trickyFile = trickyDir.appendingPathComponent("hello world.txt")
    try Data("ok".utf8).write(to: trickyFile)

    let lsRes = try runAsync {
        try await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/ls"),
            arguments: [trickyDir.path],
            timeout: 5.0
        )
    }
    check(
        "ShellRunner handles spaces & metacharacters safely",
        lsRes.exitCode == 0 && !lsRes.timedOut && lsRes.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines) == "hello world.txt",
        "exit=\(lsRes.exitCode) stdout=\(lsRes.stdoutString)"
    )

    let largeFile = tempRoot.appendingPathComponent("large.bin")
    let largePayload = Data(repeating: 0x41, count: 192 * 1024)
    try largePayload.write(to: largeFile)
    let catRes = try runAsync {
        try await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/cat"),
            arguments: [largeFile.path],
            timeout: 5.0
        )
    }
    check(
        "ShellRunner drains >128 KB stdout without deadlock",
        catRes.exitCode == 0 && !catRes.timedOut && catRes.stdout.count == largePayload.count,
        "bytes=\(catRes.stdout.count)"
    )

    // 7. ByteFormatter, TranslocationCheck & L10n
    let disk1GB = ByteFormatter.formatDisk(Int64(1_000_000_000))
    let mem1GiB = ByteFormatter.formatMemoryGiB(1_073_741_824)
    check("ByteFormatter base-10 disk formatting non-empty", !disk1GB.isEmpty && disk1GB.contains("1"), disk1GB)
    check("ByteFormatter GiB formatting", mem1GiB == "1.00 GiB", mem1GiB)
    check("ByteFormatter clamps negative bytes", ByteFormatter.formatDisk(Int64(-50)) == ByteFormatter.formatDisk(Int64(0)))

    check(
        "TranslocationCheck detects AppTranslocation path",
        TranslocationCheck.isTranslocated(bundlePath: "/private/var/folders/xx/T/AppTranslocation/ABC/d/SysPane.app")
    )
    check(
        "TranslocationCheck allows /Applications path",
        !TranslocationCheck.isTranslocated(bundlePath: "/Applications/SysPane.app")
    )
    check(
        "L10n fallback returns provided string",
        L10n.tr("nonexistent.key", fallback: "Fallback Value") == "Fallback Value"
    )

    // 8. Phase 2: SmartCtlParser unit checks
    let smartNormalJSON = """
    {
      "model_name": "APPLE SSD AP0512M",
      "smart_status": { "passed": true },
      "nvme_smart_health_information_log": {
        "critical_warning": 0,
        "temperature": 34,
        "available_spare": 100,
        "available_spare_threshold": 99,
        "percentage_used": 14,
        "data_units_written": 305621368,
        "power_cycles": 233,
        "power_on_hours": 1387,
        "media_errors": 0
      }
    }
    """.data(using: .utf8)!
    let smartNormal = SmartCtlParser.parse(jsonData: smartNormalJSON)
    check(
        "SmartCtlParser parses normal NVMe JSON",
        smartNormal?.source == .smartctl
            && smartNormal?.overallStatus == .verified
            && smartNormal?.healthPercent == 86
            && abs((smartNormal?.dataWrittenTB ?? 0) - 156.48) < 0.1
    )

    let smartPartialJSON = """
    {
      "smart_status": { "passed": true },
      "nvme_smart_health_information_log": { "percentage_used": 5 }
    }
    """.data(using: .utf8)!
    let smartPartial = SmartCtlParser.parse(jsonData: smartPartialJSON)
    check(
        "SmartCtlParser parses partial T2 JSON safely",
        smartPartial?.healthPercent == 95 && smartPartial?.mediaErrors == nil && smartPartial?.dataWrittenTB == nil
    )

    let smartFailJSON = """
    {
      "smart_status": { "passed": true },
      "nvme_smart_health_information_log": { "percentage_used": 20, "media_errors": 2 }
    }
    """.data(using: .utf8)!
    check(
        "SmartCtlParser flags media_errors > 0 as failing",
        SmartCtlParser.parse(jsonData: smartFailJSON)?.overallStatus == .failing
    )
    check(
        "SmartCtlParser rejects malformed JSON",
        SmartCtlParser.parse(jsonData: Data("{broken".utf8)) == nil
    )

    // 9. Phase 2: Battery normalization edge cases
    let dischargingRaw = BatteryRawSnapshot(
        currentCapacityMah: 2500,
        maxCapacityMah: 4155,
        designCapacityMah: 5088,
        cycleCount: 667,
        voltageMV: 12000,
        instantAmperageMA: -1500,
        isCharging: false,
        externalConnected: false,
        fullyCharged: false,
        timeRemainingMinutes: 65535,
        rawTemperatureDeciKelvin: 3066
    )
    let discharging = BatteryService.normalize(dischargingRaw)
    check(
        "BatteryService handles negative InstantAmperage & invalid 65535 time",
        discharging.chargingState == .discharging
            && discharging.amperageMA == -1500
            && abs(discharging.powerWatts - 18.0) < 0.001
            && discharging.timeEstimateMinutes == nil
            && abs((discharging.temperatureCelsius ?? 0) - 33.45) < 0.05
    )

    let zeroDesignRaw = BatteryRawSnapshot(
        currentCapacityMah: 0,
        maxCapacityMah: 0,
        designCapacityMah: 0,
        cycleCount: 0,
        voltageMV: 0,
        instantAmperageMA: 0,
        isCharging: false,
        externalConnected: true,
        fullyCharged: false,
        timeRemainingMinutes: 0,
        rawTemperatureDeciKelvin: 99999
    )
    let zeroDesign = BatteryService.normalize(zeroDesignRaw)
    check(
        "BatteryService guards designCapacity == 0 and out-of-range temp",
        zeroDesign.healthPercent == nil && zeroDesign.timeEstimateMinutes == nil && zeroDesign.temperatureCelsius == nil
    )

    // 10. Phase 2: Spotlight, LaunchAgent & Storage parsers
    check(
        "SystemMetricsService parses Spotlight status",
        SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing enabled.") == .enabled
            && SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing disabled.") == .disabled
            && SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing...") == .indexing
    )

    let mockLaunchctl = "PID\tStatus\tLabel\n-\t0\tcom.example.agent\n382\t0\tcom.apple.Finder\n-\t0\tcom.example.My Helper Agent\n"
    let parsedJobs = LaunchAgentService.parseLaunchctlList(mockLaunchctl)
    let mockPlistURL = tempRoot.appendingPathComponent("com.example.agent.plist")
    let mockPlistData = try PropertyListSerialization.data(
        fromPropertyList: ["Label": "com.example.agent", "ProgramArguments": ["/usr/bin/true"], "RunAtLoad": true] as [String: Any],
        format: .xml,
        options: 0
    )
    try mockPlistData.write(to: mockPlistURL)
    let parsedAgent = LaunchAgentService.parseLaunchPlist(at: mockPlistURL, scope: .userAgent, loadedJobs: parsedJobs)
    check(
        "LaunchAgentService parses launchctl list (including spaces) and plist",
        parsedAgent?.label == "com.example.agent"
            && parsedAgent?.state == .loaded(pid: nil)
            && parsedAgent?.runAtLoad == true
            && parsedJobs.keys.contains("com.example.My Helper Agent")
    )

    let mockSnaps = StorageService.parseLocalSnapshots("Snapshots for disk /:\ncom.apple.TimeMachine.2027-01-01-120000.local\n")
    check("StorageService parses APFS local snapshots", mockSnaps.count == 1 && mockSnaps.first?.dateString == "2027-01-01-120000")

    let mockInfoPlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
        <key>DeviceIdentifier</key><string>disk1s1s1</string>
        <key>ParentWholeDisk</key><string>disk1</string>
        <key>SMARTStatus</key><string>Verified</string>
        <key>APFSPhysicalStores</key>
        <array><dict><key>APFSPhysicalStore</key><string>disk0s2</string></dict></array>
    </dict></plist>
    """.data(using: .utf8)!
    let parsedDiskInfo = StorageService.parseDiskutilInfoPlist(mockInfoPlist)
    check(
        "StorageService extracts APFSPhysicalStore from diskutil info plist",
        parsedDiskInfo?.apfsPhysicalStore == "disk0s2" && parsedDiskInfo?.smartStatus == .verified
    )

    let mockListPlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
        <key>AllDisksAndPartitions</key>
        <array><dict>
            <key>DeviceIdentifier</key><string>disk0</string>
            <key>Partitions</key>
            <array><dict>
                <key>Content</key><string>Microsoft Basic Data</string>
                <key>DeviceIdentifier</key><string>disk0s4</string>
                <key>VolumeName</key><string>BOOTCAMP</string>
                <key>Size</key><integer>126962630656</integer>
            </dict></array>
        </dict></array>
    </dict></plist>
    """.data(using: .utf8)!
    let mockBootCamp = StorageService.parseBootCampVolumes(plistData: mockListPlist, fileManager: fm)
    check(
        "StorageService parses Boot Camp partition plist",
        mockBootCamp.count == 1 && mockBootCamp.first?.volumeName == "BOOTCAMP"
    )

    // 11. Live hardware smoke checks (non-fatal if sandbox blocks diskutil/IOKit)
    let memInfo = SystemMetricsService.readMemoryInfo()
    let swapInfo = SystemMetricsService.readSwapInfo()
    let thermal = SystemMetricsService.readThermalLevel()
    check(
        "Live MemoryInfo has dynamic pageSize and totalBytes",
        memInfo.pageSize > 0 && memInfo.totalBytes > 0,
        "pageSize=\(memInfo.pageSize) used=\(ByteFormatter.formatMemoryGiB(memInfo.usedBytes))/\(ByteFormatter.formatMemoryGiB(memInfo.totalBytes))"
    )
    print("  [INFO] System: \(SystemMetricsService.readHardwareModel()) (\(SystemMetricsService.cpuArchitecture), macOS \(SystemMetricsService.osVersionString)), pageSize=\(memInfo.pageSize) B, RAM used=\(ByteFormatter.formatMemoryGiB(memInfo.usedBytes))/\(ByteFormatter.formatMemoryGiB(memInfo.totalBytes)), swap=\(ByteFormatter.formatMemoryGiB(swapInfo.usedBytes))/\(ByteFormatter.formatMemoryGiB(swapInfo.totalBytes)), thermal=\(thermal.rawValue)")

    if let battery = BatteryService.readCurrentBattery() {
        let hp = battery.healthPercent.map { String(format: "%.1f%%", $0) } ?? "n/a"
        let temp = battery.temperatureCelsius.map { String(format: "%.2f C", $0) } ?? "n/a"
        print("  [INFO] Battery: health=\(hp), cycles=\(battery.cycleCount), state=\(battery.chargingState.rawValue), voltage=\(battery.voltageMV) mV, amp=\(battery.amperageMA) mA, temp=\(temp), adapter=\(battery.adapterWatts.map { "\($0)W" } ?? "n/a")")
    } else {
        print("  [INFO] Battery: nil (no internal battery detected or blocked)")
    }

    let storage = try runAsync { await StorageService.loadOverview() }
    let healthStr = storage.smart.healthPercent.map { "\($0)%" } ?? "n/a"
    let writtenStr = storage.smart.dataWrittenTB.map { String(format: "%.2f TB", $0) } ?? "n/a"
    print("  [INFO] Storage: bootDisk=\(storage.apfs.bootDiskIdentifier) (\(storage.apfs.bootDiskMediaName ?? "n/a")), free=\(ByteFormatter.formatDisk(storage.apfs.importantAvailableBytes)), purgeable=\(ByteFormatter.formatDisk(storage.apfs.purgeableBytes)), smartSource=\(storage.smart.source.rawValue), status=\(storage.smart.overallStatus.rawValue), health=\(healthStr), written=\(writtenStr), bridge=\(storage.smart.nativeBridgeStatus ?? "n/a"), snapshots=\(storage.snapshots.count), bootCamp=\(storage.bootCampVolumes.map { $0.volumeName }.joined(separator: ", "))")

    let agents = try runAsync { await LaunchAgentService.loadAll(homeDirectory: FileManager.default.homeDirectoryForCurrentUser) }
    print("  [INFO] LaunchAgents/Daemons discovered: \(agents.count)")

    // 12. Phase 3: CacheCatalog, CacheCleanerService & AuditLogService (sandbox only)
    let p3Home = tempRoot.appendingPathComponent("phase3_home", isDirectory: true)
    let p3MockTrash = tempRoot.appendingPathComponent("phase3_mock_trash", isDirectory: true)
    try fm.createDirectory(at: p3MockTrash, withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/Logs"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/Caches/com.example.idle"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/Caches/com.example.running"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/Caches/Google/Chrome"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent(".gradle/caches"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/Pioneer"), withIntermediateDirectories: true)
    try fm.createDirectory(at: p3Home.appendingPathComponent("Library/CloudStorage"), withIntermediateDirectories: true)

    let p3Logs = p3Home.appendingPathComponent("Library/Logs")
    let p3NormalLog = p3Logs.appendingPathComponent("app.log")
    try Data(repeating: 0x62, count: 4096).write(to: p3NormalLog)
    let p3KeepLog = p3Logs.appendingPathComponent("keep.log")
    try Data("keep".utf8).write(to: p3KeepLog)
    let p3PioneerDB = p3Home.appendingPathComponent("Library/Pioneer/rekordbox.db")
    try Data("db".utf8).write(to: p3PioneerDB)
    let p3EvilSys = p3Logs.appendingPathComponent("evil_sys")
    try fm.createSymbolicLink(at: p3EvilSys, withDestinationURL: URL(fileURLWithPath: "/System"))
    let p3EvilPioneer = p3Logs.appendingPathComponent("evil_pioneer")
    try fm.createSymbolicLink(at: p3EvilPioneer, withDestinationURL: p3PioneerDB)

    let p3Running = [RunningAppIdentity(bundleIdentifier: "com.example.running", localizedName: "RunningApp")]
    let p3Exclusions = [
        p3Home.appendingPathComponent(".gradle/caches").path,
        p3KeepLog.path
    ]
    let p3Discovered = CacheCatalog.discover(
        homeDirectory: p3Home,
        customExclusions: p3Exclusions,
        runningApps: p3Running,
        fileManager: fm
    )
    check(
        "CacheCatalog discovers Tier 1/2/3 & locks running apps",
        p3Discovered.contains { $0.tier == .tier1Safe && $0.name == "User Logs" }
            && p3Discovered.contains { $0.tier == .tier1Safe && $0.name == "com.example.running" && $0.status == .runningApp(appName: "RunningApp") }
            && p3Discovered.contains { $0.tier == .tier2Redownloadable && $0.name == "Chrome Cache" && $0.impactNote != nil }
            && !p3Discovered.contains { $0.tier == .tier1Safe && $0.name == "Google" }
            && !p3Discovered.contains { $0.tier == .tier2Redownloadable && $0.name == "Gradle Caches" }
            && p3Discovered.contains { $0.tier == .tier3Protected && $0.name == "Pioneer DJ Library" }
    )

    let p3Scanned = try runAsync { await CacheCleanerService.scan(entries: p3Discovered) }
    if let logsEntry = p3Scanned.first(where: { $0.name == "User Logs" }),
       let runningEntry = p3Scanned.first(where: { $0.name == "com.example.running" }),
       let pioneerEntry = p3Scanned.first(where: { $0.name == "Pioneer DJ Library" }) {
        check(
            "CacheCleanerService scan computes size and skips symlink targets",
            logsEntry.sizeBytes > 0 && logsEntry.itemCount == 4,
            "size=\(logsEntry.sizeBytes) count=\(logsEntry.itemCount)"
        )

        let p3AuditURL = tempRoot.appendingPathComponent("phase3_audit/cleanup-history.jsonl")
        let p3Audit = AuditLogService(logFileURL: p3AuditURL, fileManager: fm)
        let mockTrashRoot = p3MockTrash
        let report = try runAsync {
            await CacheCleanerService.moveSelectedToTrash(
                entries: [logsEntry, runningEntry, pioneerEntry],
                customExclusions: p3Exclusions,
                homeDirectory: p3Home,
                auditLog: p3Audit,
                trashHandler: { url in
                    let dest = mockTrashRoot.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                    try FileManager.default.moveItem(at: url, to: dest)
                }
            )
        }
        check(
            "CacheCleanerService moves normal child to mock Trash & preserves root dir",
            report.movedCount == 1 && !fm.fileExists(atPath: p3NormalLog.path) && fm.fileExists(atPath: p3Logs.path),
            "moved=\(report.movedCount)"
        )
        check(
            "CacheCleanerService blocks symlink escapes, exclusions, running & protected",
            fm.fileExists(atPath: p3KeepLog.path)
                && fm.fileExists(atPath: p3PioneerDB.path)
                && report.skipped.count >= 5,
            "skipped=\(report.skipped.count)"
        )
        let logged = p3Audit.readEntries()
        check(
            "AuditLogService persists JSONL entry",
            logged.count == 1 && logged.first?.movedCount == 1
        )
    } else {
        check("Phase 3 discovered required entries", false)
    }

    let rotURL = tempRoot.appendingPathComponent("phase3_rotation/history.jsonl")
    let rotLog = AuditLogService(logFileURL: rotURL, maxBytes: 100_000, maxSessions: 3, fileManager: fm)
    for i in 1...5 {
        try rotLog.record(CleanupReport(movedCount: i, movedBytes: Int64(i * 10), movedPaths: ["/tmp/\(i)"], skipped: []))
    }
    let rotEntries = rotLog.readEntries()
    check(
        "AuditLogService rotates by maxSessions",
        rotEntries.count == 3 && rotEntries.map(\.movedCount) == [3, 4, 5],
        "counts=\(rotEntries.map(\.movedCount))"
    )

    // 13. Phase 4: UpdateCheckService & DiagnosticExporter
    check(
        "UpdateCheckService compares semver tags accurately",
        UpdateCheckService.isNewer(remoteTag: "v0.2.0", currentVersion: "0.1.0")
            && !UpdateCheckService.isNewer(remoteTag: "v0.1.0", currentVersion: "0.1.0")
            && !UpdateCheckService.isNewer(remoteTag: "v0.0.9", currentVersion: "0.1.0")
    )
    let releaseJSON = """
    {"tag_name":"v1.0.0","html_url":"https://github.com/asyiraafnufail/SysPane/releases/tag/v1.0.0"}
    """.data(using: .utf8)!
    check(
        "UpdateCheckService parses GitHub release payload",
        UpdateCheckService.parseLatestRelease(releaseJSON)?.tagName == "v1.0.0"
    )
    let diagText = DiagnosticExporter.formatPlainText(
        DiagnosticContext(
            appVersion: "0.1.0",
            buildNumber: "1",
            macOSVersion: "13.7.8",
            architecture: "x86_64",
            hardwareModel: "MacBookPro15,2",
            pageSizeBytes: 4096,
            fdaStatus: .limited,
            isTranslocated: false,
            smartSource: .nativeNVMe,
            smartBridgeStatus: "supported",
            hasBattery: true
        )
    )
    check(
        "DiagnosticExporter includes required fields & redacts PII",
        diagText.contains("MacBookPro15,2")
            && diagText.contains("nativeNVMe")
            && !diagText.contains("/Users/")
            && !diagText.lowercased().contains("serial")
            && !diagText.lowercased().contains("uuid")
    )

    // 14. PermissionsChecker mock FDA & CacheCleanerService scan cancellation
    let fdaHome = tempRoot.appendingPathComponent("fda_home", isDirectory: true)
    let fdaSafari = fdaHome.appendingPathComponent("Library/Safari", isDirectory: true)
    try fm.createDirectory(at: fdaSafari, withIntermediateDirectories: true)
    check(
        "PermissionsChecker detects readable folder as active",
        PermissionsChecker.checkFullDiskAccess(homeDirectory: fdaHome, fileManager: fm) == .active
    )
    if geteuid() != 0 {
        chmod(fdaSafari.path, 0o000)
        check(
            "PermissionsChecker detects unreadable folder as limited",
            PermissionsChecker.checkFullDiskAccess(homeDirectory: fdaHome, fileManager: fm) == .limited
        )
        chmod(fdaSafari.path, 0o700)
    }

    let cancelEntry = CacheEntry(id: "cancel:1", name: "Temp", path: p3Logs, tier: .tier1Safe, status: .ready)
    let cancelRes = try runAsync {
        let task = Task {
            await CacheCleanerService.scan(entries: [cancelEntry])
        }
        task.cancel()
        return await task.value
    }
    check("CacheCleanerService scan handles Task cancellation cleanly", cancelRes.count == 1)

    // 15. v1.1 Features: SMC decoders, live SMC, HealthHistory, LargeFileFinder & Markdown export
    check(
        "SMCService decodes sp78, fpe2, and little-endian flt",
        abs(SMCService.decodeSP78(0x32, 0x80) - 50.5) < 0.001
            && abs(SMCService.decodeFPE2(0x1F, 0x41) - 2000.25) < 0.001
            && abs(SMCService.decodeFloatLE((0x00, 0x00, 0x2A, 0x42)) - 42.5) < 0.001
    )
    let liveSensors = SMCService.readSensors()
    let cpuStr = liveSensors.cpuTemperatureCelsius.map { String(format: "%.1f C", $0) } ?? "n/a"
    let fanStr = liveSensors.fans.map { "Fan\($0.index)=\($0.rpm)rpm" }.joined(separator: ", ")
    print("  [INFO] SMC: supported=\(liveSensors.isSupported), CPU=\(cpuStr), fans=[\(fanStr)]")

    let histURL = tempRoot.appendingPathComponent("history/health-history.jsonl")
    let histService = HealthHistoryService(fileURL: histURL, maxEntries: 3, fileManager: fm)
    let d1 = ISO8601DateFormatter().date(from: "2027-01-01T10:00:00Z")!
    let d1b = ISO8601DateFormatter().date(from: "2027-01-01T18:00:00Z")!
    let d2 = ISO8601DateFormatter().date(from: "2027-01-02T10:00:00Z")!
    let hBat1 = BatteryInfo(healthPercent: 85.0, chargePercent: 90, currentCapacityMah: 4000, maxCapacityMah: 4250, designCapacityMah: 5000, cycleCount: 600, chargingState: .full, voltageMV: 12000, amperageMA: 0, powerWatts: 0, adapterWatts: 60, adapterName: nil, timeEstimateMinutes: nil, temperatureCelsius: 30)
    let hBat2 = BatteryInfo(healthPercent: 84.0, chargePercent: 90, currentCapacityMah: 4000, maxCapacityMah: 4200, designCapacityMah: 5000, cycleCount: 602, chargingState: .full, voltageMV: 12000, amperageMA: 0, powerWatts: 0, adapterWatts: 60, adapterName: nil, timeEstimateMinutes: nil, temperatureCelsius: 31)
    let hSSD1 = SSDHealthReport(source: .nativeNVMe, overallStatus: .verified, healthPercent: 87, dataWrittenTB: 150.0)
    let hSSD2 = SSDHealthReport(source: .nativeNVMe, overallStatus: .verified, healthPercent: 86, dataWrittenTB: 152.5)
    try histService.recordSnapshot(battery: hBat1, smart: hSSD1, date: d1)
    try histService.recordSnapshot(battery: hBat1, smart: hSSD1, date: d1b)
    let hPts = try histService.recordSnapshot(battery: hBat2, smart: hSSD2, date: d2)
    let hTrend = HealthHistoryService.summarizeTrend(points: hPts)
    check(
        "HealthHistoryService deduplicates same day & computes deltas",
        hPts.count == 2 && hTrend.batteryCyclesDelta == 2 && hTrend.ssdHealthDelta == -1
    )

    let protectedLarge = LargeFileItem(
        id: pioneerFile.path,
        url: pioneerFile,
        name: "rekordbox.db",
        sizeBytes: 2,
        lastModified: nil,
        lastAccessed: nil
    )
    let largeSkipReport = LargeFileFinderService.moveToTrash(
        item: protectedLarge,
        homeDirectory: fakeHome,
        trashHandler: { _ in throw NSError(domain: "Test", code: 1) },
        fileManager: fm
    )
    check(
        "LargeFileFinderService rejects protected file before Trash",
        largeSkipReport.movedCount == 0 && largeSkipReport.skipped.count == 1
    )

    let mdReport = DiagnosticExporter.formatMarkdownReport(
        context: DiagnosticContext(
            appVersion: "0.1.0",
            buildNumber: "1",
            macOSVersion: "13.7.8",
            architecture: "x86_64",
            hardwareModel: "MacBookPro15,2",
            pageSizeBytes: 4096,
            fdaStatus: .limited,
            isTranslocated: false,
            smartSource: .nativeNVMe,
            smartBridgeStatus: "supported",
            hasBattery: true
        ),
        storage: nil,
        battery: nil,
        metrics: nil,
        sensors: ThermalSensorsInfo(cpuTemperatureCelsius: 52.3, fans: [FanReading(index: 0, rpm: 2100)], isSupported: true),
        launchAgentCount: 4
    )
    check(
        "DiagnosticExporter Markdown report includes SMC & redacts paths",
        mdReport.contains("# SysPane Diagnostic Report")
            && mdReport.contains("52.3 C")
            && mdReport.contains("2100 RPM")
            && !mdReport.contains("/Users/")
    )
} catch {
    failed += 1
    print("[FAIL] Unexpected error: \(error)")
}

print("\nCoreSelfCheck Summary: \(passed)/\(passed + failed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
