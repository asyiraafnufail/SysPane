import Foundation

public struct HealthHistoryPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: String { dayKey }
    public let dayKey: String
    public let timestamp: Date
    public let batteryHealthPercent: Double?
    public let batteryCycles: Int?
    public let ssdHealthPercent: Int?
    public let ssdWrittenTB: Double?

    public init(
        dayKey: String,
        timestamp: Date,
        batteryHealthPercent: Double?,
        batteryCycles: Int?,
        ssdHealthPercent: Int?,
        ssdWrittenTB: Double?
    ) {
        self.dayKey = dayKey
        self.timestamp = timestamp
        self.batteryHealthPercent = batteryHealthPercent
        self.batteryCycles = batteryCycles
        self.ssdHealthPercent = ssdHealthPercent
        self.ssdWrittenTB = ssdWrittenTB
    }
}

public struct HealthTrendSummary: Equatable, Sendable {
    public let recordedDays: Int
    public let batteryHealthDelta: Double?
    public let batteryCyclesDelta: Int?
    public let ssdHealthDelta: Int?
    public let ssdWrittenDeltaTB: Double?

    public init(
        recordedDays: Int,
        batteryHealthDelta: Double?,
        batteryCyclesDelta: Int?,
        ssdHealthDelta: Int?,
        ssdWrittenDeltaTB: Double?
    ) {
        self.recordedDays = recordedDays
        self.batteryHealthDelta = batteryHealthDelta
        self.batteryCyclesDelta = batteryCyclesDelta
        self.ssdHealthDelta = ssdHealthDelta
        self.ssdWrittenDeltaTB = ssdWrittenDeltaTB
    }
}

public final class HealthHistoryService {
    public let fileURL: URL
    private let maxEntries: Int
    private let fileManager: FileManager

    public init(
        fileURL: URL? = nil,
        maxEntries: Int = 365,
        fileManager: FileManager = .default
    ) {
        self.maxEntries = max(1, maxEntries)
        self.fileManager = fileManager
        if let fileURL = fileURL {
            self.fileURL = fileURL
        } else {
            let dir = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/SysPane/logs", isDirectory: true)
            self.fileURL = dir.appendingPathComponent("health-history.jsonl", isDirectory: false)
        }
    }

    public static func dayKey(for date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    /// Records at most one snapshot per calendar day (`dayKey`), updating today's point if already present.
    @discardableResult
    public func recordSnapshot(
        battery: BatteryInfo?,
        smart: SSDHealthReport?,
        date: Date = Date()
    ) throws -> [HealthHistoryPoint] {
        guard battery != nil || smart?.healthPercent != nil || smart?.dataWrittenTB != nil else {
            return readPoints()
        }

        let key = Self.dayKey(for: date)
        let newPoint = HealthHistoryPoint(
            dayKey: key,
            timestamp: date,
            batteryHealthPercent: battery?.healthPercent,
            batteryCycles: battery?.cycleCount,
            ssdHealthPercent: smart?.healthPercent,
            ssdWrittenTB: smart?.dataWrittenTB
        )

        var points = readPoints().filter { $0.dayKey != key }
        points.append(newPoint)
        points.sort { $0.dayKey < $1.dayKey }
        if points.count > maxEntries {
            points = Array(points.suffix(maxEntries))
        }

        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        let lines = try points.compactMap { point -> String? in
            let data = try encoder.encode(point)
            return String(data: data, encoding: .utf8)
        }
        let payload = lines.joined(separator: "\n") + "\n"
        try Data(payload.utf8).write(to: fileURL, options: .atomic)
        return points
    }

    public func readPoints() -> [HealthHistoryPoint] {
        guard fileManager.fileExists(atPath: fileURL.path),
              let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var results: [HealthHistoryPoint] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let data = line.data(using: .utf8) else { continue }
            if let point = try? decoder.decode(HealthHistoryPoint.self, from: data) {
                results.append(point)
            }
        }
        return results.sorted { $0.dayKey < $1.dayKey }
    }

    public static func summarizeTrend(points: [HealthHistoryPoint]) -> HealthTrendSummary {
        guard points.count >= 2, let first = points.first, let last = points.last else {
            return HealthTrendSummary(
                recordedDays: points.count,
                batteryHealthDelta: nil,
                batteryCyclesDelta: nil,
                ssdHealthDelta: nil,
                ssdWrittenDeltaTB: nil
            )
        }

        let batHealthDelta: Double?
        if let a = first.batteryHealthPercent, let b = last.batteryHealthPercent {
            batHealthDelta = b - a
        } else {
            batHealthDelta = nil
        }

        let batCycleDelta: Int?
        if let a = first.batteryCycles, let b = last.batteryCycles {
            batCycleDelta = b - a
        } else {
            batCycleDelta = nil
        }

        let ssdHealthDelta: Int?
        if let a = first.ssdHealthPercent, let b = last.ssdHealthPercent {
            ssdHealthDelta = b - a
        } else {
            ssdHealthDelta = nil
        }

        let ssdWrittenDelta: Double?
        if let a = first.ssdWrittenTB, let b = last.ssdWrittenTB {
            ssdWrittenDelta = b - a
        } else {
            ssdWrittenDelta = nil
        }

        return HealthTrendSummary(
            recordedDays: points.count,
            batteryHealthDelta: batHealthDelta,
            batteryCyclesDelta: batCycleDelta,
            ssdHealthDelta: ssdHealthDelta,
            ssdWrittenDeltaTB: ssdWrittenDelta
        )
    }
}
