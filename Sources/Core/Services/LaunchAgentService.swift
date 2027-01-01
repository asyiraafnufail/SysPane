import Foundation

public enum LaunchAgentService {
    /// Parses output from `launchctl list` into a dictionary mapping label to optional PID (`nil` means loaded but idle/no PID).
    public static func parseLaunchctlList(_ output: String) -> [String: Int?] {
        var jobs: [String: Int?] = [:]
        let lines = output.split(whereSeparator: \.isNewline)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0 == "\t" || $0 == " " })
            guard parts.count >= 3 else { continue }
            let pidField = String(parts[0])
            if pidField == "PID" { continue }
            let label = String(parts[2]).trimmingCharacters(in: .whitespaces)
            let pid: Int? = (pidField == "-") ? nil : Int(pidField)
            jobs[label] = pid
        }
        return jobs
    }

    /// Parses a single LaunchAgent/LaunchDaemon `.plist` file in read-only mode.
    public static func parseLaunchPlist(
        at url: URL,
        scope: LaunchAgentScope,
        loadedJobs: [String: Int?]
    ) -> LaunchAgentItem? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return nil
        }

        let label = (dict["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let program: String?
        if let directProgram = dict["Program"] as? String {
            program = directProgram
        } else if let args = dict["ProgramArguments"] as? [String], let first = args.first {
            program = first
        } else {
            program = nil
        }

        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let disabled = (dict["Disabled"] as? Bool) ?? false

        let state: LaunchAgentState
        if let pidEntry = loadedJobs[label] {
            state = .loaded(pid: pidEntry)
        } else {
            state = .idle
        }

        return LaunchAgentItem(
            id: "\(scope.rawValue):\(url.path)",
            label: label,
            scope: scope,
            state: state,
            plistURL: url,
            program: program,
            runAtLoad: runAtLoad,
            disabled: disabled
        )
    }

    /// Lists LaunchAgents and LaunchDaemons (read-only) matched against `launchctl list`.
    public static func loadAll(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) async -> [LaunchAgentItem] {
        var loadedJobs: [String: Int?] = [:]
        if let res = try? await ShellRunner.run(
            executable: URL(fileURLWithPath: "/bin/launchctl"),
            arguments: ["list"],
            timeout: 5.0
        ), res.exitCode == 0 && !res.timedOut {
            loadedJobs = parseLaunchctlList(res.stdoutString)
        }

        let directories: [(URL, LaunchAgentScope)] = [
            (homeDirectory.appendingPathComponent("Library/LaunchAgents", isDirectory: true), .userAgent),
            (URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true), .systemAgent),
            (URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true), .systemDaemon)
        ]

        var items: [LaunchAgentItem] = []
        for (dir, scope) in directories {
            guard let contents = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for fileURL in contents where fileURL.pathExtension.lowercased() == "plist" {
                if let item = parseLaunchPlist(at: fileURL, scope: scope, loadedJobs: loadedJobs) {
                    items.append(item)
                }
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.scope != rhs.scope {
                return lhs.scope.rawValue < rhs.scope.rawValue
            }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }
}
