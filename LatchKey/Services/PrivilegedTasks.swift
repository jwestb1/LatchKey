//
//  PrivilegedTasks.swift
//  LatchKey
//

import Foundation

/// Changes to the system that need the user's approval: editing `/etc/hosts` (administrator password via
/// `osascript`) and trusting a server's CA in the login keychain (macOS's own trust dialog).
enum PrivilegedTasks {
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
    static func applyHostsEntry(address: String, portal: String) throws {
        // Checked again here, right before running as root, so a hand-edited servers.json cannot smuggle
        // shell syntax into the script even if it bypassed the editor's validation.
        guard Server.isIPAddress(address) || Server.isHostname(address),
              portal.contains("."), Server.isHostname(portal)
        else { throw TaskError.invalidHostsEntry }
        let newHosts = HostsFile.applying(address: address, portal: portal, to: readHostsFile())
        try runPrivileged(try writeHostsCommand(newHosts))
    }

    /// Removes LatchKey's hosts block. Shows one password prompt. Used when a server is deleted.
    static func removeHostsEntry() throws {
        let newHosts = HostsFile.removingBlock(from: readHostsFile())
        try runPrivileged(try writeHostsCommand(newHosts))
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
    static func trustCertificate(at path: String) throws {
        let keychain = loginKeychainPath
        let result = try runUnprivilegedResult(
            "/usr/bin/security",
            ["add-trusted-cert", "-r", "trustRoot", "-p", "ssl", "-k", keychain, path]
        )
        if result.status != 0 {
            if result.status == 128 { throw TaskError.cancelled } // user dismissed the trust dialog
            throw TaskError.scriptFailed(result.output.isEmpty ? "Could not trust the certificate." : result.output)
        }
    }

    /// Stops trusting a CA certificate. Best-effort; used when a server is deleted.
    static func untrustCertificate(at path: String) {
        _ = try? runUnprivilegedResult("/usr/bin/security", ["remove-trusted-cert", path])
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

    /// Runs a shell script with administrator privileges, showing a single password prompt.
    private static func runPrivileged(_ script: String) throws {
        let appleScript = """
        do shell script "\(appleScriptEscaped(script))" with administrator privileges
        """
        var error: NSDictionary?
        guard let scriptObject = NSAppleScript(source: appleScript) else {
            throw TaskError.scriptFailed("Could not build the privileged script.")
        }
        scriptObject.executeAndReturnError(&error)
        if let error {
            // -128 is the standard "user cancelled" code from the authorization dialog.
            if (error[NSAppleScript.errorNumber] as? Int) == -128 {
                throw TaskError.cancelled
            }
            let message = error[NSAppleScript.errorMessage] as? String ?? "The privileged task failed."
            throw TaskError.scriptFailed(message)
        }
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

    // MARK: - Escaping

    /// Escapes a shell script so it survives being embedded in an AppleScript string literal.
    private static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
