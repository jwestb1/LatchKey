//
//  CertificateInspector.swift
//  LatchKey
//

import Foundation
import Security

/// Reads a server's CA certificate before LatchKey asks the user to trust it.
///
/// A private server's CA should carry an X.509 Name Constraints extension that limits it to the portal's
/// domain (for example `actual.battle.net`). Without that limit, a trusted CA can issue a certificate for
/// any website, so whoever holds its private key could intercept the user's other HTTPS traffic.
nonisolated enum CertificateInspector {
    enum InspectionError: LocalizedError {
        case unreadable

        var errorDescription: String? {
            "This file is not a certificate LatchKey can read. Choose the PEM, CRT or CER file your server admin gave you."
        }
    }

    /// How far a CA's authority reaches, relative to the server's portal.
    enum Scope: Equatable {
        /// Limited to domains that cover the portal. Safe to trust.
        case limited(to: [String])
        /// No DNS name constraints at all: it could vouch for any website.
        case unrestricted
        /// Constrained, but at least one permitted domain is not part of the portal's domain (or is a
        /// whole top-level domain such as `.com`), so it still reaches beyond the game.
        case tooBroad(permitted: [String])

        var isLimited: Bool {
            if case .limited = self { return true }
            return false
        }
    }

    /// The user's current trust setting for a CA.
    enum TrustState: Equatable {
        case notTrusted
        /// Trusted only under the SSL policy. LatchKey briefly created this setting, but the game does not
        /// honour it, so Play replaces it with full trust.
        case trustedForSSLOnly
        /// Trusted as a root for every purpose: the setting the game needs.
        case trustedBroadly
    }

    // MARK: - Loading

    /// Loads the first certificate from a PEM or DER file.
    static func loadCertificate(at url: URL) throws -> SecCertificate {
        guard let data = try? Data(contentsOf: url) else { throw InspectionError.unreadable }
        return try certificate(from: data)
    }

    static func certificate(from data: Data) throws -> SecCertificate {
        let der = pemBody(in: data) ?? data
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw InspectionError.unreadable
        }
        return certificate
    }

    /// The DER bytes of the first `CERTIFICATE` block in PEM text, or `nil` when `data` is not PEM.
    private static func pemBody(in data: Data) -> Data? {
        guard let text = String(data: data, encoding: .utf8),
              let begin = text.range(of: "-----BEGIN CERTIFICATE-----"),
              let end = text.range(of: "-----END CERTIFICATE-----", range: begin.upperBound..<text.endIndex)
        else { return nil }
        let base64 = text[begin.upperBound..<end.lowerBound].filter { !$0.isWhitespace }
        return Data(base64Encoded: String(base64))
    }

    // MARK: - Name constraints

    /// The DNS names in the certificate's permitted-subtree name constraints (OID 2.5.29.30).
    static func permittedDNSNames(of certificate: SecCertificate) -> [String] {
        let oid = "2.5.29.30"
        guard let values = SecCertificateCopyValues(certificate, [oid] as CFArray, nil) as? [String: Any],
              let extensionInfo = values[oid] as? [String: Any],
              let entries = extensionInfo[kSecPropertyKeyValue as String] as? [[String: Any]]
        else { return [] }

        var names: [String] = []
        for entry in entries where (entry[kSecPropertyKeyLabel as String] as? String) == "Permitted Subtree General Name" {
            guard let generalNames = entry[kSecPropertyKeyValue as String] as? [[String: Any]] else { continue }
            for name in generalNames where (name[kSecPropertyKeyLabel as String] as? String) == "DNS Name" {
                if let value = name[kSecPropertyKeyValue as String] as? String { names.append(value) }
            }
        }
        return names
    }

    static func scope(of certificate: SecCertificate, portal: String) -> Scope {
        scope(permittedDNSNames: permittedDNSNames(of: certificate), portal: portal)
    }

    /// Loads a picked file and classifies it, handling the file picker's security scope.
    static func scope(ofFileAt url: URL, portal: String) throws -> Scope {
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }
        return scope(of: try loadCertificate(at: url), portal: portal)
    }

    /// Classifies permitted DNS names against the portal.
    ///
    /// Every permitted name must cover the portal and have at least two labels (`battle.net`, not
    /// `net`). Note that DNS constraints do not restrict IP-address certificates, so a constrained CA
    /// could still vouch for a site reached by bare IP address.
    static func scope(permittedDNSNames names: [String], portal: String) -> Scope {
        guard !names.isEmpty else { return .unrestricted }
        let portal = portal.lowercased()
        let allCoverPortal = names.allSatisfy { raw in
            let name = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let labelCount = name.split(separator: ".").count
            return labelCount >= 2 && (portal == name || portal.hasSuffix("." + name))
        }
        return allCoverPortal ? .limited(to: names) : .tooBroad(permitted: names)
    }

    // MARK: - Trust

    /// Reads the user-domain trust setting for a certificate. Needs no password and shows no dialog.
    static func trustState(of certificate: SecCertificate) -> TrustState {
        var settings: CFArray?
        guard SecTrustSettingsCopyTrustSettings(certificate, .user, &settings) == errSecSuccess,
              let entries = settings as? [[String: Any]]
        else { return .notTrusted }

        // An empty array means "always trust as a root, for everything".
        guard !entries.isEmpty else { return .trustedBroadly }

        let trustingEntries = entries.filter { entry in
            let result = (entry[kSecTrustSettingsResult as String] as? NSNumber)?.uint32Value
                ?? SecTrustSettingsResult.trustRoot.rawValue
            return result == SecTrustSettingsResult.trustRoot.rawValue
                || result == SecTrustSettingsResult.trustAsRoot.rawValue
        }
        guard !trustingEntries.isEmpty else { return .notTrusted }

        let onlySSL = trustingEntries.allSatisfy { entry in
            guard let anyPolicy = entry[kSecTrustSettingsPolicy as String],
                  CFGetTypeID(anyPolicy as CFTypeRef) == SecPolicyGetTypeID()
            else { return false }
            let policy = anyPolicy as! SecPolicy // Type checked on the line above.
            let properties = SecPolicyCopyProperties(policy) as? [String: Any]
            return (properties?[kSecPolicyOid as String] as? String) == (kSecPolicyAppleSSL as String)
        }
        return onlySSL ? .trustedForSSLOnly : .trustedBroadly
    }

    static func trustState(at url: URL) -> TrustState {
        guard let certificate = try? loadCertificate(at: url) else { return .notTrusted }
        return trustState(of: certificate)
    }
}
