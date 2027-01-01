import Foundation
import AppKit
import Darwin

public enum FullDiskAccessStatus: String, Equatable, Sendable {
    case active
    case limited
}

public enum PermissionsChecker {
    public static let fullDiskAccessSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )!

    /// Probes protected TCC folders inside `homeDirectory` to distinguish `.limited` (no permission) vs `.active`.
    public static func checkFullDiskAccess(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> FullDiskAccessStatus {
        let probePaths = [
            "Library/Safari",
            "Library/Mail",
            "Library/Messages"
        ]

        var sawReadable = false
        for relative in probePaths {
            let url = homeDirectory.appendingPathComponent(relative, isDirectory: true)
            do {
                _ = try fileManager.contentsOfDirectory(atPath: url.path)
                sawReadable = true
                break
            } catch let error as NSError {
                if (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError)
                    || (error.domain == NSPOSIXErrorDomain && (error.code == EACCES || error.code == EPERM)) {
                    return .limited
                }
                // Missing folder: try next probe path.
                continue
            }
        }

        return sawReadable ? .active : .limited
    }

    public static func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(fullDiskAccessSettingsURL)
    }

    /// Runs DNS cache flush strictly on-demand via macOS administrator prompt.
    public static func flushDNSCache() -> Result<Void, Error> {
        let scriptSource = "do shell script \"dscacheutil -flushcache; killall -HUP mDNSResponder\" with administrator privileges"
        guard let script = NSAppleScript(source: scriptSource) else {
            return .failure(NSError(
                domain: "SysPane.Permissions",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create AppleScript for DNS flush."]
            ))
        }

        var errorDict: NSDictionary?
        _ = script.executeAndReturnError(&errorDict)
        if let err = errorDict {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? -1
            let message = (err[NSAppleScript.errorMessage] as? String) ?? "DNS flush failed."
            return .failure(NSError(
                domain: "SysPane.Permissions",
                code: code,
                userInfo: [NSLocalizedDescriptionKey: message]
            ))
        }
        return .success(())
    }

    /// Restarts Finder without requiring administrator privileges.
    public static func restartFinder() async -> Bool {
        guard let res = try? await ShellRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/killall"),
            arguments: ["Finder"],
            timeout: 5.0
        ) else {
            return false
        }
        return res.exitCode == 0 && !res.timedOut
    }
}
