import Foundation

/// The `hpcbar` command: reads what the app saved and prints it. It never contacts a status
/// page or a cluster, so scripts and agents can call it as often as they like.
public enum CommandLineTool {
    public struct Result: Sendable, Equatable {
        public var output: String
        public var error: String
        public var exitCode: Int32

        public init(output: String = "", error: String = "", exitCode: Int32 = 0) {
            self.output = output
            self.error = error
            self.exitCode = exitCode
        }
    }

    public static let usage = """
        hpcbar: the status of your HPC clusters, as HPCBar last saved it.

        It only reads HPCBar's saved data. It never contacts a status page or a cluster.

        Usage:
          hpcbar status [<cluster>] [--json]
              The clusters shown in HPCBar, or one of them.
          hpcbar check <cluster> [--no-maintenance-within <time>]
              Is this a good moment to submit work? Prints one line; the answer is the exit code.
              <time> is a number and a unit: 90m, 24h, 2d.
          hpcbar help

        Exit codes of check:
          0  ready
          1  the cluster is degraded or worse
          2  maintenance is running, or starts within the given time
          3  unknown: no such cluster, or the status is out of date (HPCBar not running, or paused)

        Health is one of: ok, degraded, major, down. Some sites publish no health; it is then absent.
        """

    /// Runs the command for `arguments` (without the program name).
    public static func run(_ arguments: [String], storage: Storage = Storage(), now: Date = .now) -> Result {
        var arguments = arguments
        guard let command = arguments.first else { return Result(output: usage) }
        arguments.removeFirst()
        switch command {
        case "help", "--help", "-h":
            return Result(output: usage)
        case "status":
            return status(arguments, storage: storage, now: now)
        case "check":
            return check(arguments, storage: storage, now: now)
        default:
            return Result(error: "hpcbar: unknown command “\(command)”. Try: hpcbar help", exitCode: 64)
        }
    }

    // MARK: - Commands

    private static func status(_ arguments: [String], storage: Storage, now: Date) -> Result {
        var arguments = arguments
        let json = arguments.contains("--json")
        arguments.removeAll { $0 == "--json" }
        guard arguments.count <= 1, arguments.allSatisfy({ !$0.hasPrefix("-") }) else {
            return Result(error: "Usage: hpcbar status [<cluster>] [--json]", exitCode: 64)
        }
        var report: StatusReport
        switch load(storage, now: now) {
        case .success(let loaded): report = loaded
        case .failure(let problem): return Result(error: "hpcbar: \(problem.message)", exitCode: 3)
        }
        if let name = arguments.first {
            guard let entry = report.entry(named: name) else { return unknownCluster(name, in: report) }
            report.clusters = [entry]
        }
        return Result(output: json ? encode(report) : table(report, now: now))
    }

    private static func check(_ arguments: [String], storage: Storage, now: Date) -> Result {
        var arguments = arguments
        var window: TimeInterval = 0
        if let index = arguments.firstIndex(of: "--no-maintenance-within") {
            guard arguments.indices.contains(index + 1), let parsed = duration(arguments[index + 1]) else {
                return Result(
                    error: "hpcbar: --no-maintenance-within needs a time such as 90m, 24h or 2d", exitCode: 64)
            }
            window = parsed
            arguments.removeSubrange(index...(index + 1))
        }
        guard arguments.count == 1, let name = arguments.first, !name.hasPrefix("-") else {
            return Result(error: "Usage: hpcbar check <cluster> [--no-maintenance-within <time>]", exitCode: 64)
        }
        switch load(storage, now: now) {
        case .failure(let problem):
            return Result(output: problem.message, exitCode: ClusterCheck.unknown("").exitCode)
        case .success(let report):
            guard let entry = report.entry(named: name) else { return unknownCluster(name, in: report) }
            let answer = ClusterCheck(entry, maintenanceWithin: window, now: now)
            return Result(output: answer.message, exitCode: answer.exitCode)
        }
    }

    // MARK: - Reading

    private struct Problem: Error {
        var message: String
    }

    /// Reads the saved files. Unlike the app, it never writes: a missing cluster list is
    /// reported, not created.
    private static func load(_ storage: Storage, now: Date) -> Swift.Result<StatusReport, Problem> {
        guard let data = try? Data(contentsOf: storage.configURL) else {
            return .failure(Problem(message: "HPCBar has no saved clusters yet. Open HPCBar once first."))
        }
        guard let clusters = try? JSONDecoder().decode([Cluster].self, from: data) else {
            return .failure(Problem(message: "\(storage.configURL.path) could not be read."))
        }
        return .success(
            StatusReport(
                clusters: clusters, cache: storage.loadCache(), preferences: storage.loadPreferences(), now: now))
    }

    private static func unknownCluster(_ name: String, in report: StatusReport) -> Result {
        let known = report.clusters.map(\.name).joined(separator: ", ")
        return Result(
            error: "hpcbar: no cluster named “\(name)” is shown in HPCBar. Shown: \(known.isEmpty ? "none" : known)",
            exitCode: 3)
    }

    // MARK: - Output

    /// `90m`, `24h`, `2d`; a bare number is hours.
    static func duration(_ text: String) -> TimeInterval? {
        let units: [Character: TimeInterval] = ["m": 60, "h": 3600, "d": 86400]
        guard let last = text.last else { return nil }
        let (digits, unit) = units[last].map { (String(text.dropLast()), $0) } ?? (text, 3600)
        guard let value = Double(digits), value >= 0 else { return nil }
        return value * unit
    }

    static func encode(_ report: StatusReport) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return (try? String(decoding: encoder.encode(report), as: UTF8.self)) ?? "{}"
    }

    private static func table(_ report: StatusReport, now: Date) -> String {
        guard !report.clusters.isEmpty else { return "No clusters are shown in HPCBar." }
        let rows = report.clusters.map { entry -> [String] in
            var maintenance = "-"
            if entry.maintenanceInProgress {
                maintenance = "in progress"
            } else if let next = entry.nextMaintenance {
                maintenance = next.start.formatted(.iso8601)
            }
            let jobs = entry.jobs.map { "\($0.running) running, \($0.pending) pending" } ?? "-"
            let updated = entry.updatedAt.map { age(now.timeIntervalSince($0)) + " ago" } ?? "-"
            return [entry.name, entry.health ?? "-", maintenance, jobs, updated + (entry.stale ? " (stale)" : "")]
        }
        let header = ["CLUSTER", "HEALTH", "MAINTENANCE", "JOBS", "UPDATED"]
        let widths = header.indices.map { column in ([header] + rows).map { $0[column].count }.max() ?? 0 }
        let lines = ([header] + rows).map { row in
            zip(row, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }
                .joined(separator: "  ").trimmingCharacters(in: .whitespaces)
        }
        return (lines + (report.paused ? ["", "Updates are paused in HPCBar."] : [])).joined(separator: "\n")
    }

    private static func age(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 48 * 60 { return "\(minutes / 60)h" }
        return "\(minutes / 1440)d"
    }
}
