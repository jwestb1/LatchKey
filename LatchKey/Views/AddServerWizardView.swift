//
//  AddServerWizardView.swift
//  LatchKey
//

import SwiftUI
import UniformTypeIdentifiers

/// A step-by-step sheet that walks a new user through adding a server with Back and Next buttons.
///
/// Only the name and address are required. The technical settings (portal, public key, region group)
/// start at the stock TrinityCore values and sit behind an optional step most users can skip.
struct AddServerWizardView: View {
    /// The pages of the guide, in order.
    enum Step: Int, CaseIterable {
        case name, address, certificate, advanced, review

        var title: String {
            switch self {
            case .name: "Name Your Server"
            case .address: "Where Is the Server?"
            case .certificate: "Security Certificate"
            case .advanced: "Connection Settings"
            case .review: "Review and Add"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .name
    @State private var server = Server()
    @State private var certificateURL: URL?
    /// The user's confirmation for a CA that is not limited to the game's domain.
    @State private var acknowledgedCertificateRisk = false
    @State private var isPickingCertificate = false
    @State private var useStandardSettings = true
    @State private var portResults: [PortChecker.Result] = []
    @State private var isCheckingPorts = false
    @State private var saveError: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Form {
                stepContent
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 480)
        .fileImporter(isPresented: $isPickingCertificate, allowedContentTypes: certificateTypes) { result in
            if case .success(let url) = result {
                certificateURL = url
            }
        }
        .onChange(of: certificateURL) { acknowledgedCertificateRisk = false }
        .alert("Could Not Add Server", isPresented: .constant(saveError != nil)) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(step.title)
                .font(.title2.bold())
            ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
        }
        .padding()
    }

