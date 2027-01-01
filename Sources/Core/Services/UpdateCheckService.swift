import Foundation

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let htmlURL: URL
    public let publishedAt: String?

    public init(tagName: String, htmlURL: URL, publishedAt: String?) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: String)
    case updateAvailable(ReleaseInfo)
    case failed(String)
}

public enum UpdateCheckService {
    public static let defaultRepositorySlug = "asyiraafnufail/SysPane"

    private struct GitHubReleasePayload: Decodable {
        let tag_name: String?
        let html_url: String?
        let published_at: String?
    }

    public static func isNewer(remoteTag: String, currentVersion: String) -> Bool {
        let remoteParts = numericComponents(from: remoteTag)
        let currentParts = numericComponents(from: currentVersion)
        guard !remoteParts.isEmpty, !currentParts.isEmpty else {
            return false
        }
        let maxCount = max(remoteParts.count, currentParts.count)
        for index in 0..<maxCount {
            let r = index < remoteParts.count ? remoteParts[index] : 0
            let c = index < currentParts.count ? currentParts[index] : 0
            if r != c {
                return r > c
            }
        }
        return false
    }

    public static func parseLatestRelease(_ data: Data) -> ReleaseInfo? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              let tag = payload.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tag.isEmpty,
              let urlString = payload.html_url,
              let url = URL(string: urlString) else {
            return nil
        }
        return ReleaseInfo(tagName: tag, htmlURL: url, publishedAt: payload.published_at)
    }

    /// Manual opt-in GET to GitHub Releases latest metadata. No identifiers attached.
    public static func checkForUpdates(
        currentVersion: String,
        repositorySlug: String = defaultRepositorySlug
    ) async -> UpdateCheckResult {
        guard let endpoint = URL(string: "https://api.github.com/repos/\(repositorySlug)/releases/latest") else {
            return .failed("Invalid release endpoint URL.")
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8.0
        config.timeoutIntervalForResource = 8.0
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SysPane/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failed("HTTP \(http.statusCode)")
            }
            guard let release = parseLatestRelease(data) else {
                return .failed("Invalid release response.")
            }
            if isNewer(remoteTag: release.tagName, currentVersion: currentVersion) {
                return .updateAvailable(release)
            }
            return .upToDate(current: currentVersion)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func numericComponents(from raw: String) -> [Int] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        let core = cleaned.split(separator: "-", maxSplits: 1).first.map(String.init) ?? cleaned
        return core.split(separator: ".").compactMap { Int($0) }
    }
}
