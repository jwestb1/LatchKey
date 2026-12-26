//
//  ServerDetailView.swift
//  LatchKey
//

import SwiftUI

/// Shows a server's header with the Play button, followed by readiness cards.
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)], spacing: 16) {
                    clientCard
                    connectionCard
                }
                portsCard
                detailsCard
                if model.launcher.isRunning || !model.launcher.logLines.isEmpty {
                    patchLogCard
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(server.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil", action: onEdit)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Delete", systemImage: "trash", action: onDelete)
                    .disabled(isLaunching)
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

    // MARK: - Header

    /// Play sits beside the server info when there is room, and drops below it in narrow windows.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                headerInfo
                Spacer(minLength: 12)
                playButton
            }
            VStack(alignment: .leading, spacing: 14) {
                headerInfo
                playButton
            }
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }

    private var headerInfo: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "server.rack")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Color.accentColor.gradient, in: .rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(server.name)
                    .font(.title2.bold())
                    .lineLimit(1)
                Text("\(server.address) → \(server.portal)")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                readinessPill
                    .fixedSize()
            }
        }
    }

    /// Summarizes the checklist, e.g. "4 of 5 ready".
    private var readinessPill: some View {
        let checks = readinessChecks
        let passed = checks.filter { $0 }.count
        let allReady = passed == checks.count
        return Label(
            allReady ? "Ready to play" : "\(passed) of \(checks.count) ready",
            systemImage: allReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
        )
        .font(.caption.weight(.semibold))
        .foregroundStyle(allReady ? .green : .orange)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((allReady ? Color.green : Color.orange).opacity(0.15), in: .capsule)
    }

    private var playButton: some View {
        Button {
            play()
        } label: {
            Group {
                if isLaunching {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(launchStatus ?? "Working…")
                    }
                } else if model.launcher.isRunning {
                    Label("Running", systemImage: "gamecontroller.fill")
                } else {
                    Label("Play", systemImage: "play.fill")
                }
            }
            .font(.headline)
            .frame(minWidth: 110)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(isLaunching || !install.isValid || model.launcher.isRunning)
    }

    // MARK: - Cards

    private var clientCard: some View {
        Card(title: "Client", systemImage: "desktopcomputer") {
            statusRow(
                title: "Client found",
                detail: install.clientBuild.map { "Build \($0)" } ?? "Not found in \(install.foreverFolder.lastPathComponent)",
                isOK: install.isValid
            )
            statusRow(
                title: "Patched client",
                detail: install.isPatchedClientUpToDate ? "Up to date" : "Prepared when you play",
                isOK: install.isPatchedClientUpToDate
            )
        }
    }

    private var connectionCard: some View {
        Card(title: "Connection", systemImage: "network") {
            statusRow(
                title: "Hosts entry",
                detail: hostsConfigured ? "Points here" : "Set when you play",
                isOK: hostsConfigured
            )
            if server.certificateFileName != nil {
                statusRow(title: "Certificate", detail: "Stored", isOK: true)
            }
        }
    }

    private var portsCard: some View {
        Card(title: "Ports", systemImage: "antenna.radiowaves.left.and.right") {
            HStack(spacing: 10) {
                if portResults.isEmpty {
                    Text(isCheckingPorts ? "Checking…" : "Not checked yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(portResults) { result in
                        portChip(result)
                    }
                }
                Spacer()
                Button {
                    Task { await checkPorts() }
                } label: {
                    if isCheckingPorts {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Recheck", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isCheckingPorts || server.address.isEmpty)
            }
        }
    }

    private var detailsCard: some View {
        Card(title: "Details", systemImage: "info.circle") {
            LabeledContent("Portal", value: server.portal)
            LabeledContent("Region Group", value: "\(server.regionGroup)")
            if !server.notes.isEmpty {
                LabeledContent("Notes", value: server.notes)
            }
        }
    }

    private var patchLogCard: some View {
        Card(title: "Patch Log", systemImage: "terminal") {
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
                .padding(8)
            }
            .frame(maxHeight: 160)
            .background(.background, in: .rect(cornerRadius: 8))
        }
    }

    // MARK: - Helpers

    private var hostsConfigured: Bool {
        PrivilegedTasks.hostsAlreadyMaps(address: server.address, portal: server.portal)
    }

    /// Each readiness check shown in the cards, used for the header summary.
    private var readinessChecks: [Bool] {
        var checks = [install.isValid, install.isPatchedClientUpToDate, hostsConfigured]
        checks += portResults.map(\.isReachable)
        return checks
    }

    private func statusRow(title: String, detail: String, isOK: Bool) -> some View {
        HStack {
            Image(systemName: isOK ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(isOK ? .green : .secondary)
            Text(title)
            Spacer()
            Text(detail)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func portChip(_ result: PortChecker.Result) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(result.isReachable ? Color.green : Color.red)
                .frame(width: 7, height: 7)
            Text(verbatim: "\(result.port.number)")
                .font(.callout.monospacedDigit().weight(.medium))
            Text(result.port.label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.background, in: .capsule)
        .help(result.isReachable ? "Reachable" : "No response")
        .accessibilityElement(children: .combine)
        .accessibilityValue(result.isReachable ? "Reachable" : "No response")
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
                if !install.isPatchedClientUpToDate {
                    launchStatus = "Preparing client…"
                    try await ClientPatcher.prepareClient(install: install)
                }

                // The hosts file needs an IP address, so a hostname is looked up on every launch. That way
                // a server whose IP changed gets its entry refreshed.
                launchStatus = "Finding server…"
                let currentIP = HostsFile.mappedIPAddress(
                    portal: server.portal, in: PrivilegedTasks.readHostsFile()
                )
                let ipAddress = try await HostResolver.ipAddress(for: server.address, keeping: currentIP)

                // Administrator prompt, only when the hosts entry is not already correct.
                if !hostsConfigured || currentIP != ipAddress {
                    launchStatus = "Updating hosts…"
                    try await PrivilegedTasks.applyHostsEntry(
                        ipAddress: ipAddress,
                        portal: server.portal,
                        hostname: ipAddress == server.address ? nil : server.address
                    )
                }

                // Trust the CA as a root (login keychain, native dialog). Skipped when it already is; an
                // SSL-only setting left by an earlier LatchKey build is widened here, since the game
                // ignores it.
                if let certificateURL = CertificateImporter.certificateURL(for: server),
                   CertificateInspector.trustState(at: certificateURL) != .trustedBroadly {
                    launchStatus = "Trusting certificate…"
                    try await PrivilegedTasks.trustCertificate(at: certificateURL.path(percentEncoded: false))
                }

                launchStatus = "Launching…"
                try model.launcher.launch(server: server, install: install)
            } catch {
                launchError = error.localizedDescription
            }
        }
    }
}

/// A rounded card with a titled header, used for each group in the detail pane.
private struct Card<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }
}
