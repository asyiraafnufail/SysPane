import XCTest
@testable import SysPaneCore

final class SafetyGuardsTests: XCTestCase {
    private var tempRoot: URL!
    private var fakeHome: URL!
    private var prefixTrapHome: URL!
    private var outsideDir: URL!

    override func setUpWithError() throws {
        let fm = FileManager.default
        tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPaneTests-\(UUID().uuidString)", isDirectory: true)
        fakeHome = tempRoot.appendingPathComponent("home_alice", isDirectory: true)
        prefixTrapHome = tempRoot.appendingPathComponent("home_alice2", isDirectory: true)
        outsideDir = tempRoot.appendingPathComponent("outside", isDirectory: true)

        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Logs"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Caches/com.example.app"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent(".npm/_cacache"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Library/Pioneer"), withIntermediateDirectories: true)
        try fm.createDirectory(at: prefixTrapHome.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testHardBlockedPathsRejected() {
        let blocked = [
            "/System",
            "/System/Library/CoreServices",
            "/SYSTEM/Library",
            "/usr",
            "/bin",
            "/sbin",
            "/Library",
            "/private",
            "/Volumes/BOOTCAMP",
            fakeHome.appendingPathComponent("Library/Pioneer").path,
            fakeHome.appendingPathComponent("Music/Audio Music Apps").path,
            fakeHome.appendingPathComponent("Documents/Image-Line").path,
            fakeHome.appendingPathComponent("Library/Application Support/Image-Line").path,
            fakeHome.appendingPathComponent("Library/Mobile Documents").path,
            fakeHome.appendingPathComponent("Library/CloudStorage").path,
            fakeHome.appendingPathComponent("Dropbox").path,
            fakeHome.appendingPathComponent("OneDrive").path,
            fakeHome.appendingPathComponent("OneDrive - Personal/doc.txt").path,
            fakeHome.appendingPathComponent("Google Drive").path
        ]

        for path in blocked {
            XCTAssertFalse(
                SafetyGuards.isAllowedForTrash(url: URL(fileURLWithPath: path), homeDirectory: fakeHome),
                "Expected path to be rejected: \(path)"
            )
        }
    }

    func testPrefixTrapAndHomeDirectoryRejected() {
        XCTAssertFalse(
            SafetyGuards.isAllowedForTrash(
                url: URL(fileURLWithPath: "/Users/alice2/Library/Caches/foo"),
                homeDirectory: URL(fileURLWithPath: "/Users/alice")
            )
        )
        XCTAssertFalse(
            SafetyGuards.isAllowedForTrash(
                url: prefixTrapHome.appendingPathComponent("Library/Caches/foo"),
                homeDirectory: fakeHome
            )
        )
        XCTAssertEqual(
            SafetyGuards.validateForTrash(url: fakeHome, homeDirectory: fakeHome),
            .rejected(.isHomeDirectoryItself)
        )
    }

    func testSymlinkEscapesRejected() throws {
        let fm = FileManager.default
        let outsideFile = outsideDir.appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: outsideFile)

        let pioneerFile = fakeHome.appendingPathComponent("Library/Pioneer/rekordbox.db")
        try Data("db".utf8).write(to: pioneerFile)

        let toSystem = fakeHome.appendingPathComponent("Library/Caches/escape_sys")
        try fm.createSymbolicLink(at: toSystem, withDestinationURL: URL(fileURLWithPath: "/System"))

        let toOutside = fakeHome.appendingPathComponent("Library/Caches/escape_outside")
        try fm.createSymbolicLink(at: toOutside, withDestinationURL: outsideFile)

        let toPioneer = fakeHome.appendingPathComponent("Library/Caches/escape_pioneer")
        try fm.createSymbolicLink(at: toPioneer, withDestinationURL: pioneerFile)

        let brokenEscape = fakeHome.appendingPathComponent("Library/Caches/broken_escape")
        try fm.createSymbolicLink(atPath: brokenEscape.path, withDestinationPath: "/Volumes/BOOTCAMP/Windows")

        for link in [toSystem, toOutside, toPioneer, brokenEscape] {
            XCTAssertFalse(
                SafetyGuards.isAllowedForTrash(url: link, homeDirectory: fakeHome),
                "Expected symlink escape to be rejected: \(link.path)"
            )
        }
    }

    func testNormalChildFilesAllowed() throws {
        let logFile = fakeHome.appendingPathComponent("Library/Logs/app.log")
        let npmFile = fakeHome.appendingPathComponent(".npm/_cacache/index.json")
        let cacheFile = fakeHome.appendingPathComponent("Library/Caches/com.example.app/data.bin")
        try Data("log".utf8).write(to: logFile)
        try Data("{}".utf8).write(to: npmFile)
        try Data("bin".utf8).write(to: cacheFile)

        for file in [logFile, npmFile, cacheFile] {
            XCTAssertTrue(
                SafetyGuards.isAllowedForTrash(url: file, homeDirectory: fakeHome),
                "Expected normal cache child file to be allowed: \(file.path)"
            )
        }
    }

    func testExclusionStoreRoundTrip() throws {
        let storeURL = tempRoot.appendingPathComponent("config/exclusions.json")
        let store = ExclusionStore(fileURL: storeURL)
        let customDir = fakeHome.appendingPathComponent("Library/Caches/com.example.app")
        let nestedFile = customDir.appendingPathComponent("data.bin")
        try Data("bin".utf8).write(to: nestedFile)

        let added = try store.add(customDir.path)
        XCTAssertEqual(added.count, 1)
        XCTAssertFalse(
            SafetyGuards.isAllowedForTrash(
                url: nestedFile,
                customExclusions: store.load(),
                homeDirectory: fakeHome
            )
        )

        let removed = try store.remove(customDir.path)
        XCTAssertTrue(removed.isEmpty)
    }

    func testShellRunnerTimeoutAndSpaces() async throws {
        let start = Date()
        let timeoutRes = try await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["5"],
            timeout: 0.3
        )
        XCTAssertTrue(timeoutRes.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)

        let trickyDir = tempRoot.appendingPathComponent("dir with spaces; echo INJECTED", isDirectory: true)
        try FileManager.default.createDirectory(at: trickyDir, withIntermediateDirectories: true)
        let trickyFile = trickyDir.appendingPathComponent("hello world.txt")
        try Data("ok".utf8).write(to: trickyFile)

        let lsRes = try await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/ls"),
            arguments: [trickyDir.path],
            timeout: 5.0
        )
        XCTAssertEqual(lsRes.exitCode, 0)
        XCTAssertFalse(lsRes.timedOut)
        XCTAssertEqual(lsRes.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines), "hello world.txt")
    }

    func testByteFormatterAndTranslocation() {
        XCTAssertTrue(ByteFormatter.formatDisk(Int64(1_000_000_000)).contains("1"))
        XCTAssertEqual(ByteFormatter.formatMemoryGiB(1_073_741_824), "1.00 GiB")
        XCTAssertEqual(ByteFormatter.formatDisk(Int64(-10)), ByteFormatter.formatDisk(Int64(0)))
        XCTAssertTrue(
            TranslocationCheck.isTranslocated(bundlePath: "/private/var/folders/xx/T/AppTranslocation/ABC/d/SysPane.app")
        )
        XCTAssertFalse(TranslocationCheck.isTranslocated(bundlePath: "/Applications/SysPane.app"))
    }
}
