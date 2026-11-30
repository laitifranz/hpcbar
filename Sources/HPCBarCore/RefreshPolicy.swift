import Foundation

/// Decides when a feed may be requested again. All network access goes
/// through this, so no view can cause a request on its own.
public struct RefreshPolicy: Sendable, Equatable {
    /// Time between automatic refreshes of one feed.
    public var interval: TimeInterval
    /// Shortest gap allowed between requests when the user presses refresh.
    public var manualMinimum: TimeInterval
    /// Upper bound for the back-off applied after consecutive failures.
    public var maxBackoff: TimeInterval

    public init(
        interval: TimeInterval = 15 * 60, manualMinimum: TimeInterval = 2 * 60, maxBackoff: TimeInterval = 2 * 3600
    ) {
        self.interval = interval
        self.manualMinimum = manualMinimum
        self.maxBackoff = maxBackoff
    }

    /// The wait required after the last attempt before the next request.
    public func wait(failures: Int, manual: Bool) -> TimeInterval {
        if manual { return manualMinimum }
        // Each consecutive failure doubles the wait: with an interval of 30 minutes, 30 min, 1 h, 2 h.
        let factor = pow(2, Double(min(max(failures, 0), 16)))
        return min(interval * factor, max(maxBackoff, interval))
    }

    public func shouldFetch(lastAttempt: Date?, failures: Int, manual: Bool, now: Date) -> Bool {
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= wait(failures: failures, manual: manual)
    }

    /// From when pressing refresh causes a request again. Nil when it does already.
    public func nextManualRefresh(after lastAttempt: Date?, now: Date) -> Date? {
        guard let lastAttempt else { return nil }
        let next = lastAttempt.addingTimeInterval(manualMinimum)
        return next > now ? next : nil
    }

    /// Whether what was read at `fetchedAt` is too old to act on: two refreshes were missed.
    /// The menu and the `hpcbar` command share this, so they agree on what is out of date.
    public func isOutdated(_ fetchedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(fetchedAt) > 2 * interval
    }
}
