//
//  HostResolverTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Looking up a server's IP address")
struct HostResolverTests {
    @Test("An IP address is used as it is", arguments: ["10.0.0.5", "fd00::1"])
    func ipAddressUnchanged(address: String) async throws {
        #expect(try await HostResolver.ipAddress(for: address) == address)
    }

    @Test("A hostname becomes an IPv4 address")
    func resolvesHostname() async throws {
        #expect(try await HostResolver.ipAddress(for: "localhost") == "127.0.0.1")
    }

    /// `.invalid` is reserved and never resolves.
    @Test("Names that cannot be looked up are reported", arguments: ["latchkey-test.invalid", "bad name", ""])
    func unknownHostname(address: String) async {
        await #expect(throws: HostResolver.ResolveError.self) {
            try await HostResolver.ipAddress(for: address)
        }
    }

    @Test("The current address is kept while it is still valid, then IPv4 is preferred")
    func choosesAddress() {
        let candidates = ["fd00::1", "10.0.0.1", "10.0.0.2"]
        #expect(HostResolver.choose(from: candidates, keeping: "10.0.0.2") == "10.0.0.2")
        #expect(HostResolver.choose(from: candidates, keeping: "10.9.9.9") == "10.0.0.1")
        #expect(HostResolver.choose(from: candidates, keeping: nil) == "10.0.0.1")
        #expect(HostResolver.choose(from: ["fd00::1"], keeping: nil) == "fd00::1")
        #expect(HostResolver.choose(from: [], keeping: "10.0.0.1") == nil)
    }
}
