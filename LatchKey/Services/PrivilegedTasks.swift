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

    /// Whether a certificate with this SHA-1 fingerprint is already trusted, checked without privileges.
    static func isCertificateTrusted(sha1Fingerprint: String) -> Bool {
        // `security find-certificate -a -Z` lists fingerprints of every cert in the System keychain.
        let output = (try? runUnprivileged(
            "/usr/bin/security",
            ["find-certificate", "-a", "-Z", "/Library/Keychains/System.keychain"]
        )) ?? ""
        let needle = sha1Fingerprint.replacingOccurrences(of: " ", with: "").uppercased()
        return output.uppercased().contains(needle)
    }

    // MARK: - Privileged operations

    /// Points `/etc/hosts` at a server and, if a CA file is given, trusts it — in one prompt.
    static func prepare(address: String, portal: String, caCertificatePath: String?) throws {
        let newHosts = HostsFile.applying(address: address, portal: portal, to: readHostsFile())

        var commands = [writeHostsCommand(newHosts)]
        if let caCertificatePath {
            commands.append(trustCertificateCommand(path: caCertificatePath))
        }
        try runPrivileged(commands.joined(separator: "\n"))
    }

    /// Removes LatchKey's hosts block and, if a CA file is given, stops trusting it — in one prompt.
    /// Used when a server is deleted.
    static func cleanUp(caCertificatePath: String?) throws {
        let newHosts = HostsFile.removingBlock(from: readHostsFile())

        var commands = [writeHostsCommand(newHosts)]
        if let caCertificatePath {
            commands.append(untrustCertificateCommand(path: caCertificatePath))
        }
        try runPrivileged(commands.joined(separator: "\n"))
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

    private static func trustCertificateCommand(path: String) -> String {
        "security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain \(shellQuoted(path))"
    }

    private static func untrustCertificateCommand(path: String) -> String {
        // Removing trust is best-effort: the file may already be gone when a server is deleted.
        "security remove-trusted-cert -d \(shellQuoted(path)) 2>/dev/null || true"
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

    private static func runUnprivileged(_ launchPath: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Escaping

    /// Quotes a path for inclusion in a `/bin/sh` command.
    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Escapes a shell script so it survives being embedded in an AppleScript string literal.
    private static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
