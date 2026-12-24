//
//  ProcessRunnerTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Process runner")
struct ProcessRunnerTests {
    @Test("Output and status are returned, with stderr included")
    func capturesOutput() throws {
        let result = try ProcessRunner.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"])
        #expect(result.status == 3)
        #expect(result.output.contains("out"))
        #expect(result.output.contains("err"))
    }

    @Test("runChecked throws with the tool name and output on failure")
    func checkedThrows() {
        #expect {
            try ProcessRunner.runChecked("/bin/sh", ["-c", "echo boom; exit 1"])
        } throws: { error in
            let failure = error as? ProcessRunner.Failure
            return failure?.tool == "sh" && failure?.output == "boom"
        }
    }

    @Test("Large output does not deadlock")
    func largeOutput() throws {
        let result = try ProcessRunner.run("/bin/sh", ["-c", "head -c 1000000 /dev/zero | tr '\\\\0' a"])
        #expect(result.status == 0)
        #expect(result.output.count == 1_000_000)
    }
}
