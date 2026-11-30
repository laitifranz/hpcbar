import Foundation

/// What survives between launches, so the menu has content before any request
/// and a relaunch does not trigger a fresh round of requests.
public struct Cache: Codable, Sendable, Equatable {
    public var statuses: [String: ClusterStatus] = [:]
    /// Keyed by `Site.id`.
    public var lastAttempt: [String: Date] = [:]
    /// Keyed by cluster name.
    public var jobs: [String: JobSnapshot] = [:]
    public var lastJobAttempt: [String: Date] = [:]

    public init() {}

    /// Tolerates caches written by older versions, so an update does not cause a round of requests.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        statuses = try values.decodeIfPresent([String: ClusterStatus].self, forKey: .statuses) ?? [:]
        lastAttempt = try values.decodeIfPresent([String: Date].self, forKey: .lastAttempt) ?? [:]
        jobs = try values.decodeIfPresent([String: JobSnapshot].self, forKey: .jobs) ?? [:]
        lastJobAttempt = try values.decodeIfPresent([String: Date].self, forKey: .lastJobAttempt) ?? [:]
    }
}

/// Reads and writes `clusters.json`, `settings.json` and `cache.json`.
public struct Storage: Sendable {
    public let directory: URL

    public init(directory: URL? = nil) {
        self.directory =
            directory
            ?? URL.applicationSupportDirectory.appending(path: "HPCBar", directoryHint: .isDirectory)
    }

    public var configURL: URL { directory.appending(path: "clusters.json") }
    public var cacheURL: URL { directory.appending(path: "cache.json") }

    /// True until the cluster list has been written once, so only on the very first launch.
    public var isNew: Bool { !FileManager.default.fileExists(atPath: configURL.path) }

    /// Loads the cluster list, writing the defaults on first run.
    public func loadClusters() throws -> [Cluster] {
        if isNew {
            try write(Cluster.defaults, to: configURL)
        }
        return try JSONDecoder().decode([Cluster].self, from: Data(contentsOf: configURL))
    }

    public func saveClusters(_ clusters: [Cluster]) throws {
        try write(clusters, to: configURL)
    }

    public var preferencesURL: URL { directory.appending(path: "settings.json") }

    /// Falls back to the defaults when the file is missing or unreadable.
    public func loadPreferences() -> Preferences {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: preferencesURL),
            let preferences = try? decoder.decode(Preferences.self, from: data)
        else { return Preferences() }
        return preferences
    }

    public func savePreferences(_ preferences: Preferences) throws {
        try write(preferences, to: preferencesURL)
    }

    public func loadCache() -> Cache {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: cacheURL), let cache = try? decoder.decode(Cache.self, from: data) else {
            return Cache()
        }
        return cache
    }

    public func saveCache(_ cache: Cache) throws {
        try write(cache, to: cacheURL)
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
