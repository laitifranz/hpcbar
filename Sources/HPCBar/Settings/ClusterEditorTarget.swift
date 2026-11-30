import HPCBarCore

/// What the editor sheet is working on: an existing cluster, or a new one when `original` is nil.
struct ClusterEditorTarget: Identifiable {
    var original: Cluster?
    var id: String { original?.name ?? "" }
}
