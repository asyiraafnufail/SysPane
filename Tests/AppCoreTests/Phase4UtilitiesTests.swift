import XCTest
@testable import SysPaneCore

final class Phase4UtilitiesTests: XCTestCase {
    func testUpdateCheckVersionComparison() {
        XCTAssertTrue(UpdateCheckService.isNewer(remoteTag: "v0.2.0", currentVersion: "0.1.0"))
        XCTAssertTrue(UpdateCheckService.isNewer(remoteTag: "v1.0.0", currentVersion: "0.9.9"))
        XCTAssertFalse(UpdateCheckService.isNewer(remoteTag: "v0.1.0", currentVersion: "0.1.0"))
        XCTAssertFalse(UpdateCheckService.isNewer(remoteTag: "v0.0.9", currentVersion: "0.1.0"))
    }

    func testUpdateCheckParsesReleaseJSON() {
        let json = """
        {
          "tag_name": "v1.0.0",
          "html_url": "https://github.com/asyiraafnufail/SysPane/releases/tag/v1.0.0",
          "published_at": "2027-01-01T12:00:00Z"
        }
        """.data(using: .utf8)!
        let info = UpdateCheckService.parseLatestRelease(json)
        XCTAssertEqual(info?.tagName, "v1.0.0")
        XCTAssertEqual(info?.htmlURL.absoluteString, "https://github.com/asyiraafnufail/SysPane/releases/tag/v1.0.0")
    }

    func testDiagnosticExporterOmitsPersonalIdentifiers() {
        let ctx = DiagnosticContext(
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
        let text = DiagnosticExporter.formatPlainText(ctx)
        XCTAssertTrue(text.contains("App Version: 0.1.0 (1)"))
        XCTAssertTrue(text.contains("Hardware Model: MacBookPro15,2"))
        XCTAssertTrue(text.contains("SMART Source: nativeNVMe"))
        XCTAssertFalse(text.contains("/Users/"))
        XCTAssertFalse(text.lowercased().contains("serial"))
        XCTAssertFalse(text.lowercased().contains("uuid"))
    }
}
