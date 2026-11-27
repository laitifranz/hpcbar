import Foundation

public enum CertificateValidity: Sendable, Equatable {
    case forever
    case until(Date)
}

/// Reads the expiry of an SSH certificate. Entirely local: no network request.
public enum CertificateInspector {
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-L", "-f", expanded]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return parseValidity(String(decoding: data, as: UTF8.self))
        } catch {
            return nil
        }
    }
}
