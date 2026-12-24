//
//  CertificateScopeNotice.swift
//  LatchKey
//

import SwiftUI

/// Tells the user how far a picked CA certificate reaches, and asks for explicit confirmation when it is
/// not limited to the game's domain.
///
/// Used by both the Add Server guide and the Edit sheet, which call `CertificateScopeNotice.allowsSaving`
/// to decide whether the user may continue.
struct CertificateScopeNotice: View {
    let certificateURL: URL
    let portal: String
    @Binding var acknowledgedRisk: Bool

    var body: some View {
        switch Self.assess(certificateURL, portal: portal) {
        case .none:
            Label("This file is not a certificate LatchKey can read. Choose the PEM, CRT or CER file your server admin gave you.",
                  systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.callout)
        case .some(.limited(let names)):
            Label("Limited to \(names.joined(separator: ", ")). It can't be used for other websites.",
                  systemImage: "checkmark.shield.fill")
                .foregroundStyle(.green)
                .font(.callout)
        case .some(let scope):
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(Self.warning(for: scope))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.callout)
                Toggle("I trust this server's admin with this certificate", isOn: $acknowledgedRisk)
            }
        }
    }

    /// The scope of the certificate, or `nil` when the file cannot be read as one.
    static func assess(_ url: URL, portal: String) -> CertificateInspector.Scope? {
        try? CertificateInspector.scope(ofFileAt: url, portal: portal)
    }

    /// Whether the picked certificate may be saved: readable, and either limited or explicitly accepted.
    static func allowsSaving(_ url: URL?, portal: String, acknowledgedRisk: Bool) -> Bool {
        guard let url else { return true }
        guard let scope = assess(url, portal: portal) else { return false }
        return scope.isLimited || acknowledgedRisk
    }

    private static func warning(for scope: CertificateInspector.Scope) -> String {
        let risk = "Whoever holds its private key could impersonate websites you visit. LatchKey trusts it for secure connections only, but only continue if you trust the server's admin."
        switch scope {
        case .tooBroad(let names):
            return "This certificate also covers \(names.joined(separator: ", ")), beyond the game's domain. \(risk)"
        default:
            return "This certificate is not limited to the game's domain. \(risk)"
        }
    }
}
