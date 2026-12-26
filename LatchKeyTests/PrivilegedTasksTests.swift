//
//  PrivilegedTasksTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@MainActor
@Suite("Privileged hosts write")
struct PrivilegedTasksTests {
    /// Runs the generated root script as the current user, with `/private/etc` redirected to a temp
    /// folder, and returns what ended up in the "hosts" file.
    private func runHostsScript(writing contents: String) throws -> String {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-hosts-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let script = try PrivilegedTasks.writeHostsCommand(contents)
            .replacingOccurrences(of: "/private/etc", with: folder.path(percentEncoded: false))
            .replacingOccurrences(of: "/usr/bin/dscacheutil -flushcache", with: "true")
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        // No temp file may be left behind next to the hosts file.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(leftovers == ["hosts"])
        return try String(contentsOf: folder.appending(path: "hosts"), encoding: .utf8)
    }

    @Test("The script writes the hosts contents byte for byte")
    func writesExactContents() throws {
        let hosts = HostsFile.applying(ipAddress: "10.0.0.5", portal: Server.defaultPortal, to: "127.0.0.1\tlocalhost\n")
        #expect(try runHostsScript(writing: hosts) == hosts)
    }

    @Test("Shell syntax in the contents is written literally, never executed")
    func doesNotExpandContents() throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: "latchkey-pwned-\(UUID().uuidString)")
        let path = marker.path(percentEncoded: false)
        let hostile = "# $(touch \(path)) `touch \(path)` ${HOME}\nLATCHKEY_HOSTS_EOF\ntouch \(path)\n"
        #expect(try runHostsScript(writing: hostile) == hostile)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test("The script never uses a fixed temp file in /tmp")
    func usesPrivateTempFile() throws {
        let script = try PrivilegedTasks.writeHostsCommand("127.0.0.1\tlocalhost\n")
        #expect(!script.contains("/tmp/"))
        #expect(script.contains("mktemp /private/etc/"))
    }

    @Test("Invalid addresses are refused before any root script runs")
    func refusesInvalidEntry() async {
        await #expect(throws: PrivilegedTasks.TaskError.self) {
            try await PrivilegedTasks.applyHostsEntry(ipAddress: "1.2.3.4\ntouch /tmp/x", portal: Server.defaultPortal)
        }
        await #expect(throws: PrivilegedTasks.TaskError.self) {
            try await PrivilegedTasks.applyHostsEntry(ipAddress: "1.2.3.4", portal: "evil\"portal.net")
        }
        // macOS ignores hosts lines that start with a hostname, so only an IP address may be written.
        await #expect(throws: PrivilegedTasks.TaskError.self) {
            try await PrivilegedTasks.applyHostsEntry(ipAddress: "realm.example.com", portal: Server.defaultPortal)
        }
        await #expect(throws: PrivilegedTasks.TaskError.self) {
            try await PrivilegedTasks.applyHostsEntry(
                ipAddress: "1.2.3.4", portal: Server.defaultPortal, hostname: "x\ntouch /tmp/x"
            )
        }
    }

    /// Regression test: a `-p ssl` (TLS-only) trust setting made the game reject the server certificate
    /// with ERROR_DENIED, because the game does not evaluate it under Apple's SSL policy.
    @Test("CA trust is a root trust with no policy constraint")
    func trustHasNoPolicyConstraint() {
        let arguments = PrivilegedTasks.trustArguments(keychain: "/tmp/login.keychain-db", certificatePath: "/tmp/ca.pem")
        #expect(arguments == ["add-trusted-cert", "-r", "trustRoot", "-k", "/tmp/login.keychain-db", "/tmp/ca.pem"])
        #expect(!arguments.contains("-p"))
    }
}
