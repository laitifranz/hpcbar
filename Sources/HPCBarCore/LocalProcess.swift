import Foundation

/// Runs a tool on this Mac until it exits, or stops it when it takes too long.
///
/// The tool writes to files, not pipes. A pipe is only at its end once every process holding
/// it has closed it, and `ssh` can leave one behind that outlives it: a connection it keeps
/// open for later (`ControlPersist`) or a `ProxyCommand`. Reading such a pipe to its end
/// waits for as long as that process lives. A file is read after the tool itself has exited,
/// whoever else still holds it, and cannot fill up and stall the tool either.
enum LocalProcess {
    struct Outcome: Sendable, Equatable {
        /// The tool's exit status. Not zero when it was stopped.
        var status: Int32
        var output: Data
        var errors: Data
        /// Whether the tool was stopped because it ran longer than allowed.
        var timedOut: Bool
    }

    /// How long a tool gets to end after being asked to, before it is killed.
    static let grace: TimeInterval = 2

    /// Blocking; call it off the main thread.
    /// - Parameters:
    ///   - input: what the tool reads as its standard input. Nothing when nil.
    ///   - timeout: seconds the tool may run. It is then asked to end, and killed if it does not.
    ///   - limit: the most bytes kept of the output, and of the errors.
    /// - Returns: nil when the tool could not be started.
    static func run(
        _ executable: String, _ arguments: [String], input: Data? = nil, timeout: TimeInterval,
        limit: Int = 1 << 20
    ) -> Outcome? {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "hpcbar-run-\(UUID().uuidString)")
        do {
            // Only the user may read what the tool says: it can be a list of their jobs.
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        defer { try? files.removeItem(at: folder) }

        let outputURL = folder.appending(path: "out")
        let errorsURL = folder.appending(path: "err")
        let inputURL = folder.appending(path: "in")
        guard files.createFile(atPath: outputURL.path, contents: nil),
            files.createFile(atPath: errorsURL.path, contents: nil),
            files.createFile(atPath: inputURL.path, contents: input),
            let output = try? FileHandle(forWritingTo: outputURL),
            let errors = try? FileHandle(forWritingTo: errorsURL),
            let source = try? FileHandle(forReadingFrom: inputURL)
        else { return nil }
        defer {
            try? output.close()
            try? errors.close()
            try? source.close()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = input == nil ? FileHandle.nullDevice : source
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return nil
        }

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + grace) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                exited.wait()
            }
        }
        return Outcome(
            status: process.terminationStatus, output: read(outputURL, limit: limit),
            errors: read(errorsURL, limit: limit), timedOut: timedOut)
    }

    private static func read(_ url: URL, limit: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: limit)) ?? Data()
    }
}
