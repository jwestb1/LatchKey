//
//  ContentView.swift
//  LatchKey
//

import SwiftUI

/// The main window: a sidebar of saved servers and a detail pane for the selected one.
struct ContentView: View {
    @Environment(AppModel.self) private var model

    @State private var editorServer: Server?
    @State private var isAddingServer = false
    @State private var serverPendingDeletion: Server?
    /// Shown when a server was deleted but something it set up could not be undone.
    @State private var deletionWarning: String?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .sheet(isPresented: $isAddingServer) {
            AddServerWizardView()
        }
        .sheet(item: $editorServer) { server in
            ServerEditorView(server: server)
        }
        .confirmationDialog(
            "Delete \"\(serverPendingDeletion?.name ?? "")\"?",
            isPresented: isConfirmingDeletion,
            presenting: serverPendingDeletion
        ) { server in
            Button("Delete Server", role: .destructive) {
                Task { deletionWarning = await model.deleteServer(server) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes the server and its stored certificate from LatchKey. If the game is currently pointed at this server, you may be asked for your password to undo that.")
        }
        .alert("Server Removed", isPresented: hasDeletionWarning) {
            Button("OK") { deletionWarning = nil }
        } message: {
            Text(deletionWarning ?? "")
        }
        .alert("Server List Problem", isPresented: hasStoreError) {
            Button("OK") { model.store.clearError() }
        } message: {
            Text(model.store.lastError ?? "")
        }
    }

    private var hasDeletionWarning: Binding<Bool> {
        Binding(
            get: { deletionWarning != nil },
            set: { if !$0 { deletionWarning = nil } }
        )
    }

    /// Shows the store's load or save error, if any, until the user dismisses it.
    private var hasStoreError: Binding<Bool> {
        Binding(
            get: { model.store.lastError != nil },
            set: { if !$0 { model.store.clearError() } }
        )
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { serverPendingDeletion != nil },
            set: { if !$0 { serverPendingDeletion = nil } }
        )
    }

    private var sidebar: some View {
        @Bindable var model = model
        // Read the hosts file once per render rather than once per row.
        let hosts = PrivilegedTasks.readHostsFile()
        return List(selection: $model.selectedServerID) {
            ForEach(model.store.servers) { server in
                ServerRow(
                    server: server,
                    isActive: HostsFile.alreadyMaps(address: server.address, portal: server.portal, in: hosts)
                )
                    .tag(server.id)
                    .contextMenu {
                        Button("Edit…") { editorServer = server }
                        Button("Delete…", role: .destructive) { serverPendingDeletion = server }
                    }
            }
        }
        .navigationTitle("Servers")
        .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        // The Delete key removes the selected server, after confirming.
        .onDeleteCommand {
            if let selected = model.selectedServer { serverPendingDeletion = selected }
        }
        .overlay {
            if model.store.servers.isEmpty {
                ContentUnavailableView {
                    Label("No Servers", systemImage: "server.rack")
                } description: {
                    Text("Add a private server to get started.")
                } actions: {
                    Button("Add Server…") { isAddingServer = true }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Server", systemImage: "plus") { isAddingServer = true }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let server = model.selectedServer {
            ServerDetailView(
                server: server,
                onEdit: { editorServer = server },
                onDelete: { serverPendingDeletion = server }
            )
            .id(server.id)
        } else {
            ContentUnavailableView(
                "No Server Selected",
                systemImage: "sidebar.left",
                description: Text("Select a server, or add one.")
            )
        }
    }
}

/// A sidebar row: server name, its address, and a dot showing whether the game currently points at it.
private struct ServerRow: View {
    let server: Server
    let isActive: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "server.rack")
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(server.name)
                    .lineLimit(1)
                Text(server.address)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Circle()
                .fill(isActive ? Color.green : Color.secondary.opacity(0.35))
                .frame(width: 8, height: 8)
                .help(isActive ? "The game is pointed at this server" : "Not the active server")
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isActive ? "Active" : "")
    }
}

#Preview {
    ContentView()
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
