//
//  ServerDetailView.swift
//  LatchKey
//

import SwiftUI

/// Shows a server's readiness checklist and the Play button.
struct ServerDetailView: View {
    @Environment(AppModel.self) private var model

    let server: Server
    var onEdit: () -> Void
    var onDelete: () -> Void

    @State private var portResults: [PortChecker.Result] = []
    @State private var isCheckingPorts = false
    @State private var launchError: String?
    @State private var isLaunching = false
    @State private var launchStatus: String?

    private var install: GameInstall { model.gameInstall }

    var body: some View {
        Form {
            serverSection
            clientSection
            connectionSection
            if model.launcher.isRunning || !model.launcher.logLines.isEmpty {
                patchLogSection
            }
        }
        .formStyle(.grouped)
        .navigationTitle(server.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil", action: onEdit)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Delete", systemImage: "trash", action: onDelete)
                    .disabled(isLaunching)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    play()
                } label: {
                    if isLaunching {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(launchStatus ?? "Working…")
                        }
                    } else {
                        Label("Play", systemImage: "play.fill")
                    }
                }
                .disabled(isLaunching || !install.isValid)
            }
        }
        .task(id: server.id) {
            await checkPorts()
        }
        .alert("Could Not Launch", isPresented: .constant(launchError != nil)) {
            Button("OK") { launchError = nil }
        } message: {
            Text(launchError ?? "")
        }
    }

    // MARK: - Sections

    private var serverSection: some View {
        Section("Server") {
            LabeledContent("Address", value: server.address)
            LabeledContent("Portal", value: server.portal)
            LabeledContent("Region Group", value: "\(server.regionGroup)")
            if !server.notes.isEmpty {
                LabeledContent("Notes", value: server.notes)
            }
        }
    }

    private var clientSection: some View {
        Section("Client") {
            statusRow(
                title: "Client found",
                detail: install.clientBuild.map { "Build \($0)" } ?? "Not found in \(install.foreverFolder.lastPathComponent)",
                isOK: install.isValid
            )
            statusRow(
                title: "Patched client ready",
                detail: install.isPatchedClientUpToDate ? "Up to date" : "Needs to be prepared",
                isOK: install.isPatchedClientUpToDate
            )
        }
    }

    private var connectionSection: some View {
        Section("Connection") {
            statusRow(
                title: "Hosts entry",
                detail: hostsConfigured ? "\(server.address) → \(server.portal)" : "Will be set when you play",
                isOK: hostsConfigured
            )
            if server.certificateFileName != nil {
                statusRow(
                    title: "Certificate added",
                    detail: "A CA certificate is stored for this server",
                    isOK: true
                )
            }
            ForEach(portResults) { result in
                statusRow(
                    title: "Port \(result.port.number) (\(result.port.label))",
                    detail: result.isReachable ? "Reachable" : "No response",
                    isOK: result.isReachable
                )
            }
            Button {
                Task { await checkPorts() }
            } label: {
                if isCheckingPorts {
                    HStack { ProgressView().controlSize(.small); Text("Checking…") }
                } else {
                    Text("Check Ports")
                }
            }
            .disabled(isCheckingPorts || server.address.isEmpty)
        }
    }

    private var patchLogSection: some View {
        Section("Patch Log") {
            if model.launcher.isReady {
                Label("Key in place — ready to connect", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.launcher.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: 160)
        }
    }

    // MARK: - Helpers

    private var hostsConfigured: Bool {
        PrivilegedTasks.hostsAlreadyMaps(address: server.address, portal: server.portal)
    }

    private func statusRow(title: String, detail: String, isOK: Bool) -> some View {
        LabeledContent {
            Text(detail).foregroundStyle(.secondary)
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: isOK ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOK ? .green : .secondary)
            }
        }
    }

    private func checkPorts() async {
        guard !server.address.isEmpty else { return }
        isCheckingPorts = true
        portResults = await PortChecker.check(host: server.address)
        isCheckingPorts = false
    }

    private func play() {
        isLaunching = true
        launchError = nil
        Task {
            defer { isLaunching = false; launchStatus = nil }
            do {
                // Build or rebuild the injectable client copy when it is missing or out of date.
                if !ClientPatcher.isPrepared(install: install) {
                    launchStatus = "Preparing client…"
                    try await ClientPatcher.prepareClient(install: install)
                }

                // Administrator prompt, only when the hosts entry is not already correct.
                if !hostsConfigured {
                    launchStatus = "Updating hosts…"
                    try PrivilegedTasks.applyHostsEntry(address: server.address, portal: server.portal)
                }

                // Trust the CA (login keychain, native dialog) only if it is not trusted yet.
                if let certificateURL = CertificateImporter.certificateURL(for: server) {
                    let path = certificateURL.path(percentEncoded: false)
                    if !PrivilegedTasks.isCertificateTrusted(at: path) {
                        launchStatus = "Trusting certificate…"
                        try PrivilegedTasks.trustCertificate(at: path)
                    }
                }

                launchStatus = "Launching…"
                try model.launcher.launch(server: server, install: install)
            } catch {
                launchError = error.localizedDescription
            }
        }
    }
}
