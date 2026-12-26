//
//  ServerDeletionTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@MainActor
@Suite("Deleting a server only clears its own hosts entry")
struct ServerDeletionTests {
    private func server(address: String, portal: String = Server.defaultPortal) -> Server {
        var server = Server()
        server.name = address
        server.address = address
        server.portal = portal
        return server
    }

    private func hosts(mapping server: Server) -> String {
        HostsFile.applying(ipAddress: server.address, portal: server.portal, to: "127.0.0.1\tlocalhost\n")
    }

    @Test("Deleting the server the hosts entry points at removes the entry")
    func removesOwnEntry() {
        let active = server(address: "10.0.0.1")
        #expect(AppModel.shouldRemoveHostsEntry(deleting: active, remaining: [], hosts: hosts(mapping: active)))
    }

    @Test("Deleting a different server leaves the active server's entry alone")
    func keepsOtherServersEntry() {
        let active = server(address: "10.0.0.1")
        let other = server(address: "10.0.0.2")
        #expect(!AppModel.shouldRemoveHostsEntry(deleting: other, remaining: [active], hosts: hosts(mapping: active)))
    }

    @Test("The entry is kept when another saved server uses the same mapping")
    func keepsSharedEntry() {
        let first = server(address: "10.0.0.1")
        let duplicate = server(address: "10.0.0.1")
        #expect(!AppModel.shouldRemoveHostsEntry(deleting: first, remaining: [duplicate], hosts: hosts(mapping: first)))
    }

    @Test("Nothing is removed when there is no LatchKey hosts entry")
    func noEntry() {
        let active = server(address: "10.0.0.1")
        #expect(!AppModel.shouldRemoveHostsEntry(deleting: active, remaining: [], hosts: "127.0.0.1\tlocalhost\n"))
    }
}
