//
//  ServerFormFields.swift
//  LatchKey
//

import SwiftUI

/// Form fields shared by the Add Server guide and the Edit sheet, so both validate and explain problems
/// the same way.

/// A small inline explanation shown under a field whose value is not valid.
struct FieldWarning: View {
    let message: LocalizedStringKey

    init(_ message: LocalizedStringKey) {
        self.message = message
    }

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// The server's address, with a warning once something invalid has been typed.
struct ServerAddressField: View {
    @Binding var server: Server
    var title: LocalizedStringKey = "Address (IP or host)"
    var prompt: Text?

    var body: some View {
        TextField(title, text: $server.address, prompt: prompt)
            .autocorrectionDisabled()
            .accessibilityIdentifier("serverAddress")
        if !server.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !server.hasValidAddress {
            FieldWarning("Enter an IP address or hostname only, without \"http://\", a port or spaces.")
                .accessibilityIdentifier("serverAddressWarning")
        }
    }
}

/// Portal, public key and region group: the technical settings most servers leave at their defaults.
struct ServerConnectionFields: View {
    @Binding var server: Server

    var body: some View {
        TextField("Portal", text: $server.portal)
            .autocorrectionDisabled()
        if !server.hasValidPortal {
            FieldWarning("The portal must be a hostname the server certificate covers.")
        }
        TextField("Public key (64 hex)", text: $server.publicKey, axis: .vertical)
            .autocorrectionDisabled()
            .font(.body.monospaced())
        if !server.hasValidPublicKey {
            FieldWarning("The public key must be 64 hexadecimal characters.")
        }
        Stepper("Region group: \(server.regionGroup)", value: $server.regionGroup, in: 2...12)
        if !server.hasValidRegionGroup {
            FieldWarning("Region group must be 2–12 and not 9.")
        }
    }
}