    private var footer: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            if step != .name {
                Button("Back") { move(by: -1) }
            }
            if step == .review {
                Button("Add Server") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!server.isComplete || !certificateAllowed)
            } else {
                Button("Next") { move(by: 1) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canContinue)
            }
        }
        .padding()
    }

    // MARK: - Steps

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .name: nameStep
        case .address: addressStep
        case .certificate: certificateStep
        case .advanced: advancedStep
        case .review: reviewStep
        }
    }

    private var nameStep: some View {
        Section {
            TextField("Server name", text: $server.name, prompt: Text("My Private Realm"))
        } footer: {
            Text("Any name you like. It's only shown in LatchKey so you can tell your servers apart.")
        }
    }

    private var addressStep: some View {
        Group {
            Section {
                TextField("Address", text: $server.address, prompt: Text("192.168.1.50 or realm.example.com"))
                    .autocorrectionDisabled()
                    .onChange(of: server.address) { portResults = [] }
            } footer: {
                Text("The IP address or hostname your server admin gave you. Don't include \"http://\" or a port number.")
            }

            Section {
                Button {
                    Task { await checkPorts() }
                } label: {
                    if isCheckingPorts {
                        HStack { ProgressView().controlSize(.small); Text("Testing…") }
                    } else {
                        Text("Test Connection")
                    }
                }
                .disabled(isCheckingPorts || !server.hasValidAddress)

                ForEach(portResults) { result in
                    Label {
                        Text("Port \(result.port.number) (\(result.port.label)): \(result.isReachable ? "reachable" : "no response")")
                    } icon: {
                        Image(systemName: result.isReachable ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(result.isReachable ? .green : .red)
                    }
                }
            } footer: {
                Text("Optional. Checks that the server is online. You can continue even if it isn't running right now.")
            }
        }
    }

    private var certificateStep: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: certificateURL == nil ? "doc.badge.plus" : "checkmark.seal.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(certificateURL == nil ? Color.secondary : Color.green)
                Text(certificateURL?.lastPathComponent ?? "Drop the certificate file here")
                    .font(.headline)
                Button(certificateURL == nil ? "Choose File…" : "Choose a Different File…") {
                    isPickingCertificate = true
                }
                if certificateURL != nil {
                    Button("Remove", role: .destructive) { certificateURL = nil }
                        .buttonStyle(.link)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 160)
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: \.isFileURL) else { return false }
                certificateURL = url
                return true
            }
            if let certificateURL {
                CertificateScopeNotice(
                    certificateURL: certificateURL,
                    portal: server.portal,
                    acknowledgedRisk: $acknowledgedCertificateRisk
                )
            }
        } footer: {
            Text("Most private servers give you a certificate file, usually named ca.pem or ca.crt. It lets the game trust the server. If your admin didn't give you one, click Next to skip this step.")
        }
    }

    private var advancedStep: some View {
        Group {
            Section {
                Toggle("Use standard settings (recommended)", isOn: $useStandardSettings)
                    .onChange(of: useStandardSettings) { _, useStandard in
                        if useStandard { resetToStandardSettings() }
                    }
            } footer: {
                Text("Standard settings work for most TrinityCore and ForeverCore servers. Only change them if your server admin gave you different values.")
            }

            if !useStandardSettings {
                Section("Custom Settings") {
                    TextField("Portal", text: $server.portal)
                        .autocorrectionDisabled()
                    if !server.hasValidPortal {
                        warning("The portal must be a hostname the server certificate covers.")
                    }
                    TextField("Public key (64 hex)", text: $server.publicKey, axis: .vertical)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    if !server.hasValidPublicKey {
                        warning("The public key must be 64 hexadecimal characters.")
                    }
                    Stepper("Region group: \(server.regionGroup)", value: $server.regionGroup, in: 2...12)
                    if !server.hasValidRegionGroup {
                        warning("Region group must be 2–12 and not 9.")
                    }
                }
            }
        }
    }

    private var reviewStep: some View {
        Group {
            Section("Server") {
                LabeledContent("Name", value: server.name)
                LabeledContent("Address", value: server.address)
                LabeledContent("Certificate", value: certificateURL?.lastPathComponent ?? "None")
                LabeledContent("Settings", value: useStandardSettings ? "Standard" : "Custom")
            }
            Section {
                TextField("Notes", text: $server.notes, axis: .vertical)
                    .lineLimit(3, reservesSpace: true)
            } header: {
                Text("Notes")
            } footer: {
                Text("Optional. You can change any of this later with Edit.")
            }
        }
    }

    // MARK: - Helpers

    /// Whether the current step has what it needs before moving on.
    private var canContinue: Bool {
        switch step {
        case .name: !server.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .address: server.hasValidAddress
        case .certificate: certificateAllowed
        case .advanced: server.hasValidPortal && server.hasValidPublicKey && server.hasValidRegionGroup
        case .review: server.isComplete && certificateAllowed
        }
    }

    /// No certificate, or a readable one that is limited to the game's domain or explicitly accepted.
    private var certificateAllowed: Bool {
        CertificateScopeNotice.allowsSaving(
            certificateURL, portal: server.portal, acknowledgedRisk: acknowledgedCertificateRisk
        )
    }

    private func move(by offset: Int) {
        guard let next = Step(rawValue: step.rawValue + offset) else { return }
        step = next
    }

    private func resetToStandardSettings() {
        server.portal = Server.defaultPortal
        server.publicKey = Server.trinityCorePublicKey
        server.regionGroup = Server.defaultRegionGroup
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var certificateTypes: [UTType] {
        [UTType(filenameExtension: "pem"), UTType(filenameExtension: "crt"),
         UTType(filenameExtension: "cer"), .x509Certificate, .data]
            .compactMap { $0 }
    }

    private func checkPorts() async {
        let host = server.address.trimmingCharacters(in: .whitespacesAndNewlines)
        isCheckingPorts = true
        portResults = await PortChecker.check(host: host)
        isCheckingPorts = false
    }

    /// Saving may show macOS's dialog for untrusting a replaced certificate, so it runs as a task.
    private func save() {
        Task {
            do {
                try await model.saveServer(server, certificateURL: certificateURL, isNew: true)
                dismiss()
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

#Preview {
    AddServerWizardView()
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
