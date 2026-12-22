//
//  SettingsView.swift
//  LatchKey
//

import SwiftUI
import UniformTypeIdentifiers

/// App settings: where the WoW Forever install lives.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var isPickingFolder = false

    private var install: GameInstall { model.gameInstall }

    var body: some View {
        Form {
            Section("Game Folder") {
                LabeledContent("Location") {
                    Text(install.gameFolder.path(percentEncoded: false))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if install.isValid {
                    Label("Forever client found (build \(install.clientBuild ?? "unknown"))",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.caption)
                } else {
                    Label("No Forever client in this folder.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
                Button("Choose Folder…") { isPickingFolder = true }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 220)
        .fileImporter(
            isPresented: $isPickingFolder,
            allowedContentTypes: [.folder]
        ) { result in
            if case .success(let url) = result {
                let needsScope = url.startAccessingSecurityScopedResource()
                defer { if needsScope { url.stopAccessingSecurityScopedResource() } }
                model.gameInstall = GameInstall(gameFolder: url)
            }
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppModel(store: ServerStore(fileURL: URL(filePath: "/tmp/latchkey-preview.json"))))
}
