import Foundation

/// The format of a site whose own feed can miss maintenance that another feed announces, such as
/// a portal that lists the maintenance of the systems it allocates.
///
/// `FeedClient` hands over the site's documents (its feed's or its fallback's) followed by the
/// supplement's, one per request of the supplement, or one empty document per request when the
/// supplement could not be read. The last `supplementCount` documents are therefore the
/// supplement's, whatever the site's own feed returned.
///
/// To the user the site is its own feed: announcements and every text are its own, and what is
/// wrong with it is what an error says. The supplement adds the maintenance windows the site's
/// feed does not already have, and its health when the site's feed tells none for the cluster:
/// a site that publishes health knows better than the portal. Anything wrong with the supplement
/// is passed over in silence.
struct SupplementedFormat: FeedFormat {
    let primary: any FeedFormat
    let supplement: any FeedFormat
    /// How many documents at the end are the supplement's.
    let supplementCount: Int

    /// A supplement window that starts this close to one of the site's own is taken to be the same
    /// event, announced twice, and only the site's own is kept.
    static let sameEventWindow: TimeInterval = 60 * 60

    var summary: String { primary.summary }
    var matchTarget: String { primary.matchTarget }
    var emptyText: String { primary.emptyText }

    func requests(for feed: URL) -> [URL] { primary.requests(for: feed) }

    func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        // Documents without the supplement's are read as the site's own, so that a site's error
        // stays its own also then.
        let split = documents.count > supplementCount
        let own = split ? Array(documents.dropLast(supplementCount)) : documents
        var status = try primary.parse(own, for: cluster, now: now)
        guard split, let extra = try? supplement.parse(Array(documents.suffix(supplementCount)), for: cluster, now: now)
        else { return status }

        if status.services.isEmpty { status.services = extra.services }
        let added = extra.maintenances.filter { window in
            !status.maintenances.contains { abs($0.start.timeIntervalSince(window.start)) < Self.sameEventWindow }
        }
        if !added.isEmpty { status.maintenances = (status.maintenances + added).sorted { $0.start < $1.start } }
        return status
    }
}
