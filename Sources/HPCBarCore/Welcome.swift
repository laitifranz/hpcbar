/// What the welcome window, shown once on the first launch, says about the user's clusters.
///
/// A new installation starts with `Cluster.defaults` so that the menu is not empty. They are
/// examples, not the user's clusters, and the welcome says so until they are removed or changed.
public enum Welcome {
    /// Whether `cluster` is one of the examples a new installation starts with, unchanged.
    /// An example the user edited, for instance to give it an SSH host, is theirs.
    public static func isExample(_ cluster: Cluster) -> Bool {
        Cluster.defaults.contains(cluster)
    }

    /// Whether the list holds a cluster the user chose, and not only examples.
    public static func hasOwnClusters(_ clusters: [Cluster]) -> Bool {
        clusters.contains { !isExample($0) }
    }

    /// The note under the cluster list.
    public static func note(for clusters: [Cluster]) -> String {
        let examples = clusters.count(where: isExample)
        if clusters.isEmpty {
            return String(
                localized: "Add the clusters you use. HPCBar checks only the sites of the clusters in this list.")
        }
        if examples == clusters.count {
            return examples == 1
                ? String(
                    localized:
                        "This is an example to start with. Keep the ones you use, remove the others and add your own.")
                : String(
                    localized:
                        "These are examples to start with. Keep the ones you use, remove the others and add your own."
                )
        }
        if examples > 0 {
            return examples == 1
                ? String(localized: "Remove the example you do not use.")
                : String(localized: "Remove the examples you do not use.")
        }
        return String(localized: "You can change this list at any time in Settings → Clusters.")
    }
}
