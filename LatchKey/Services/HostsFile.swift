//
//  HostsFile.swift
//  LatchKey
//

import Foundation

/// Pure logic for LatchKey's managed block in `/etc/hosts`.
///
/// LatchKey only ever touches text between its own markers, so the rest of the user's hosts file is left
/// exactly as it is. Keeping this separate from the privileged write makes it testable without root.
nonisolated enum HostsFile {
    static let path = "/etc/hosts"
    static let beginMarker = "# LatchKey start"
    static let endMarker = "# LatchKey end"

    /// The managed block that maps a portal hostname to a server's IP address.
    ///
    /// When the user entered a hostname, it is kept as a trailing comment. macOS ignores it, but it lets
    /// LatchKey recognise which server the entry belongs to without looking the name up again.
    static func block(ipAddress: String, portal: String, hostname: String? = nil) -> String {
        """
        \(beginMarker)
        \(ipAddress)\t\(portal)\(hostname.map { "\t# \($0)" } ?? "")
        \(endMarker)
        """
    }

    /// Returns `hosts` with LatchKey's block replaced (or added) to point `portal` at `ipAddress`.
    ///
    /// Any previous LatchKey block is removed first, so switching servers never leaves a stale entry.
    static func applying(ipAddress: String, portal: String, hostname: String? = nil, to hosts: String) -> String {
        let cleaned = removingBlock(from: hosts)
        let base = cleaned.isEmpty || cleaned.hasSuffix("\n") ? cleaned : cleaned + "\n"
        return base + block(ipAddress: ipAddress, portal: portal, hostname: hostname) + "\n"
    }

    /// Returns `hosts` with LatchKey's block removed and nothing else changed.
    static func removingBlock(from hosts: String) -> String {
        var result = partition(hosts).outside
        // Collapse the trailing blank lines our removal may leave behind, then restore one newline.
        while result.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "" { result.removeLast() }
        return result.isEmpty ? "" : result.joined(separator: "\n") + "\n"
    }

    /// Whether the LatchKey block has a working entry that points `portal` at the server with this address,
    /// which may be an IP address or the hostname the entry was made from.
    ///
    /// An entry that starts with a hostname (written by LatchKey 1.0.0) does not count, because macOS
    /// ignores it.
    static func alreadyMaps(address: String, portal: String, in hosts: String) -> Bool {
        entries(in: hosts).contains {
            $0.portal == portal && Server.isIPAddress($0.target) && ($0.target == address || $0.hostname == address)
        }
    }

    /// Whether the LatchKey block was written for this server, even if the entry does not work. Used to
    /// decide whether deleting the server should clean it up.
    static func hasEntry(address: String, portal: String, in hosts: String) -> Bool {
        entries(in: hosts).contains { $0.portal == portal && ($0.target == address || $0.hostname == address) }
    }

    /// The IP address the LatchKey block currently maps `portal` to, if any.
    static func mappedIPAddress(portal: String, in hosts: String) -> String? {
        entries(in: hosts).first { $0.portal == portal && Server.isIPAddress($0.target) }?.target
    }

    /// One line of the LatchKey block: what it points at, the portal, and the hostname in its comment.
    private struct Entry {
        let target: String
        let portal: String
        let hostname: String?
    }

    private static func entries(in hosts: String) -> [Entry] {
        partition(hosts).inside.compactMap { line in
            let parts = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let fields = parts[0].split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 2 else { return nil }
            let comment = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return Entry(target: fields[0], portal: fields[1], hostname: comment.isEmpty ? nil : comment)
        }
    }

    /// Splits the file into the lines outside LatchKey's block (kept exactly as they were) and the lines
    /// inside it, dropping the marker lines themselves.
    ///
    /// Markers are matched ignoring surrounding whitespace and a trailing carriage return, so a hosts file
    /// with Windows line endings is still recognised instead of gaining a second block.
    private static func partition(_ hosts: String) -> (outside: [String], inside: [String]) {
        var outside: [String] = []
        var inside: [String] = []
        var insideBlock = false
        for line in hosts.components(separatedBy: "\n") {
            switch line.trimmingCharacters(in: .whitespacesAndNewlines) {
            case beginMarker: insideBlock = true
            case endMarker: insideBlock = false
            default:
                if insideBlock { inside.append(line) } else { outside.append(line) }
            }
        }
        return (outside, inside)
    }
}
