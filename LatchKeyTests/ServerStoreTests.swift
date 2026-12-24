//
//  ServerStoreTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@MainActor
@Suite("Server store persistence")
struct ServerStoreTests {
    /// A unique temp file per test so runs never collide.
    private func tempFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "latchkey-test-\(UUID().uuidString).json", directoryHint: .notDirectory)
    }

    private func sampleServer(name: String = "Realm") -> Server {
        var server = Server()
        server.name = name
        server.address = "10.0.0.1"
        return server
    }

    @Test("A fresh store with no file starts empty")
    func startsEmpty() {
        let store = ServerStore(fileURL: tempFileURL())
        #expect(store.servers.isEmpty)
    }

    @Test("Adding a server persists it to disk")
    func addPersists() throws {
        let url = tempFileURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = ServerStore(fileURL: url)
        store.add(sampleServer())
        #expect(store.servers.count == 1)

        // A second store reading the same file sees the saved server.
        let reloaded = ServerStore(fileURL: url)
        #expect(reloaded.servers.count == 1)
        #expect(reloaded.servers.first?.name == "Realm")
    }

    @Test("Updating a server changes it without adding a duplicate")
    func updateReplaces() throws {
        let url = tempFileURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = ServerStore(fileURL: url)
        var server = sampleServer()
        store.add(server)

        server.name = "Renamed"
        store.update(server)

        #expect(store.servers.count == 1)
        #expect(store.servers.first?.name == "Renamed")

        let reloaded = ServerStore(fileURL: url)
        #expect(reloaded.servers.first?.name == "Renamed")
    }

    @Test("Updating a server that is not in the store does nothing")
    func updateUnknownIsNoOp() {
        let store = ServerStore(fileURL: tempFileURL())
        store.add(sampleServer())
        store.update(sampleServer(name: "Ghost")) // different id
        #expect(store.servers.count == 1)
        #expect(store.servers.first?.name == "Realm")
    }

    @Test("Deleting a server removes it from disk")
    func deleteRemoves() throws {
        let url = tempFileURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let store = ServerStore(fileURL: url)
        let server = sampleServer()
        store.add(server)
        store.delete(server)
        #expect(store.servers.isEmpty)

        let reloaded = ServerStore(fileURL: url)
        #expect(reloaded.servers.isEmpty)
    }

    @Test("Lookup by id returns the matching server")
    func lookupByID() {
        let store = ServerStore(fileURL: tempFileURL())
        let server = sampleServer()
        store.add(server)
        #expect(store.server(withID: server.id)?.name == "Realm")
        #expect(store.server(withID: UUID()) == nil)
    }

    @Test("Multiple servers keep their insertion order")
    func preservesOrder() {
        let store = ServerStore(fileURL: tempFileURL())
        store.add(sampleServer(name: "First"))
        store.add(sampleServer(name: "Second"))
        store.add(sampleServer(name: "Third"))
        #expect(store.servers.map(\.name) == ["First", "Second", "Third"])
    }

    private func removeFileAndBackups(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: url)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        where name.hasPrefix(url.lastPathComponent + ".unreadable-") {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// Regression test: an unreadable list used to be silently overwritten by the next save.
    @Test("An unreadable server list is backed up before anything overwrites it")
    func backsUpUnreadableFile() throws {
        let url = tempFileURL()
        let original = Data("[{\"id\":\"not-a-uuid\",\"name\":\"My important server\"}]".utf8)
        try original.write(to: url)
        let folder = url.deletingLastPathComponent()
        defer { removeFileAndBackups(url) }

        let store = ServerStore(fileURL: url)
        #expect(store.servers.isEmpty)
        let error = try #require(store.lastError)
        #expect(error.contains(".unreadable-"))

        store.add(sampleServer(name: "New"))

        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasPrefix(url.lastPathComponent + ".unreadable-") }
        #expect(backups.count == 1)
        let backup = try #require(backups.first)
        #expect(try Data(contentsOf: folder.appending(path: backup)) == original)
    }

    @Test("Dismissing the error clears it")
    func clearsError() throws {
        let url = tempFileURL()
        try Data("garbage".utf8).write(to: url)
        defer { removeFileAndBackups(url) }
        let store = ServerStore(fileURL: url)
        #expect(store.lastError != nil)
        store.clearError()
        #expect(store.lastError == nil)
    }
}
