//
//  ProcessRunner.swift
//  LatchKey
//

import Foundation

/// Runs a command-line tool and collects its combined output. Used for `security`, `osascript`, `xattr`
/// and `codesign`.
///
/// Blocks until the tool exits, so call it from a background task, never the main actor.
nonisolated enum ProcessRunner {
    struct Result: Sendable {
        let status: Int32
        /// Standard output and standard error together, trimmed.
        let output: String
    }

    struct Failure: LocalizedError {
        let tool: String
        let output: String

        var errorDescription: String? { "\(tool) failed: \(output)" }
    }

    /// Runs the tool and returns its exit status and output.
    static func run(_ launchPath: String, _ arguments: [String]) throws -> Result {
        let process = Process()
        process.executableURL = URL(filePath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        // Read before waiting, so a tool that fills the pipe cannot deadlock against us.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Result(status: process.terminationStatus, output: output)
    }

    /// Runs the tool and throws `Failure` if it exits non-zero.
    static func runChecked(_ launchPath: String, _ arguments: [String]) throws {
        let result = try run(launchPath, arguments)
        guard result.status == 0 else {
            throw Failure(tool: (launchPath as NSString).lastPathComponent, output: result.output)
        }
    }
}
