import Foundation

public final class ExclusionStore {
    private struct StoredExclusions: Codable {
        var version: Int
        var paths: [String]
    }

    private let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let fileURL = fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/SysPane", isDirectory: true)
            self.fileURL = appSupport.appendingPathComponent("exclusions.json", isDirectory: false)
        }
    }

    public var storageURL: URL {
        fileURL
    }

    public static func normalizePath(_ rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path
    }

    public func load() -> [String] {
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(StoredExclusions.self, from: data) else {
            return []
        }
        return Self.deduplicateAndSort(decoded.paths)
    }

    public func save(_ paths: [String]) throws {
        let normalized = Self.deduplicateAndSort(paths)
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let payload = StoredExclusions(version: 1, paths: normalized)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func add(_ path: String) throws -> [String] {
        let normalized = Self.normalizePath(path)
        var current = load()
        if !normalized.isEmpty && !current.contains(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) {
            current.append(normalized)
            current = Self.deduplicateAndSort(current)
            try save(current)
        }
        return current
    }

    @discardableResult
    public func remove(_ path: String) throws -> [String] {
        let normalized = Self.normalizePath(path)
        let updated = load().filter { $0.caseInsensitiveCompare(normalized) != .orderedSame }
        try save(updated)
        return updated
    }

    private static func deduplicateAndSort(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in paths {
            let norm = normalizePath(raw)
            guard !norm.isEmpty else { continue }
            let key = norm.lowercased()
            if seen.insert(key).inserted {
                result.append(norm)
            }
        }
        return result.sorted()
    }
}
