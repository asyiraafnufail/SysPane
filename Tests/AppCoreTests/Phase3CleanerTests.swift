import XCTest
@testable import SysPaneCore

final class Phase3CleanerTests: XCTestCase {
    private var tempRoot: URL!
    private var fakeHome: URL!
    private var mockTrashDir: URL!

    override func setUpWithError() throws {
        let fm = FileManager.default
        tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPanePhase3Tests-\(UUID().uuidString)", isDirectory: true)
        fakeHome = tempRoot.appendingPathComponent("home", isDirectory: true)
        mockTrashDir = tempRoot.appendingPathComponent("MockTrash", isDirectory: true)

        try fm.createDirectory(at: mockTrashDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Logs"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent(".npm/_cacache"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Caches/com.example.idle"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Caches/com.example.running"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Caches/Google/Chrome"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent(".gradle/caches"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Pioneer"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/CloudStorage"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testCatalogDiscoveryAndRunningAppLock() {
        let running = [RunningAppIdentity(bundleIdentifier: "com.example.running", localizedName: "RunningApp")]
        let entries = CacheCatalog.discover(
            homeDirectory: fakeHome,
            customExclusions: [fakeHome.appendingPathComponent(".gradle/caches").path],
            runningApps: running
        )

        XCTAssertTrue(entries.contains { $0.tier == .tier1Safe && $0.name == "User Logs" })
        XCTAssertTrue(entries.contains { $0.tier == .tier1Safe && $0.name == "com.example.idle" && $0.status == .ready })
        XCTAssertTrue(entries.contains { $0.tier == .tier1Safe && $0.name == "com.example.running" && $0.status == .runningApp(appName: "RunningApp") })
        XCTAssertTrue(entries.contains { $0.tier == .tier2Redownloadable && $0.name == "Chrome Cache" && $0.impactNote != nil })
        // Google folder must not be duplicated in Tier 1
        XCTAssertFalse(entries.contains { $0.tier == .tier1Safe && $0.name == "Google" })
        // Excluded gradle cache must appear in Tier 3 Protected, not Tier 2
        XCTAssertFalse(entries.contains { $0.tier == .tier2Redownloadable && $0.name == "Gradle Caches" })
        XCTAssertTrue(entries.contains { $0.tier == .tier3Protected && $0.status == .protected && $0.name == "Pioneer DJ Library" })
        XCTAssertTrue(entries.contains { $0.tier == .tier3Protected && $0.status == .protected && $0.name == "CloudStorage" })
    }

    func testScanAndSafeTrashWithSymlinkEscapeAndAuditLog() async throws {
        let fm = FileManager.default
        let logsDir = fakeHome.appendingPathComponent("Library/Logs")
        let normalLog = logsDir.appendingPathComponent("app.log")
        try Data(repeating: 0x61, count: 4096).write(to: normalLog)

        let pioneerDB = fakeHome.appendingPathComponent("Library/Pioneer/rekordbox.db")
        try Data("precious".utf8).write(to: pioneerDB)

        let evilSysLink = logsDir.appendingPathComponent("evil_sys")
        try fm.createSymbolicLink(at: evilSysLink, withDestinationURL: URL(fileURLWithPath: "/System"))

        let evilPioneerLink = logsDir.appendingPathComponent("evil_pioneer")
        try fm.createSymbolicLink(at: evilPioneerLink, withDestinationURL: pioneerDB)

        let excludedLog = logsDir.appendingPathComponent("keep.log")
        try Data("keep".utf8).write(to: excludedLog)

        let running = [RunningAppIdentity(bundleIdentifier: "com.example.running", localizedName: "RunningApp")]
        let discovered = CacheCatalog.discover(
            homeDirectory: fakeHome,
            customExclusions: [excludedLog.path],
            runningApps: running
        )
        let scanned = await CacheCleanerService.scan(entries: discovered)
        let logsEntry = try XCTUnwrap(scanned.first { $0.name == "User Logs" })
        XCTAssertGreaterThan(logsEntry.sizeBytes, 0)
        XCTAssertEqual(logsEntry.itemCount, 4)

        let runningEntry = try XCTUnwrap(scanned.first { $0.name == "com.example.running" })
        let pioneerEntry = try XCTUnwrap(scanned.first { $0.name == "Pioneer DJ Library" })

        let auditURL = tempRoot.appendingPathComponent("logs/cleanup-history.jsonl")
        let auditLog = AuditLogService(logFileURL: auditURL)
        let mockTrash = mockTrashDir!
        let handler: TrashHandler = { url in
            let dest = mockTrash.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
            try FileManager.default.moveItem(at: url, to: dest)
        }

        let report = await CacheCleanerService.moveSelectedToTrash(
            entries: [logsEntry, runningEntry, pioneerEntry],
            customExclusions: [excludedLog.path],
            homeDirectory: fakeHome,
            auditLog: auditLog,
            trashHandler: handler
        )

        XCTAssertEqual(report.movedCount, 1)
        XCTAssertFalse(fm.fileExists(atPath: normalLog.path))
        XCTAssertTrue(fm.fileExists(atPath: logsDir.path), "Root cache directory must stay intact")
        XCTAssertTrue(fm.fileExists(atPath: excludedLog.path))
        XCTAssertTrue(fm.fileExists(atPath: pioneerDB.path))
        XCTAssertGreaterThanOrEqual(report.skipped.count, 5) // 3 skipped children + running + protected

        let entries = auditLog.readEntries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.movedCount, 1)
    }

    func testAuditLogRotation() throws {
        let auditURL = tempRoot.appendingPathComponent("rotation/history.jsonl")
        let log = AuditLogService(logFileURL: auditURL, maxBytes: 100_000, maxSessions: 3)
        for i in 1...5 {
            let report = CleanupReport(movedCount: i, movedBytes: Int64(i * 100), movedPaths: ["/tmp/\(i)"], skipped: [])
            try log.record(report)
        }
        let entries = log.readEntries()
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.map(\.movedCount), [3, 4, 5])
    }
}
