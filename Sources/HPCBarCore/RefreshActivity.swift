import Foundation

/// What a refresh is still waiting for, so the menu can say where the time goes instead of
/// only showing a spinner.
public struct RefreshActivity: Equatable, Sendable {
    /// One request that has not answered yet.
    public struct Waiting: Equatable, Sendable, Identifiable {
        /// A `Site.id` for a feed, a cluster name for jobs.
        public var id: String
        /// What the user calls it.
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// The status feeds still being downloaded, in catalog order.
    public private(set) var feeds: [Waiting] = []
    /// The clusters whose login node has not answered `squeue` yet, in menu order.
    public private(set) var jobs: [Waiting] = []

    public init() {}

    public var isEmpty: Bool { feeds.isEmpty && jobs.isEmpty }

    public mutating func startFeeds(_ waiting: [Waiting]) { feeds = waiting }

    public mutating func finishFeed(_ id: String) { feeds.removeAll { $0.id == id } }

    public mutating func startJobs(_ waiting: [Waiting]) { jobs = waiting }

    public mutating func finishJobs(_ id: String) { jobs.removeAll { $0.id == id } }
}
