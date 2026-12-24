//
//  InjectorTests.swift
//  LatchKeyTests
//

import Testing
import Foundation

/// Compiles and runs the injector's C tests (`Injector/tests/latchkey_patch_tests.c`), which exercise the
/// real key-store search and patch code against fake stores in the test program's own memory.
@Suite("Injector")
struct InjectorTests {
    private static let repositoryRoot = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let testSource = repositoryRoot.appending(path: "Injector/tests/latchkey_patch_tests.c")

    @Test("Key-store search and patching", .enabled(if: FileManager.default.fileExists(atPath: testSource.path(percentEncoded: false))))
    func injectorCTests() throws {
        let binary = FileManager.default.temporaryDirectory.appending(path: "latchkey_patch_tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: binary) }

        let compile = try run("/usr/bin/xcrun", ["clang", "-Wall", "-Werror", "-o", binary.path(percentEncoded: false),
                                                 Self.testSource.path(percentEncoded: false)])
        #expect(compile.status == 0, "clang failed:\n\(compile.output)")
        guard compile.status == 0 else { return }

        let result = try run(binary.path(percentEncoded: false), [])
        #expect(result.status == 0, "injector tests failed:\n\(result.output)")
        #expect(result.output.contains("all passed"))
    }

    private func run(_ path: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
