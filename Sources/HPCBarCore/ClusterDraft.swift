import Foundation

/// A cluster as it is typed in the editor: every field is the text of a form control.
public struct ClusterDraft: Sendable, Equatable {
    public var name: String
    /// A `Site.id`, or nil for a cluster without a status page.
    public var site: String?
    /// Comma-separated patterns.
    public var match: String
    public var statusPage: String
    public var certificate: String
    public var sshHost: String
    public var isEnabled: Bool

    /// The fields of `original`, or those of a new cluster at the catalog's first site.
    public init(editing original: Cluster?, catalog: Catalog) {
        let site = original.map(\.site) ?? catalog.sites.first?.id
        name = original?.name ?? ""
        self.site = site
        match = original?.match.joined(separator: ", ") ?? ""
        statusPage =
            original.map { $0.statusPage?.absoluteString ?? "" }
            ?? catalog.site(site)?.statusPage.absoluteString ?? ""
        certificate = original?.certificate ?? ""
        isEnabled = original?.isEnabled ?? true
        sshHost = original?.sshHost ?? ""
    }

    /// The cluster these fields describe. Blank fields become nil.
    public var cluster: Cluster {
        let name = name.trimmingCharacters(in: .whitespaces)
        let patterns = match.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let page = statusPage.trimmingCharacters(in: .whitespaces)
        let path = certificate.trimmingCharacters(in: .whitespaces)
        let host = sshHost.trimmingCharacters(in: .whitespaces)
        return Cluster(
            name: name,
            site: site,
            // With no pattern, fall back to the name rather than matching the whole feed.
            match: patterns.isEmpty && !name.isEmpty ? [name] : patterns,
            statusPage: page.isEmpty ? nil : URL(string: page),
            certificate: path.isEmpty ? nil : path,
            sshHost: host.isEmpty ? nil : host,
            isEnabled: isEnabled
        )
    }

    /// Call after `site` changed from `old`: the status page follows the new site's own page,
    /// unless the user typed a different one.
    public mutating func followStatusPage(from old: String?, in catalog: Catalog) {
        let previous = catalog.site(old)?.statusPage.absoluteString
        if statusPage.isEmpty || statusPage == previous {
            statusPage = catalog.site(site)?.statusPage.absoluteString ?? ""
        }
    }

    /// Stores a chosen certificate file, with the home folder written as `~`.
    public mutating func setCertificate(file: URL, home: URL = .homeDirectory) {
        let path = file.path(percentEncoded: false)
        let homePath = home.path(percentEncoded: false).trimmingSuffix("/")
        certificate = path.hasPrefix(homePath + "/") ? "~" + path.dropFirst(homePath.count) : path
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
