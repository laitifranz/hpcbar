import Network

/// Whether this Mac has a network. The system tells; nothing is contacted and nothing polls.
public enum Connectivity {
    /// Whether there is a network now, and again each time macOS reports a change.
    public static func updates() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let watch = Task {
                for await path in NWPathMonitor() { continuation.yield(path.status == .satisfied) }
                continuation.finish()
            }
            continuation.onTermination = { _ in watch.cancel() }
        }
    }
}
