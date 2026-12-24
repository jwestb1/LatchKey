//
//  AppModel.swift
//  LatchKey
//

import Foundation
import Observation
import SwiftUI

/// Shared application state: the server list, the detected game install, and the launcher.
///
/// Injected into the SwiftUI environment so every view works from the same store and selection.
@MainActor
@Observable
final class AppModel {
    let store: ServerStore
    let launcher = GameLauncher()

    /// The current game folder. Persisted so a user who moved their install is not asked every launch.
    var gameInstall: GameInstall {
        didSet { Self.savedGameFolder = gameInstall.gameFolder }
    }

    /// The server currently shown in the detail pane.
    var selectedServerID: Server.ID?

    /// Pass a store to use a custom file (previews, tests). The default store is created inside the
    /// initializer, because default arguments run outside the main actor and `ServerStore` is main-actor
    /// isolated.
    init(store: ServerStore? = nil) {
        let store = store ?? ServerStore()
        self.store = store
        if let saved = Self.savedGameFolder {
            gameInstall = GameInstall(gameFolder: saved)
        } else {
            gameInstall = GameInstall.detect() ?? GameInstall(gameFolder: GameInstall.defaultGameFolder)
        }
        selectedServerID = store.servers.first?.id
    }

    var selectedServer: Server? {
        guard let selectedServerID else { return nil }
        return store.server(withID: selectedServerID)
    }

    // MARK: - Adding, editing and deleting servers

    /// Saves a new or edited server, first copying a newly chosen CA certificate into LatchKey's storage.
    ///
    /// Shared by the guided Add Server flow and the Edit sheet so both store servers the same way.
    func saveServer(_ server: Server, certificateURL: URL?, isNew: Bool) async throws {
        var server = server
        server.name = server.name.trimmingCharacters(in: .whitespacesAndNewlines)
        server.address = server.address.trimmingCharacters(in: .whitespacesAndNewlines)
        server.portal = server.portal.trimmingCharacters(in: .whitespacesAndNewlines)
        server.publicKey = server.normalizedPublicKey

        if let certificateURL {
            let needsScope = certificateURL.startAccessingSecurityScopedResource()
            defer { if needsScope { certificateURL.stopAccessingSecurityScopedResource() } }

            // Refuse files that are not certificates before anything is stored.
            _ = try CertificateInspector.loadCertificate(at: certificateURL)

            let previous = isNew ? nil : store.server(withID: server.id)
            let previousURL = previous.flatMap(CertificateImporter.certificateURL(for:))
            await retirePreviousCertificate(at: previousURL, replacedBy: certificateURL, for: server.id)

            server.certificateFileName = try CertificateImporter.importCertificate(
                from: certificateURL, forServerID: server.id
            )

            // A different file extension leaves the old copy under another name; remove it.
            if let previousURL, previousURL.lastPathComponent != server.certificateFileName {
                try? FileManager.default.removeItem(at: previousURL)
            }
        }

        if isNew {
            store.add(server)
            selectedServerID = server.id
        } else {
            store.update(server)
        }
    }

    /// When a server's CA is replaced by a different one, stops trusting the old CA unless another saved
    /// server still uses it. Runs before the import, while the old file is still on disk to untrust.
    private func retirePreviousCertificate(at previousURL: URL?, replacedBy newURL: URL, for serverID: Server.ID) async {
        guard let previousURL,
              let previousData = try? Data(contentsOf: previousURL),
              previousData != (try? Data(contentsOf: newURL))
        else { return }
        let others = store.servers.filter { $0.id != serverID }
        if !Self.certificate(at: previousURL, isUsedByAnyOf: others) {
            await PrivilegedTasks.untrustCertificate(at: previousURL.path(percentEncoded: false))
        }
    }

    /// Forgets a server and cleans up what LatchKey set up for it, without disturbing other servers.
    ///
    /// The hosts entry is shared by every server, so it is only removed when it currently points at the
    /// server being deleted. Likewise the CA is only untrusted if no other saved server uses the same one.
    ///
    /// Returns a message for the user when the server was removed but its hosts entry could not be (for
    /// example because they declined the administrator prompt), or `nil` when everything was cleaned up.
    @discardableResult
    func deleteServer(_ server: Server) async -> String? {
        let remaining = store.servers.filter { $0.id != server.id }

        if let certificateURL = CertificateImporter.certificateURL(for: server),
           !Self.certificate(at: certificateURL, isUsedByAnyOf: remaining) {
            await PrivilegedTasks.untrustCertificate(at: certificateURL.path(percentEncoded: false))
        }

        var warning: String?
        if Self.shouldRemoveHostsEntry(deleting: server, remaining: remaining, hosts: PrivilegedTasks.readHostsFile()) {
            // The server is removed either way; the user may decline the administrator prompt.
            do {
                try await PrivilegedTasks.removeHostsEntry()
            } catch {
                warning = Self.hostsEntryLeftBehindMessage(serverName: server.name, reason: error)
            }
        }

        store.delete(server)
        if selectedServerID == server.id {
            selectedServerID = store.servers.first?.id
        }
        return warning
    }

    static func hostsEntryLeftBehindMessage(serverName: String, reason: Error) -> String {
        "\"\(serverName)\" was removed, but the hosts file still sends the game's portal to its address (\(reason.localizedDescription)) Playing another server replaces the entry, or delete the \"# LatchKey\" lines from /etc/hosts yourself."
    }

    /// Whether deleting `server` should clear LatchKey's hosts block: only when the block maps this
    /// server and no remaining server relies on the very same mapping.
    static func shouldRemoveHostsEntry(deleting server: Server, remaining: [Server], hosts: String) -> Bool {
        guard HostsFile.alreadyMaps(address: server.address, portal: server.portal, in: hosts) else { return false }
        return !remaining.contains { $0.address == server.address && $0.portal == server.portal }
    }

    /// Whether any of `servers` stores a certificate with the same contents as the file at `url`.
    static func certificate(at url: URL, isUsedByAnyOf servers: [Server]) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        return servers.contains { other in
            guard let otherURL = CertificateImporter.certificateURL(for: other) else { return false }
            return (try? Data(contentsOf: otherURL)) == data
        }
    }

    // MARK: - Persisted game folder

    private static let gameFolderDefaultsKey = "gameFolderPath"

    private static var savedGameFolder: URL? {
        get {
            guard let path = UserDefaults.standard.string(forKey: gameFolderDefaultsKey) else { return nil }
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        set {
            UserDefaults.standard.set(newValue?.path(percentEncoded: false), forKey: gameFolderDefaultsKey)
        }
    }
}
