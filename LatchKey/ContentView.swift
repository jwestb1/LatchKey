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
            ServerEditorView(mode: .edit(server))
        }
        .confirmationDialog(
            "Delete \"\(serverPendingDeletion?.name ?? "")\"?",
            isPresented: isConfirmingDeletion,
            presenting: serverPendingDeletion
        ) { server in
            Button("Delete Server", role: .destructive) { model.deleteServer(server) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes the server and its stored certificate from LatchKey. If the game is currently pointed at this server, you may be asked for your password to undo that.")
        }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { serverPendingDeletion != nil },
            set: { if !$0 { serverPendingDeletion = nil } }
        )
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(selection: $model.selectedServerID) {
            ForEach(model.store.servers) { server in
                Label(server.name, systemImage: "server.rack")
                    .tag(server.id)
                    .contextMenu {
                        Button("Edit…") { editorServer = server }
                        Button("Delete…", role: .destructive) { serverPendingDeletion = server }
                    }
            }
        }
        .navigationTitle("Servers")
        // The Delete key removes the selected server, after confirming.
        .onDeleteCommand {
            if let selected = model.selectedServer { serverPendingDeletion = selected }
        }
        .safeAreaInset(edge: .bottom) { sidebarButtons }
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

    /// Add and remove buttons under the server list, in the style of macOS list editors.
    private var sidebarButtons: some View {
        HStack(spacing: 0) {
            Button("Add Server", systemImage: "plus") { isAddingServer = true }
            Button("Delete Server", systemImage: "minus") {
                if let selected = model.selectedServer { serverPendingDeletion = selected }
            }
            .disabled(model.selectedServer == nil)
            Spacer()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(8)
    }
}

#Preview {
    ContentView()
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
