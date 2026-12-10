import Foundation

/// The incident feed of one system of the Digital Research Alliance of Canada
/// (https://status.alliancecan.ca/): an Atom document with the incidents and planned outages
/// of that system. There is one feed per system and none for all of them, so every system is
/// a site of its own.
///
/// The feed carries no health, and does not say whether an incident is over.
public struct AllianceFormat: FeedFormat {
    public let summary = String(localized: "Incidents from the last 14 days")
    public let matchTarget = String(localized: "incident titles")
    public let emptyText = String(localized: "No recent incidents")

    /// Incidents older than this are not shown.
    public var maxAge: TimeInterval = 14 * 86400
    public var maxItems = 3

    public init() {}

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        var maintenances: [Maintenance] = []
        var news: [NewsItem] = []
        for entry in try XMLFeed(documents.document(), root: "feed", item: "entry").items {
            // Times have no zone; the feed's own timestamp is in UTC, so these are assumed to be too.
            guard let title = entry["title"], cluster.matches(title),
                let published = entry["published"].flatMap(Self.date)
            else { continue }
            if published > now {
                // Assumed: the fixtures hold nothing in the future. An entry dated ahead can only
                // be planned work, and `updated`, the time of an incident's last change, is
                // then read as its end. It is `None` when there was no change.
                let end = entry["updated"].flatMap(Self.date).flatMap { $0 > published ? $0 : nil }
                maintenances.append(
                    Maintenance(title: title, start: published, end: end, url: entry["link"].flatMap(URL.init))
                )
            } else if now.timeIntervalSince(published) <= maxAge {
                news.append(NewsItem(title: title, body: plainText(html: entry["content"] ?? ""), date: published))
            }
        }
        return ClusterStatus(
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: Array(news.sorted { $0.date > $1.date }.prefix(maxItems)),
            fetchedAt: now
        )
    }

    /// Parses `2026-11-24 12:30` as UTC.
    static func date(_ string: String) -> Date? {
        parseUTCDate(string + ":00")
    }
}
