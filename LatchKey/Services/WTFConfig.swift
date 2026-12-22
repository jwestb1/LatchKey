//
//  WTFConfig.swift
//  LatchKey
//

import Foundation

/// A WoW settings file (`Config.wtf` and the `LatchKey.wtf` copy LatchKey owns).
///
/// The format is one `SET key "value"` per line. Unknown and malformed lines are preserved exactly as
/// they were read, so writing a file back only changes the keys LatchKey actually touched.
struct WTFConfig {
    /// Lines in their original order. Values are looked up by scanning, which is fine for a file of this size.
    private var lines: [String]

    init(text: String) {
        // `split(omittingEmptySubsequences: false)` keeps blank lines so the file round-trips unchanged.
        lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // A trailing newline produces a final empty element; drop it and re-add it when rendering.
        if lines.last == "" { lines.removeLast() }
    }

    init() {
        lines = []
    }

    /// Parses `SET key "value"`, returning the key and value. Nil for any other line.
    private static func parse(_ line: String) -> (key: String, value: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("SET ") else { return nil }
        let remainder = trimmed.dropFirst(4).trimmingCharacters(in: .whitespaces)
        guard let space = remainder.firstIndex(of: " ") else { return nil }
        let key = String(remainder[remainder.startIndex..<space])
        var value = remainder[remainder.index(after: space)...].trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value = String(value.dropFirst().dropLast())
        }
        return key.isEmpty ? nil : (key, value)
    }

    private static func render(key: String, value: String) -> String {
        "SET \(key) \"\(value)\""
    }

    /// The value for a key, or nil when the file does not set it. Key comparison is case-insensitive,
    /// matching the client's own behaviour.
    func value(for key: String) -> String? {
        for line in lines {
            if let parsed = Self.parse(line), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                return parsed.value
            }
        }
        return nil
    }

    /// Sets a key, replacing an existing line in place or appending a new one.
    mutating func set(_ key: String, to value: String) {
        for index in lines.indices {
            if let parsed = Self.parse(lines[index]), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                lines[index] = Self.render(key: key, value: value)
                return
            }
        }
        lines.append(Self.render(key: key, value: value))
    }

    /// The file contents, ending with a newline as the client writes it.
    var text: String {
        lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }
}
