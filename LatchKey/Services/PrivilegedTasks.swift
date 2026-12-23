//
//  PrivilegedTasks.swift
//  LatchKey
//

import Foundation

/// The two operations that need administrator rights: editing `/etc/hosts` and trusting a CA in the
/// System keychain.
///
/// Each run shows exactly one password prompt. Where a server needs both a hosts change and a new
/// trusted certificate, the work is combined into a single script so the user is asked once.
enum PrivilegedTasks {
    enum TaskError: LocalizedError {
        case cancelled
        case scriptFailed(String)

        var errorDescription: String? {
            switch self {
            case .cancelled:
                "Administrator permission was not granted."
            case .scriptFailed(let message):
                message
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

    /// Whether the certificate at `path` already evaluates as a trusted root for this user.
    ///
    /// `verify-cert` succeeds only when the certificate chains to a trust anchor, so for a self-signed
    /// root this is true exactly when the user has trusted it.
    static func isCertificateTrusted(at path: String) -> Bool {
        guard let process = try? runUnprivilegedResult("/usr/bin/security", ["verify-cert", "-c", path]) else {
            return false
        }
        return process.status == 0
    }

    // MARK: - Hosts (needs administrator rights)

    /// Points `/etc/hosts` at a server. Shows one password prompt.
    static func applyHostsEntry(address: String, portal: String) throws {
        let newHosts = HostsFile.applying(address: address, portal: portal, to: readHostsFile())
        try runPrivileged(writeHostsCommand(newHosts))
    }

    /// Removes LatchKey's hosts block. Shows one password prompt. Used when a server is deleted.
    static func removeHostsEntry() throws {
        let newHosts = HostsFile.removingBlock(from: readHostsFile())
        try runPrivileged(writeHostsCommand(newHosts))
    }

    // MARK: - Certificate trust (login keychain, native trust dialog)

    /// Trusts a CA certificate as a root in the user's login keychain.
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
            ["add-trusted-cert", "-r", "trustRoot", "-k", keychain, path]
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

    private static func writeHostsCommand(_ contents: String) -> String {
        // Write via a heredoc to a temp file, then move it into place atomically.
        let marker = "LATCHKEY_HOSTS_EOF"
        return """
        cat > /tmp/latchkey_hosts <<'\(marker)'
        \(contents)\(marker)
        chmod 644 /tmp/latchkey_hosts
        mv /tmp/latchkey_hosts /etc/hosts
        dscacheutil -flushcache 2>/dev/null || true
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
