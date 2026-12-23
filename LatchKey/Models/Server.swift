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

    /// IP address or hostname the portal is mapped to in `/etc/hosts`.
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

    var hasValidAddress: Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return !address.isEmpty && !address.contains(" ")
    }

    var hasValidPortal: Bool {
        let portal = portal.trimmingCharacters(in: .whitespacesAndNewlines)
        return !portal.isEmpty && portal.contains(".") && !portal.contains(" ")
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
