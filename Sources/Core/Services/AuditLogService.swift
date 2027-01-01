import Foundation

public struct AuditLogEntry: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let movedCount: Int
    public let movedBytes: Int64
    public let movedPaths: [String]
    public let skipped: [TrashSkipDetail]
    public let cancelled: Bool

    public init(from report: CleanupReport) {
        self.timestamp = report.timestamp
        self.movedCount = report.movedCount
        self.movedBytes = report.movedBytes
        self.movedPaths = report.movedPaths
        self.skipped = report.skipped
        self.cancelled = report.cancelled
    }

    public init(
        timestamp: Date,
        movedCount: Int,
        movedBytes: Int64,
        movedPaths: [String],
        skipped: [TrashSkipDetail],
        cancelled: Bool
    ) {
        self.timestamp = timestamp
        self.movedCount = movedCount
        self.movedBytes = movedBytes
        self.movedPaths = movedPaths
        self.skipped = skipped
        self.cancelled = cancelled
    }
}

public final class AuditLogService {
    public let logFileURL: URL
    public var logDirectoryURL: URL { logFileURL.deletingLastPathComponent() }

    private let maxBytes: Int
    private let maxSessions: Int
    private let fileManager: FileManager

    public init(
        logFileURL: URL? = nil,
        maxBytes: Int = 1_048_576,
        maxSessions: Int = 50,
        fileManager: FileManager = .default
    ) {
        self.maxBytes = max(256, maxBytes)
        self.maxSessions = max(1, maxSessions)
        self.fileManager = fileManager

        if let logFileURL = logFileURL {
            self.logFileURL = logFileURL
        } else {
            let dir = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/SysPane/logs", isDirectory: true)
            self.logFileURL = dir.appendingPathComponent("cleanup-history.jsonl", isDirectory: false)
        }
    }

    public func record(_ report: CleanupReport) throws {
        try fileManager.createDirectory(at: logDirectoryURL, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        let entry = AuditLogEntry(from: report)
        let lineData = try encoder.encode(entry)
        guard let newLine = String(data: lineData, encoding: .utf8) else {
            return
        }

        var lines: [String] = []
        if fileManager.fileExists(atPath: logFileURL.path),
           let existing = try? String(contentsOf: logFileURL, encoding: .utf8) {
            lines = existing
                .split(whereSeparator: \.isNewline)
                .map { String($0) }
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }

        lines.append(newLine)

        // Rotate by session count first.
        if lines.count > maxSessions {
            lines = Array(lines.suffix(maxSessions))
        }

        // Rotate by byte budget (always keep at least the newest entry).
        var joined = lines.joined(separator: "\n") + "\n"
        while lines.count > 1 && joined.utf8.count > maxBytes {
            lines.removeFirst()
            joined = lines.joined(separator: "\n") + "\n"
        }

        try Data(joined.utf8).write(to: logFileURL, options: .atomic)
    }

    public func readEntries() -> [AuditLogEntry] {
        guard fileManager.fileExists(atPath: logFileURL.path),
              let content = try? String(contentsOf: logFileURL, encoding: .utf8) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var results: [AuditLogEntry] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let data = line.data(using: .utf8) else { continue }
            if let entry = try? decoder.decode(AuditLogEntry.self, from: data) {
                results.append(entry)
            }
        }
        return results
    }
}
