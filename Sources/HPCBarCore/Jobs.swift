import Foundation

/// One of the user's Slurm jobs.
public struct Job: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// Slurm's state name, e.g. `RUNNING`, `PENDING`.
    public var state: String
    public var partition: String
    /// Running jobs: when the time limit is reached.
    public var end: Date?
    /// Pending jobs: the scheduler's estimated start, when it gives one.
    public var start: Date?
    /// Pending jobs: why Slurm has not started it, e.g. `Priority`.
    public var reason: String?

    public init(
        id: String, name: String, state: String, partition: String,
        end: Date? = nil, start: Date? = nil, reason: String? = nil
    ) {
        self.id = id
        self.name = name
        self.state = state
        self.partition = partition
        self.end = end
        self.start = start
        self.reason = reason
    }

    public var isRunning: Bool { ["RUNNING", "COMPLETING", "CONFIGURING"].contains(state) }
    public var isPending: Bool { state == "PENDING" }
}

public struct JobSnapshot: Codable, Sendable, Equatable {
    public var jobs: [Job]
    public var fetchedAt: Date

    public init(jobs: [Job], fetchedAt: Date) {
        self.jobs = jobs
        self.fetchedAt = fetchedAt
    }

    public var running: Int { jobs.count(where: \.isRunning) }
    public var pending: Int { jobs.count(where: \.isPending) }
}

/// Builds the one command HPCBar runs on a login node, and reads its output.
public enum Slurm {
    static let beginMarker = "@@HPCBAR-BEGIN@@"
    static let endMarker = "@@HPCBAR-END@@"

    /// A login shell so `squeue` is on the PATH. The markers let the parser ignore
    /// anything the login profile prints, and the end marker is only printed when
    /// `squeue` succeeded. The job name comes last because it may contain `|`.
    public static let jobsCommand =
        "bash -lc 'echo \(beginMarker); squeue --me --noheader --format=\"%i|%T|%P|%L|%S|%r|%j\" && echo \(endMarker)'"

    /// - Parameter timeZone: Slurm prints start times in the cluster's local time without a
    ///   zone. They are read in this zone, which is right when the Mac and the cluster share one.
    public static func parseJobs(_ output: String, now: Date, timeZone: TimeZone = .current) throws -> [Job] {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let begin = lines.firstIndex(of: beginMarker),
            let end = lines[begin...].firstIndex(of: endMarker)
        else {
            throw SSHError(message: "squeue did not complete")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

        let jobs = lines[(begin + 1)..<end].compactMap { line -> Job? in
            let fields = line.split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 7 else { return nil }
            var job = Job(id: fields[0], name: fields[6], state: fields[1], partition: fields[2])
            if job.isRunning {
                job.end = parseDuration(fields[3]).map { now.addingTimeInterval($0) }
            } else if job.isPending {
                job.start = formatter.date(from: fields[4])
                job.reason = ["", "None", "N/A"].contains(fields[5]) ? nil : fields[5]
            }
            return job
        }
        // Running first (soonest to finish on top), then pending (soonest to start on top), then the rest.
        return jobs.sorted { lhs, rhs in
            let rank: (Job) -> Int = { $0.isRunning ? 0 : $0.isPending ? 1 : 2 }
            let moment: (Job) -> Date = { ($0.isRunning ? $0.end : $0.start) ?? .distantFuture }
            if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
            return (moment(lhs), lhs.id) < (moment(rhs), rhs.id)
        }
    }

    /// Slurm durations: `1-02:03:04`, `02:03:04`, `03:04`. Nil for `UNLIMITED`, `INVALID`, `N/A`.
    static func parseDuration(_ text: String) -> TimeInterval? {
        var rest = Substring(text)
        var days = 0.0
        if let dash = rest.firstIndex(of: "-") {
            guard let value = Double(rest[..<dash]) else { return nil }
            days = value
            rest = rest[rest.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, !parts.contains(nil) else { return nil }
        let seconds = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return days * 86400 + seconds
    }
}

/// Whether HPCBar may open an SSH connection for a cluster right now.
public enum SSHAccess: Sendable, Equatable {
    case allowed
    /// Not allowed; the text explains why, for the menu.
    case blocked(String)

    /// Login helpers typically renew a certificate once it has under 2 hours left, signing in
    /// with a password and one-time code. Staying clear of that window means a connection made
    /// by HPCBar never causes a sign-in.
    public static let minimumCertificateLifetime: TimeInterval = 2.25 * 3600

    public static func evaluate(
        certificateConfigured: Bool, validity: CertificateValidity?, now: Date,
        minimumLifetime: TimeInterval = minimumCertificateLifetime
    ) -> SSHAccess {
        // Without a certificate there is no renewal to trigger; plain key logins are fine.
        guard certificateConfigured else { return .allowed }
        switch validity {
        case .forever:
            return .allowed
        case .until(let expiry) where expiry > now && expiry.timeIntervalSince(now) >= minimumLifetime:
            return .allowed
        case .until(let expiry) where expiry > now:
            return .blocked("Certificate expires soon. Log in to update jobs.")
        case .until:
            return .blocked("Certificate expired. Log in to update jobs.")
        case nil:
            return .blocked("Certificate not found. Log in to update jobs.")
        }
    }
}

public struct SSHError: Error, LocalizedError, Equatable {
    public var message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// Runs one command on a host through the system `ssh`, never prompting.
public enum SSH {
    /// A host alias as it appears in `~/.ssh/config`. Rejects anything that `ssh`
    /// could read as an option or that needs shell quoting.
    public static func isValidHost(_ host: String) -> Bool {
        !host.isEmpty && !host.hasPrefix("-") && host.wholeMatch(of: /[A-Za-z0-9._@-]+/) != nil
    }

    /// Blocking; call it off the main thread.
    /// - Parameter connectTimeout: seconds `ssh` waits for the connection. The whole run is
    ///   stopped 30 seconds after that at the latest, which needs the main actor to be running.
    public static func run(host: String, command: String, connectTimeout: Int = 10) throws -> String {
        let timeout = TimeInterval(connectTimeout + 30)
        guard isValidHost(host) else { throw SSHError(message: "“\(host)” is not a valid SSH host") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = [
            // BatchMode: fail instead of asking for a password, passphrase or host key confirmation.
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=\(connectTimeout)",
            "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2",
            host, command,
        ]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw SSHError(message: "ssh could not be started")
        }
        // The watchdog waits on the main actor, not on the concurrency pool: this function blocks
        // one of the pool's few threads, so with enough hosts hanging at once a watchdog waiting
        // there would never get to run.
        let box = ProcessBox(process)
        let watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(timeout))
            if !Task.isCancelled { box.terminateIfRunning() }
        }
        defer { watchdog.cancel() }

        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        let errors = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let lastLine = String(decoding: errors, as: UTF8.self)
                .split(whereSeparator: \.isNewline).last.map(String.init)
            throw SSHError(message: lastLine ?? "ssh exited with status \(process.terminationStatus)")
        }
        return String(decoding: output, as: UTF8.self)
    }

    private final class ProcessBox: @unchecked Sendable {
        private let process: Process
        init(_ process: Process) { self.process = process }
        func terminateIfRunning() {
            if process.isRunning { process.terminate() }
        }
    }
}
