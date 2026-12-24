//
//  ServerStore.swift
//  LatchKey
//

import Foundation
import Observation

/// The saved server list, persisted as JSON in Application Support.
///
/// Saving happens immediately after every change so the list survives a crash of the game or the app.
@Observable
final class ServerStore {
    private(set) var servers: [Server] = []

    /// Set when loading or saving failed, so the UI can tell the user instead of silently losing data.
    private(set) var lastError: String?

    private let fileURL: URL

    init(fileURL: URL = AppStorageLocations.serversFile) {
        self.fileURL = fileURL
        load()
    }

    // MARK: - Reading and writing

    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            servers = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            servers = try JSONDecoder().decode([Server].self, from: data)
            lastError = nil
        } catch {
            // The list starts empty, and the next save would overwrite the file. Keep a copy first so the
            // user's servers can be recovered.
            servers = []
            var message = "Could not read the server list: \(error.localizedDescription)"
            if let backup = backUpUnreadableFile() {
                message += " A copy of the file was saved as \"\(backup.lastPathComponent)\" next to it."
            }
            lastError = message
        }
    }

    /// Copies the unreadable list to `servers.json.unreadable-<timestamp>` and returns the copy's URL.
    private func backUpUnreadableFile() -> URL? {
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let backup = fileURL.deletingLastPathComponent()
            .appending(path: "\(fileURL.lastPathComponent).unreadable-\(stamp)", directoryHint: .notDirectory)
        do {
            try FileManager.default.copyItem(at: fileURL, to: backup)
            return backup
        } catch {
            return nil
        }
    }

    /// Dismisses `lastError` once the user has seen it.
    func clearError() {
        lastError = nil
    }

    private func save() {
        do {
            try AppStorageLocations.ensureDirectoryExists(at: fileURL.deletingLastPathComponent())
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(servers).write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = "Could not save the server list: \(error.localizedDescription)"
        }
    }

    // MARK: - Editing

    func add(_ server: Server) {
        servers.append(server)
        save()
    }

    /// Replaces the stored server that has the same id. Does nothing if it is no longer in the list.
    func update(_ server: Server) {
        guard let index = servers.firstIndex(where: { $0.id == server.id }) else { return }
        servers[index] = server
        save()
    }

    /// Removes the server and the CA certificate copied for it.
    ///
    /// Trusting and untrusting the certificate in the System keychain is handled separately, because it
    /// needs an administrator prompt.
    func delete(_ server: Server) {
        servers.removeAll { $0.id == server.id }
        if let fileName = server.certificateFileName {
            let url = AppStorageLocations.certificatesDirectory.appending(path: fileName, directoryHint: .notDirectory)
            try? FileManager.default.removeItem(at: url)
        }
        save()
    }

    func server(withID id: Server.ID) -> Server? {
        servers.first { $0.id == id }
    }
}
