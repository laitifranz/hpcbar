import Foundation

public enum CertificateValidity: Sendable, Equatable {
    case forever
    case until(Date)
}

/// Reads the expiry of an SSH certificate. Entirely local: no network request.
public enum CertificateInspector {
    /// A `certificate` setting starting with this refers to the SSH agent instead of a file:
    /// `agent:` means any certificate in the agent, `agent:cineca` one whose details
    /// (key ID, principals, comment) contain "cineca".
    public static let agentPrefix = "agent:"

    /// Validity for a cluster's `certificate` setting: a file path or an `agent:` reference.
    public static func validity(of setting: String) -> CertificateValidity? {
        if setting.lowercased().hasPrefix(agentPrefix) {
            return validityInAgent(matching: String(setting.dropFirst(agentPrefix.count)))
        }
        return validity(ofCertificateAt: setting)
    }

    /// Something cheap to read that changes whenever the answer of `validity(of:)` can have
    /// changed, so the tools need not run again while it stays the same. For a file that is
    /// its identity, size and modification time. Nil for an `agent:` reference: what an agent
    /// holds can only be learnt by asking it.
    public static func fingerprint(of setting: String) -> String? {
        guard !setting.lowercased().hasPrefix(agentPrefix) else { return nil }
        var info = stat()
        guard stat((setting as NSString).expandingTildeInPath, &info) == 0 else { return "missing" }
        return "\(info.st_ino) \(info.st_size) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)"
    }

    /// Extracts the validity from `ssh-keygen -L` output, e.g.
    /// `Valid: from 2026-11-27T09:12:00 to 2026-11-27T21:13:00` (local time).
    public static func parseValidity(_ output: String, timeZone: TimeZone = .current) -> CertificateValidity? {
        guard let line = output.split(separator: "\n").first(where: { $0.contains("Valid:") }) else { return nil }
        if line.contains("forever") { return .forever }
        guard let match = line.firstMatch(of: /(?:to|before) (\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})/) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: String(match.1)).map(CertificateValidity.until)
    }

    /// Runs `ssh-keygen -L` on the certificate. Returns nil if the file is missing or unreadable.
    public static func validity(ofCertificateAt path: String) -> CertificateValidity? {
        let expanded = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: expanded) else { return nil }
        return run("/usr/bin/ssh-keygen", ["-L", "-f", expanded]).flatMap { parseValidity($0) }
    }

    /// The certificate lines among the keys an agent lists (`ssh-add -L`).
    static func certificateLines(inAgentListing listing: String) -> [String] {
        listing.split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { $0.split(separator: " ").first?.hasSuffix("-cert-v01@openssh.com") == true }
    }

    /// Picks the longest-lived certificate whose `ssh-keygen -L` description contains `pattern`.
    static func bestValidity(amongDescriptions descriptions: [String], matching pattern: String) -> CertificateValidity?
    {
        let pattern = pattern.trimmingCharacters(in: .whitespaces)
        return
            descriptions
            .filter { pattern.isEmpty || $0.localizedCaseInsensitiveContains(pattern) }
            .compactMap { parseValidity($0) }
            .max { lhs, rhs in
                switch (lhs, rhs) {
                case (.forever, _): false
                case (_, .forever): true
                case (.until(let a), .until(let b)): a < b
                }
            }
    }

    /// Looks through the certificates loaded in the SSH agent.
    public static func validityInAgent(matching pattern: String) -> CertificateValidity? {
        guard let listing = run("/usr/bin/ssh-add", ["-L"]) else { return nil }
        let descriptions = certificateLines(inAgentListing: listing).compactMap { line in
            run("/usr/bin/ssh-keygen", ["-L", "-f", "-"], input: line + "\n")
        }
        return bestValidity(amongDescriptions: descriptions, matching: pattern)
    }

    /// Runs a local tool and returns its standard output, or nil if it could not be started.
    private static func run(_ executable: String, _ arguments: [String], input: String? = nil) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let stdin = Pipe()
        process.standardInput = input == nil ? FileHandle.nullDevice : stdin
        do {
            try process.run()
        } catch {
            return nil
        }
        if let input {
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

/// Remembers what each `certificate` setting said, so that `ssh-keygen` and `ssh-add` run when
/// the answer can have changed and not on every tick of the background loop.
public struct CertificateCache: Sendable {
    private struct Entry: Sendable {
        var validity: CertificateValidity?
        var fingerprint: String?
        var checkedAt: Date
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    /// What `setting` said when it was last inspected.
    public func validity(of setting: String) -> CertificateValidity? { entries[setting]?.validity }

    /// Whether `setting` has to be inspected again.
    ///
    /// With a fingerprint (see `CertificateInspector.fingerprint(of:)`) that is exactly when
    /// the fingerprint changed. Without one, when the last answer is older than `maxAge`.
    public func needsCheck(_ setting: String, fingerprint: String?, now: Date, maxAge: TimeInterval) -> Bool {
        guard let entry = entries[setting] else { return true }
        if fingerprint != nil || entry.fingerprint != nil { return fingerprint != entry.fingerprint }
        let age = now.timeIntervalSince(entry.checkedAt)
        // A negative age means the clock was set back; the answer is then of unknown age.
        return age < 0 || age >= maxAge
    }

    /// `fingerprint` must have been read before the inspection that gave `validity`, so that a
    /// change in between is noticed the next time.
    public mutating func record(
        _ validity: CertificateValidity?, for setting: String, fingerprint: String?, now: Date
    ) {
        entries[setting] = Entry(validity: validity, fingerprint: fingerprint, checkedAt: now)
    }

    /// Forgets every setting not in `settings`.
    public mutating func keep(only settings: Set<String>) {
        entries = entries.filter { settings.contains($0.key) }
    }
}
