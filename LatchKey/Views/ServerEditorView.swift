//
//  ServerEditorView.swift
//  LatchKey
//

import SwiftUI

/// The Edit sheet for a saved server. New servers are added with `AddServerWizardView`.
struct ServerEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var server: Server
    @State private var pickedCertificateURL: URL?
    /// The user's confirmation for a CA that is not limited to the game's domain.
    @State private var acknowledgedCertificateRisk = false
    @State private var isPickingCertificate = false
    @State private var importError: String?

    init(server: Server) {
        _server = State(initialValue: server)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Name", text: $server.name)
                    ServerAddressField(server: $server)
                }

                Section("Connection") {
                    ServerConnectionFields(server: $server)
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
            .navigationTitle("Edit Server")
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
                allowedContentTypes: CertificateImporter.pickableTypes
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
                try await model.saveServer(server, certificateURL: pickedCertificateURL, isNew: false)
                dismiss()
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

#Preview {
    ServerEditorView(server: Server(name: "Preview Realm", address: "192.168.1.50"))
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
