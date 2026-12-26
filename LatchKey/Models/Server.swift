//
//  Server.swift
//  LatchKey
//

import Foundation

/// A private server the user can connect to.
///
/// Everything the client needs in order to join lives here: where the server is, which hostname the
/// client must use for TLS (`portal`), the Ed25519 public key the client has to accept, and the CA that
/// signed the server's certificate.
///
/// `nonisolated` so its synthesized `Codable`/`Equatable` conformances and validation helpers can be
/// used off the main actor (the project defaults types to `MainActor` isolation; a pure data model
/// should not be). This lets the store persist it from a background context and tests check it directly.
nonisolated struct Server: Identifiable, Codable, Hashable {
    /// The portal hostname the server certificate covers. Changing this breaks TLS, so it is the default
    /// for every new server.
    static let defaultPortal = "trinity.actual.battle.net"

    /// Public half of the Ed25519 key built into stock TrinityCore (`EnterEncryptedModePrivateKey`).
    static let trinityCorePublicKey = "02596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC69"

    /// The region group TrinityCore uses by default. Group 9 is never valid in the client's key store.
    static let defaultRegionGroup = 8

    var id: UUID = UUID()
    var name: String = ""

    /// IP address or hostname of the server. A hostname is looked up when the user plays, because the
    /// portal can only be mapped to an IP address in `/etc/hosts`.
    var address: String = ""

    /// Hostname the client connects to. Must match the server certificate.
    var portal: String = Server.defaultPortal

    /// 64 hex characters. Replaces the stock key for `regionGroup` in the client's memory.
    var publicKey: String = Server.trinityCorePublicKey

    /// Which of the client's 12 key-store entries to overwrite.
    var regionGroup: Int = Server.defaultRegionGroup

    /// File name of the CA certificate inside the app's `CertificateAuthorities` folder, if one was added.
    var certificateFileName: String?

    var notes: String = ""
}

nonisolated extension Server {
    /// A trimmed, uppercased key, which is the form the injector and comparisons expect.
    var normalizedPublicKey: String {
        publicKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    var hasValidPublicKey: Bool {
        let key = normalizedPublicKey
        return key.count == 64 && key.allSatisfy(\.isHexDigit)
    }

    /// The client stores 12 keys. Group 1 is the search anchor the injector matches on and group 9 is
    /// unused, so neither may be overwritten.
    var hasValidRegionGroup: Bool {
        (2...12).contains(regionGroup) && regionGroup != 9
    }

    /// An IPv4/IPv6 address or a DNS hostname. Anything else is rejected, because the address is written
    /// into `/etc/hosts` by a script that runs as root.
    var hasValidAddress: Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.isIPAddress(address) || Self.isHostname(address)
    }

    /// A DNS hostname with at least two labels, such as `trinity.actual.battle.net`.
    var hasValidPortal: Bool {
        let portal = portal.trimmingCharacters(in: .whitespacesAndNewlines)
        return portal.contains(".") && Self.isHostname(portal)
    }

    /// Whether `value` is a numeric IPv4 or IPv6 address.
    static func isIPAddress(_ value: String) -> Bool {
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        return inet_pton(AF_INET, value, &ipv4) == 1 || inet_pton(AF_INET6, value, &ipv6) == 1
    }

    /// Whether `value` is a DNS hostname: dot-separated labels of ASCII letters, digits and hyphens, each
    /// 1–63 characters and not starting or ending with a hyphen, 253 characters at most.
    ///
    /// This is deliberately strict. It guarantees the value contains no whitespace, quotes, newlines or
    /// shell syntax, which matters because hostnames end up in `/etc/hosts` and `LatchKey.wtf`.
    static func isHostname(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 253 else { return false }
        let labels = value.split(separator: ".", omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            guard (1...63).contains(label.utf8.count), label.first != "-", label.last != "-" else { return false }
            return label.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-")
            }
        }
    }

    /// Whether the server has everything it needs before the user is allowed to save it.
    var isComplete: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && hasValidAddress
            && hasValidPortal
            && hasValidPublicKey
            && hasValidRegionGroup
    }
}
