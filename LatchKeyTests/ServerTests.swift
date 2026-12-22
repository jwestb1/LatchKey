//
//  ServerTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Server validation")
struct ServerTests {
    /// A server that is valid in every field, as a starting point for mutation.
    private func validServer() -> Server {
        var server = Server()
        server.name = "Test Realm"
        server.address = "192.168.1.10"
        server.portal = Server.defaultPortal
        server.publicKey = Server.trinityCorePublicKey
        server.regionGroup = 8
        return server
    }

    @Test("A fully specified server is complete")
    func completeServer() {
        #expect(validServer().isComplete)
    }

    @Test("Defaults for a brand-new server are sensible")
    func newServerDefaults() {
        let server = Server()
        #expect(server.portal == "trinity.actual.battle.net")
        #expect(server.regionGroup == 8)
        #expect(server.publicKey == Server.trinityCorePublicKey)
        // No name or address yet, so it is not ready to save.
        #expect(!server.isComplete)
    }

    @Test("Public key must be exactly 64 hex characters", arguments: [
        ("02596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC69", true),  // stock key
        ("02596f0d0c061a8b30745988fd72c59e29ec367fb0f341f28e0f08d037bafc69", true),  // lowercase accepted
        ("02596F0D", false),                                                          // too short
        ("02596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC6", false),  // 63 chars
        ("02596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC699", false), // 65 chars
        ("ZZ596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC69", false),  // non-hex
    ])
    func publicKeyValidation(key: String, expected: Bool) {
        var server = validServer()
        server.publicKey = key
        #expect(server.hasValidPublicKey == expected)
    }

    @Test("Whitespace around the public key is tolerated")
    func publicKeyTrimming() {
        var server = validServer()
        server.publicKey = "  \(Server.trinityCorePublicKey)\n"
        #expect(server.hasValidPublicKey)
        #expect(server.normalizedPublicKey == Server.trinityCorePublicKey)
    }

    @Test("Region group must be 2–12 and never 9", arguments: [
        (1, false), (2, true), (8, true), (9, false), (12, true), (13, false),
    ])
    func regionGroupValidation(group: Int, expected: Bool) {
        var server = validServer()
        server.regionGroup = group
        #expect(server.hasValidRegionGroup == expected)
    }

    @Test("Address must be present and contain no spaces")
    func addressValidation() {
        var server = validServer()
        server.address = ""
        #expect(!server.hasValidAddress)
        server.address = "has space"
        #expect(!server.hasValidAddress)
        server.address = "server.example.com"
        #expect(server.hasValidAddress)
    }

    @Test("Portal must look like a hostname")
    func portalValidation() {
        var server = validServer()
        server.portal = ""
        #expect(!server.hasValidPortal)
        server.portal = "nodot"
        #expect(!server.hasValidPortal)
        server.portal = "trinity.actual.battle.net"
        #expect(server.hasValidPortal)
    }

    @Test("A blank name makes the server incomplete")
    func nameRequired() {
        var server = validServer()
        server.name = "   "
        #expect(!server.isComplete)
    }

    @Test("Servers round-trip through Codable")
    func codableRoundTrip() throws {
        let server = validServer()
        let data = try JSONEncoder().encode(server)
        let decoded = try JSONDecoder().decode(Server.self, from: data)
        #expect(decoded == server)
    }
}
