//
//  ServerEditorView.swift
//  LatchKey
//

import SwiftUI
import UniformTypeIdentifiers

/// The add/edit sheet for a server.
struct ServerEditorView: View {
    enum Mode {
        case add
        case edit(Server)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var server: Server
    @State private var pickedCertificateURL: URL?
    /// The user's confirmation for a CA that is not limited to the game's domain.
    @State private var acknowledgedCertificateRisk = false
    @State private var isPickingCertificate = false
    @State private var importError: String?

    private let isEditing: Bool

    init(mode: Mode) {
        switch mode {
        case .add:
            _server = State(initialValue: Server())
            isEditing = false
        case .edit(let existing):
            _server = State(initialValue: existing)
            isEditing = true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Name", text: $server.name)
                    TextField("Address (IP or host)", text: $server.address)
                        .autocorrectionDisabled()
                    TextField("Portal", text: $server.portal)
                        .autocorrectionDisabled()
                    if !server.hasValidPortal {
                        Label("The portal must be a hostname the server certificate covers.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Encryption") {
                    TextField("Public key (64 hex)", text: $server.publicKey, axis: .vertical)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    if !server.hasValidPublicKey {
                        Label("The public key must be 64 hexadecimal characters.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Stepper("Region group: \(server.regionGroup)", value: $server.regionGroup, in: 2...12)
                    if !server.hasValidRegionGroup {
                        Label("Region group must be 2–12 and not 9.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Certificate Authority") {
                    LabeledContent("CA certificate") {
                        Text(certificateLabel).foregroundStyle(.secondary)
                    }
                    Button("Choose Certificate…") { isPickingCertificate = true }
                    if let pickedCertificateURL {
                        CertificateScopeNotice(
                            certificateURL: pickedCertificateURL,
                            portal: server.portal,
                            acknowledgedRisk: $acknowledgedCertificateRisk
                        )
                    }
                }

                Section("Notes") {
                    TextField("Notes", text: $server.notes, axis: .vertical)
                        .lineLimit(3, reservesSpace: true)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isEditing ? "Edit Server" : "Add Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!server.isComplete || !certificateAllowed)
                }
            }
            .fileImporter(
                isPresented: $isPickingCertificate,
                allowedContentTypes: certificateTypes
            ) { result in
                if case .success(let url) = result {
                    pickedCertificateURL = url
                }
            }
            .onChange(of: pickedCertificateURL) { acknowledgedCertificateRisk = false }
            .alert("Could Not Add Certificate", isPresented: .constant(importError != nil)) {
                Button("OK") { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
        .frame(minWidth: 460, minHeight: 560)
    }

    private var certificateTypes: [UTType] {
        [UTType(filenameExtension: "pem"), UTType(filenameExtension: "crt"),
         UTType(filenameExtension: "cer"), .x509Certificate, .data]
            .compactMap { $0 }
    }

    /// No newly picked certificate, or one that is limited to the game's domain or explicitly accepted.
    private var certificateAllowed: Bool {
        CertificateScopeNotice.allowsSaving(
            pickedCertificateURL, portal: server.portal, acknowledgedRisk: acknowledgedCertificateRisk
        )
    }

    private var certificateLabel: String {
        if let pickedCertificateURL { return pickedCertificateURL.lastPathComponent }
        if server.certificateFileName != nil { return "Stored" }
        return "None"
    }

    /// Saving may show macOS's dialog for untrusting a replaced certificate, so it runs as a task.
    private func save() {
        Task {
            do {
                try await model.saveServer(server, certificateURL: pickedCertificateURL, isNew: !isEditing)
                dismiss()
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

#Preview {
    ServerEditorView(mode: .add)
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
