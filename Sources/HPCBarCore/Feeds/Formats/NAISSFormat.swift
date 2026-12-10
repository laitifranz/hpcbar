import Foundation

/// NAISS flash news (https://user.naiss.se/basics/system_status/): announcements only,
/// no per-service health.
public struct NAISSFormat: FeedFormat {
    public let summary = String(localized: "Announcements from the last 14 days")
    public let matchTarget = String(localized: "announcement categories and titles")
    public let emptyText = String(localized: "No recent announcements")

    /// Announcements older than this are not shown.
    public var maxAge: TimeInterval = 14 * 86400
    public var maxItems = 3

    public init() {}

    private struct Item: Decodable {
        var title: String
        var category: String?
        var content: String?
        var updated: String
    }

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let news = try JSONDecoder().decode([Item].self, from: documents.document())
            .filter { cluster.matches($0.category ?? "") || cluster.matches($0.title) }
            .compactMap { item -> NewsItem? in
                guard let date = parseISODate(item.updated), now.timeIntervalSince(date) <= maxAge else { return nil }
                return NewsItem(title: item.title, body: item.content ?? "", date: date)
            }
            .sorted { $0.date > $1.date }
        return ClusterStatus(news: Array(news.prefix(maxItems)), fetchedAt: now)
    }
}
