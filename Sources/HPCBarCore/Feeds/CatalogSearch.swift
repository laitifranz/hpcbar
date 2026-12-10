import Foundation

/// One heading of the list of known clusters, with the clusters under it that match a search.
public struct CatalogMatch: Sendable, Identifiable {
    /// A known cluster and the site that reports it.
    public struct Row: Sendable, Identifiable {
        public let site: Site
        public let known: KnownCluster
        public var id: String { known.id }
    }

    public let group: SiteGroup
    public let rows: [Row]
    public var id: String { group.id }

    /// What the group's sites publish, taken from the first: sites of one group share a format.
    public var summary: String { group.sites.first?.format.summary ?? "" }
}

extension Catalog {
    /// The groups with the clusters that match `query`. A group's name or country, in English or in the
    /// user's language, finds all of its clusters, and an empty query finds everything.
    public func search(_ query: String) -> [CatalogMatch] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return groups.compactMap { group in
            let wholeGroup =
                query.isEmpty || group.name.localizedStandardContains(query)
                || group.country.localizedStandardContains(query)
                || group.countryName.localizedStandardContains(query)
            let rows = group.sites.flatMap { site in
                site.clusters
                    .filter { wholeGroup || $0.name.localizedStandardContains(query) }
                    .map { CatalogMatch.Row(site: site, known: $0) }
            }
            return rows.isEmpty ? nil : CatalogMatch(group: group, rows: rows)
        }
    }
}
