import Foundation
import Testing

@testable import HPCBarCore

/// These start `/bin/sh` and nothing else: no network, no SSH.
@Suite struct LocalProcessTests {
    private func shell(_ script: String, input: String? = nil, timeout: TimeInterval = 10, limit: Int = 1 << 20)
        -> LocalProcess.Outcome?
    {
        LocalProcess.run("/bin/sh", ["-c", script], input: input.map { Data($0.utf8) }, timeout: timeout, limit: limit)
    }

    @Test func givesOutputErrorsAndStatus() throws {
        let outcome = try #require(shell("echo out; echo err >&2; exit 3"))
        #expect(String(decoding: outcome.output, as: UTF8.self) == "out\n")
        #expect(String(decoding: outcome.errors, as: UTF8.self) == "err\n")
        #expect(outcome.status == 3)
        #expect(!outcome.timedOut)
    }

    @Test func passesInput() throws {
        let outcome = try #require(shell("cat", input: "certificate line\n"))
        #expect(String(decoding: outcome.output, as: UTF8.self) == "certificate line\n")
    }

    @Test func aToolThatCannotBeStartedGivesNothing() {
        #expect(LocalProcess.run("/nonexistent/tool", [], timeout: 1) == nil)
    }

    /// What `ssh` does when it leaves a connection open for later: the tool is gone, and
    /// something it started still holds its output and errors.
    @Test func doesNotWaitForWhatTheToolLeavesBehind() throws {
        let start = Date.now
        let outcome = try #require(shell("sleep 20 & echo done"))
        #expect(String(decoding: outcome.output, as: UTF8.self) == "done\n")
        #expect(outcome.status == 0)
        #expect(Date.now.timeIntervalSince(start) < 10)
    }

    @Test func stopsAToolThatTakesTooLong() throws {
        let start = Date.now
        let outcome = try #require(shell("exec sleep 20", timeout: 0.5))
        #expect(outcome.timedOut)
        #expect(outcome.status != 0)
        #expect(Date.now.timeIntervalSince(start) < 10)
    }

    @Test func killsAToolThatIgnoresBeingAskedToEnd() throws {
        let start = Date.now
        let outcome = try #require(shell("trap '' TERM; while :; do sleep 1; done", timeout: 0.5))
        #expect(outcome.timedOut)
        #expect(Date.now.timeIntervalSince(start) < 10)
    }

    @Test func keepsNoMoreOutputThanTheLimit() throws {
        let outcome = try #require(shell("head -c 100000 /dev/zero", limit: 1000))
        #expect(outcome.output.count == 1000)
        #expect(outcome.status == 0)
    }
}

@Suite struct SSHOutcomeTests {
    private func outcome(status: Int32, output: String = "", errors: String = "", timedOut: Bool = false)
        -> LocalProcess.Outcome
    {
        LocalProcess.Outcome(
            status: status, output: Data(output.utf8), errors: Data(errors.utf8), timedOut: timedOut)
    }

    @Test func successGivesTheOutput() throws {
        #expect(try SSH.output(of: outcome(status: 0, output: "jobs\n", errors: "banner\n"), timeout: 40) == "jobs\n")
    }

    @Test func failureGivesTheLastLineSSHPrinted() {
        #expect(throws: SSHError(message: "Permission denied (publickey).")) {
            try SSH.output(
                of: outcome(status: 255, errors: "Warning: something\nPermission denied (publickey).\n"), timeout: 40)
        }
        #expect(throws: SSHError(message: "ssh exited with status 255")) {
            try SSH.output(of: outcome(status: 255), timeout: 40)
        }
    }

    @Test func aStoppedRunSaysHowLongItWasGiven() {
        #expect(throws: SSHError(message: "ssh did not finish within 40 seconds")) {
            try SSH.output(of: outcome(status: 15, errors: "half a line", timedOut: true), timeout: 40)
        }
    }
}
