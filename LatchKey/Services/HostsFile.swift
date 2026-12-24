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

    /// The managed block that maps a portal hostname to a server address.
    static func block(address: String, portal: String) -> String {
        """
        \(beginMarker)
        \(address)\t\(portal)
        \(endMarker)
        """
    }

    /// Returns `hosts` with LatchKey's block replaced (or added) to point `portal` at `address`.
    ///
    /// Any previous LatchKey block is removed first, so switching servers never leaves a stale entry.
    static func applying(address: String, portal: String, to hosts: String) -> String {
        let cleaned = removingBlock(from: hosts)
        let base = cleaned.isEmpty || cleaned.hasSuffix("\n") ? cleaned : cleaned + "\n"
        return base + block(address: address, portal: portal) + "\n"
    }

    /// Returns `hosts` with LatchKey's block removed and nothing else changed.
    static func removingBlock(from hosts: String) -> String {
        let lines = hosts.components(separatedBy: "\n")
        var result: [String] = []
        var insideBlock = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == beginMarker {
                insideBlock = true
                continue
            }
            if trimmed == endMarker {
                insideBlock = false
                continue
            }
            if !insideBlock {
                result.append(line)
            }
        }
        // Collapse the trailing blank lines our removal may leave behind, then restore one newline.
        while result.last == "" { result.removeLast() }
        return result.isEmpty ? "" : result.joined(separator: "\n") + "\n"
    }

    /// Whether the file already maps exactly `portal` to `address` inside the LatchKey block, so no
    /// administrator prompt is needed before launching.
    static func alreadyMaps(address: String, portal: String, in hosts: String) -> Bool {
        var insideBlock = false
        for line in hosts.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == beginMarker { insideBlock = true; continue }
            if trimmed == endMarker { insideBlock = false; continue }
            guard insideBlock else { continue }
            let fields = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            if fields.count >= 2, fields[0] == address, fields[1] == portal {
                return true
            }
        }
        return false
    }
}
