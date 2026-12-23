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

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selectedServerID) {
                ForEach(model.store.servers) { server in
                    Label(server.name, systemImage: "server.rack")
                        .tag(server.id)
                        .contextMenu {
                            Button("Edit…") { editorServer = server }
                            Button("Delete", role: .destructive) { delete(server) }
                        }
                }
            }
            .navigationTitle("Servers")
            .overlay {
                if model.store.servers.isEmpty {
                    ContentUnavailableView(
                        "No Servers",
                        systemImage: "server.rack",
                        description: Text("Add a private server to get started.")
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Server", systemImage: "plus") { isAddingServer = true }
                }
            }
        } detail: {
            if let server = model.selectedServer {
                ServerDetailView(server: server, onEdit: { editorServer = server })
                    .id(server.id)
            } else {
                ContentUnavailableView(
                    "No Server Selected",
                    systemImage: "sidebar.left",
                    description: Text("Select a server, or add one.")
                )
            }
        }
        .sheet(isPresented: $isAddingServer) {
            ServerEditorView(mode: .add)
        }
        .sheet(item: $editorServer) { server in
            ServerEditorView(mode: .edit(server))
        }
    }

    private func delete(_ server: Server) {
        // Best-effort: remove the hosts block and untrust the CA before forgetting the server.
        if let certificatePath = CertificateImporter.certificateURL(for: server)?.path(percentEncoded: false) {
            PrivilegedTasks.untrustCertificate(at: certificatePath)
        }
        try? PrivilegedTasks.removeHostsEntry()
        model.store.delete(server)
        if model.selectedServerID == server.id {
            model.selectedServerID = model.store.servers.first?.id
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
