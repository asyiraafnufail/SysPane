import XCTest
@testable import SysPaneCore

final class Phase2ServicesTests: XCTestCase {
    func testSmartCtlParserNormalNVMeJSON() {
        let json = """
        {
          "model_name": "APPLE SSD AP0512M",
          "smart_status": { "passed": true },
          "nvme_smart_health_information_log": {
            "critical_warning": 0,
            "temperature": 34,
            "available_spare": 100,
            "available_spare_threshold": 99,
            "percentage_used": 14,
            "data_units_read": 321978583,
            "data_units_written": 305621368,
            "power_cycles": 233,
            "power_on_hours": 1387,
            "unsafe_shutdowns": 64,
            "media_errors": 0
          }
        }
        """.data(using: .utf8)!

        let report = SmartCtlParser.parse(jsonData: json)
        XCTAssertNotNil(report)
        XCTAssertEqual(report?.source, .smartctl)
        XCTAssertEqual(report?.overallStatus, .verified)
        XCTAssertEqual(report?.healthPercent, 86)
        XCTAssertEqual(report?.availableSparePercent, 100)
        XCTAssertEqual(report?.temperatureCelsius, 34)
        XCTAssertEqual(report?.mediaErrors, 0)
        XCTAssertEqual(report?.modelName, "APPLE SSD AP0512M")
        XCTAssertEqual(report?.dataWrittenTB ?? 0, 156.48, accuracy: 0.05)
    }

    func testSmartCtlParserPartialT2JSON() {
        let json = """
        {
          "smart_status": { "passed": true },
          "nvme_smart_health_information_log": {
            "percentage_used": 5
          }
        }
        """.data(using: .utf8)!

        let report = SmartCtlParser.parse(jsonData: json)
        XCTAssertNotNil(report)
        XCTAssertEqual(report?.overallStatus, .verified)
        XCTAssertEqual(report?.healthPercent, 95)
        XCTAssertNil(report?.dataWrittenTB)
        XCTAssertNil(report?.mediaErrors)
        XCTAssertNil(report?.powerOnHours)
    }

    func testSmartCtlParserDetectsMediaErrorsAsFailing() {
        let json = """
        {
          "smart_status": { "passed": true },
          "nvme_smart_health_information_log": {
            "percentage_used": 20,
            "media_errors": 3
          }
        }
        """.data(using: .utf8)!

        let report = SmartCtlParser.parse(jsonData: json)
        XCTAssertEqual(report?.overallStatus, .failing)
        XCTAssertEqual(report?.mediaErrors, 3)
    }

    func testSmartCtlParserRejectsCorruptedOrEmptyJSON() {
        XCTAssertNil(SmartCtlParser.parse(jsonData: Data("{not valid json".utf8)))
        XCTAssertNil(SmartCtlParser.parse(jsonData: Data("{}".utf8)))
    }

    func testBatteryNormalizationEdgeCases() {
        let discharging = BatteryRawSnapshot(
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
        let info = BatteryService.normalize(discharging)
        XCTAssertEqual(info.chargingState, .discharging)
        XCTAssertEqual(info.amperageMA, -1500)
        XCTAssertEqual(info.powerWatts, 18.0, accuracy: 0.001)
        XCTAssertNil(info.timeEstimateMinutes)
        XCTAssertEqual(info.temperatureCelsius ?? 0, 33.45, accuracy: 0.01)
        XCTAssertEqual(info.healthPercent ?? 0, 81.66, accuracy: 0.05)

        let zeroDesign = BatteryRawSnapshot(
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
        let zeroInfo = BatteryService.normalize(zeroDesign)
        XCTAssertNil(zeroInfo.healthPercent)
        XCTAssertNil(zeroInfo.chargePercent)
        XCTAssertNil(zeroInfo.timeEstimateMinutes)
        XCTAssertNil(zeroInfo.temperatureCelsius)
    }

    func testSpotlightAndLaunchAgentParsers() throws {
        XCTAssertEqual(SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing enabled."), .enabled)
        XCTAssertEqual(SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing disabled."), .disabled)
        XCTAssertEqual(SystemMetricsService.parseSpotlightStatus("/:\n\tIndexing..."), .indexing)

        let launchctlOutput = """
        PID\tStatus\tLabel
        -\t0\tcom.example.idleloaded
        382\t0\tcom.apple.Finder
        -\t0\tcom.example.My Helper Agent
        """
        let jobs = LaunchAgentService.parseLaunchctlList(launchctlOutput)
        XCTAssertEqual(jobs.count, 3)
        XCTAssertTrue(jobs.keys.contains("com.example.idleloaded"))
        XCTAssertTrue(jobs.keys.contains("com.example.My Helper Agent"))
        XCTAssertNil(jobs["com.example.idleloaded"] ?? 999)
        XCTAssertEqual(jobs["com.apple.Finder"] ?? nil, 382)

        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("com.example.test-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let plistDict: [String: Any] = [
            "Label": "com.example.idleloaded",
            "ProgramArguments": ["/usr/bin/true"],
            "RunAtLoad": true
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
        try plistData.write(to: tempURL)

        let item = LaunchAgentService.parseLaunchPlist(at: tempURL, scope: .userAgent, loadedJobs: jobs)
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.label, "com.example.idleloaded")
        XCTAssertEqual(item?.program, "/usr/bin/true")
        XCTAssertEqual(item?.runAtLoad, true)
        XCTAssertEqual(item?.state, .loaded(pid: nil))
    }

    func testStorageParsers() {
        let snapshotsOutput = """
        Snapshots for disk /:
        com.apple.TimeMachine.2027-01-01-120000.local
        com.apple.os.update-MSUPrepareUpdate
        """
        let snaps = StorageService.parseLocalSnapshots(snapshotsOutput)
        XCTAssertEqual(snaps.count, 2)
        XCTAssertEqual(snaps.first?.dateString, "2027-01-01-120000")

        let mockDiskutilInfo = """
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

        let info = StorageService.parseDiskutilInfoPlist(mockDiskutilInfo)
        XCTAssertEqual(info?.parentWholeDisk, "disk1")
        XCTAssertEqual(info?.apfsPhysicalStore, "disk0s2")
        XCTAssertEqual(info?.smartStatus, .verified)

        let mockDiskutilList = """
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

        let bootCamp = StorageService.parseBootCampVolumes(plistData: mockDiskutilList)
        XCTAssertEqual(bootCamp.count, 1)
        XCTAssertEqual(bootCamp.first?.volumeName, "BOOTCAMP")
        XCTAssertEqual(bootCamp.first?.isMounted, false)
    }
}
