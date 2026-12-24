//
//  PrivilegedTasks.swift
//  LatchKey
//

import Foundation

/// Changes to the system that need the user's approval: editing `/etc/hosts` (administrator password via
/// `osascript`) and trusting a server's CA in the login keychain (macOS's own trust dialog).
///
/// Each of these waits for the user to answer a system dialog, so the public operations are `async` and
/// do their blocking work on a background thread; calling them never freezes LatchKey's window.
nonisolated enum PrivilegedTasks {
    enum TaskError: LocalizedError {
        case cancelled
        case scriptFailed(String)
        case invalidHostsEntry

        var errorDescription: String? {
            switch self {
            case .cancelled:
                "Administrator permission was not granted."
            case .scriptFailed(let message):
                message
            case .invalidHostsEntry:
                "The server address or portal is not a valid IP address or hostname, so the hosts file was not changed."
            }
        }
    }

    // MARK: - Reading state (no privileges needed; /etc/hosts is world-readable)

    static func readHostsFile() -> String {
        (try? String(contentsOfFile: HostsFile.path, encoding: .utf8)) ?? ""
    }

    /// Whether `/etc/hosts` already points `portal` at the server, so launching needs no prompt.
    static func hostsAlreadyMaps(address: String, portal: String) -> Bool {
        HostsFile.alreadyMaps(address: address, portal: portal, in: readHostsFile())
    }

    // MARK: - Hosts (needs administrator rights)

    /// Points `/etc/hosts` at a server. Shows one password prompt.
    static func applyHostsEntry(address: String, portal: String) async throws {
        // Checked again here, right before running as root, so a hand-edited servers.json cannot smuggle
        // shell syntax into the script even if it bypassed the editor's validation.
        guard Server.isIPAddress(address) || Server.isHostname(address),
              portal.contains("."), Server.isHostname(portal)
        else { throw TaskError.invalidHostsEntry }
        try await inBackground {
            let newHosts = HostsFile.applying(address: address, portal: portal, to: readHostsFile())
            try runPrivileged(try writeHostsCommand(newHosts))
        }
    }

    /// Removes LatchKey's hosts block. Shows one password prompt. Used when a server is deleted.
    static func removeHostsEntry() async throws {
        try await inBackground {
            let newHosts = HostsFile.removingBlock(from: readHostsFile())
            try runPrivileged(try writeHostsCommand(newHosts))
        }
    }

    // MARK: - Certificate trust (login keychain, native trust dialog)

    /// Trusts a CA certificate as a root in the user's login keychain, for TLS server authentication only.
    ///
    /// `-p ssl` limits the trust setting to the SSL policy, so the CA cannot be used to vouch for code
    /// signing, email or other purposes. Re-running it replaces any earlier, broader trust setting.
    ///
    /// This is deliberately not wrapped in `osascript`: `security add-trusted-cert` changes the user's
    /// trust settings, which macOS confirms with its own SecurityAgent dialog. That dialog can only
    /// appear for a directly-launched command, which is why the System-keychain (`-d`) form fails with
    /// "no user interaction was possible". The dialog appears only when the trust setting actually
    /// changes, so repeat launches of an already-trusted server are silent.
    static func trustCertificate(at path: String) async throws {
        let keychain = loginKeychainPath
        let result = try await inBackground {
            try runUnprivilegedResult(
                "/usr/bin/security",
                ["add-trusted-cert", "-r", "trustRoot", "-p", "ssl", "-k", keychain, path]
            )
        }
        if result.status != 0 {
            if result.status == 128 { throw TaskError.cancelled } // user dismissed the trust dialog
            throw TaskError.scriptFailed(result.output.isEmpty ? "Could not trust the certificate." : result.output)
        }
    }

    /// Stops trusting a CA certificate. Best-effort; used when a server is deleted or its CA replaced.
    /// macOS confirms the change with its own dialog.
    static func untrustCertificate(at path: String) async {
        _ = try? await inBackground {
            try runUnprivilegedResult("/usr/bin/security", ["remove-trusted-cert", path])
        }
    }

    private static var loginKeychainPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Keychains/login.keychain-db", directoryHint: .notDirectory)
            .path(percentEncoded: false)
    }

    // MARK: - Shell fragments

    /// The root shell script that replaces `/etc/hosts` with `contents`.
    ///
    /// The new file is created with `mktemp` inside `/private/etc`, which only root can write to, and then
    /// renamed over the hosts file. A fixed name in the world-writable `/tmp` would let another local user
    /// pre-create or symlink the file and end up owning or redirecting the write. The heredoc marker is
    /// random and quoted, so the contents are never expanded or executed by the shell.
    static func writeHostsCommand(_ contents: String) throws -> String {
        let marker = "LATCHKEY_EOF_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        // The marker on a line of its own would end the heredoc early. A random marker makes that
        // practically impossible; refuse outright rather than rely on it.
        guard !contents.contains(marker) else { throw TaskError.invalidHostsEntry }
        let body = contents.hasSuffix("\n") || contents.isEmpty ? contents : contents + "\n"
        return """
        set -e
        tmp=$(/usr/bin/mktemp /private/etc/hosts.latchkey.XXXXXX)
        trap '/bin/rm -f "$tmp"' EXIT
        /bin/cat > "$tmp" <<'\(marker)'
        \(body)\(marker)
        /bin/chmod 644 "$tmp"
        /bin/mv -f "$tmp" /private/etc/hosts
        trap - EXIT
        /usr/bin/dscacheutil -flushcache 2>/dev/null || true
        """
    }

    // MARK: - Running

    /// Runs blocking work (a system dialog or a child process) on a background thread.
    private static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated, operation: work).value
    }

    /// Runs a shell script as root through `osascript`, which shows the administrator password prompt.
    ///
    /// The script is passed as an argument (`item 1 of argv`) rather than pasted into AppleScript source,
    /// so it needs no escaping. `osascript` is used instead of `NSAppleScript` because it is safe to run
    /// from a background thread.
    private static func runPrivileged(_ script: String) throws {
        let result = try runUnprivilegedResult("/usr/bin/osascript", [
            "-e", "on run argv",
            "-e", "do shell script (item 1 of argv) with administrator privileges",
            "-e", "end run",
            script,
        ])
        guard result.status != 0 else { return }
        // -128 is the standard "user cancelled" code from the authorization dialog.
        if result.output.contains("(-128)") { throw TaskError.cancelled }
        throw TaskError.scriptFailed(result.output.isEmpty ? "The privileged task failed." : result.output)
    }

    private static func runUnprivilegedResult(_ launchPath: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(filePath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (process.terminationStatus, output)
    }
}
