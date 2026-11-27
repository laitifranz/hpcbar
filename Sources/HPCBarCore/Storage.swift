import Foundation

/// What survives between launches, so the menu has content before any request
/// and a relaunch does not trigger a fresh round of requests.
public struct Cache: Codable, Sendable, Equatable {
    public var statuses: [String: ClusterStatus] = [:]
    /// Keyed by `Source.rawValue`.
    public var lastAttempt: [String: Date] = [:]

    public init() {}
}

/// Reads and writes `clusters.json` and `cache.json`.
public struct Storage: Sendable {
    public let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory
            ?? URL.applicationSupportDirectory.appending(path: "HPCBar", directoryHint: .isDirectory)
    }

    public var configURL: URL { directory.appending(path: "clusters.json") }
    public var cacheURL: URL { directory.appending(path: "cache.json") }

    /// Loads the cluster list, writing the defaults on first run.
    public func loadClusters() throws -> [Cluster] {
        if !FileManager.default.fileExists(atPath: configURL.path) {
            try write(Cluster.defaults, to: configURL)
        }
        return try JSONDecoder().decode([Cluster].self, from: Data(contentsOf: configURL))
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
