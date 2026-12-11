import Foundation

/// The format of a site that publishes the same status twice, at two addresses: it reads what
/// the site's feed returned, or what its fallback feed returned when the feed could not be read.
///
/// `FeedClient` requests the fallback only after the feed failed, so the documents are those of
/// one or the other. Which one is told from the documents themselves: they are read as the
/// feed's, and as the fallback's when that fails. To the user the site is its feed: the
/// fallback is expected to tell the same, and the texts are the feed's.
struct FallbackFormat: FeedFormat {
    let primary: any FeedFormat
    let fallback: any FeedFormat

    var summary: String { primary.summary }
    var matchTarget: String { primary.matchTarget }
    var emptyText: String { primary.emptyText }

    func requests(for feed: URL) -> [URL] { primary.requests(for: feed) }

    func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        do {
            return try primary.parse(documents, for: cluster, now: now)
        } catch {
            // What is wrong with the feed is what the user is told, also when the documents
            // are not the fallback's either.
            guard let status = try? fallback.parse(documents, for: cluster, now: now) else { throw error }
            return status
        }
    }
}
