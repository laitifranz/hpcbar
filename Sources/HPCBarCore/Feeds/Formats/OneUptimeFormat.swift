import Foundation

/// The RSS feed of a OneUptime status page (https://oneuptime.com): incidents, announcements
/// and scheduled maintenance, each a titled item. The feed carries no health, and does not
/// say whether an incident is over.
public struct OneUptimeFormat: FeedFormat {
    public let summary = String(localized: "Incidents, announcements and maintenance")
    public let matchTarget = String(localized: "item titles")
    public let emptyText = String(localized: "No recent announcements")

    /// Incidents and announcements older than this are not shown.
    public var maxAge: TimeInterval = 14 * 86400
    public var maxItems = 3

    public init() {}

    /// What the title of a scheduled maintenance starts with.
    static let maintenancePrefix = "Scheduled Maintenance: "

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        var maintenances: [Maintenance] = []
        var news: [NewsItem] = []
        let windowPattern = Self.windowPattern
        for item in try XMLFeed(documents.document(), root: "rss", item: "item").items {
            guard let title = item["title"], cluster.matches(title),
                let published = item["pubDate"].flatMap(Self.date)
            else { continue }
            let body = item["description"] ?? ""
            if title.hasPrefix(Self.maintenancePrefix) {
                // The item is dated at the start of the work; only its text gives the end.
                let window = Self.window(body, matching: windowPattern)
                let start = window?.start ?? published
                guard (window?.end ?? start) > now else { continue }
                maintenances.append(
                    Maintenance(
                        title: String(title.dropFirst(Self.maintenancePrefix.count)),
                        start: start, end: window?.end, url: item["link"].flatMap(URL.init)
                    )
                )
            } else if now.timeIntervalSince(published) <= maxAge {
                news.append(NewsItem(title: title, body: body, date: published))
            }
        }
        return ClusterStatus(
            maintenances: maintenances.sorted { $0.start < $1.start },
            news: Array(news.sorted { $0.date > $1.date }.prefix(maxItems)),
            fetchedAt: now
        )
    }

    /// One for all dates: creating a formatter takes longer than reading a date with it, and a
    /// feed has over a hundred items. Every date names its time zone, so it does not matter that
    /// the Mac's can change while this one is kept.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    /// Parses `Wed, 25 Nov 2026 06:57:59 GMT`.
    static func date(_ string: String) -> Date? { dateFormatter.date(from: string) }

    typealias WindowPattern = Regex<(Substring, Substring, Substring, Substring?, Substring)>

    /// Compiled on each call, which takes far longer than matching a text: get it once per feed.
    static var windowPattern: WindowPattern {
        #/^Scheduled from (\w{3}, \d{1,2} \w{3} \d{4}) (\d{2}:\d{2})(?: UTC)? to (?:(\w{3}, \d{1,2} \w{3} \d{4}) )?(\d{2}:\d{2}) UTC/#
    }

    /// The window a maintenance text opens with: `Scheduled from Wed, 18 Nov 2026 07:00 to
    /// 15:00 UTC.` or `Scheduled from Fri, 02 Oct 2026 08:00 UTC to Sat, 03 Oct 2026 10:00 UTC.`
    static func window(
        _ text: String, matching pattern: WindowPattern = windowPattern
    ) -> (start: Date, end: Date)? {
        guard let found = text.firstMatch(of: pattern),
            let start = date("\(found.1) \(found.2):00 GMT"),
            let end = date("\(found.3 ?? found.1) \(found.4):00 GMT"),
            end > start
        else { return nil }
        return (start, end)
    }
}
