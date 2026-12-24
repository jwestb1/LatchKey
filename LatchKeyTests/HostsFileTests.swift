//
//  HostsFileTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Hosts file block management")
struct HostsFileTests {
    private let baseHosts = """
    127.0.0.1\tlocalhost
    255.255.255.255\tbroadcasthost
    ::1\tlocalhost
    """ + "\n"

    @Test("Applying a block adds the mapping and keeps the user's lines")
    func addsBlock() {
        let result = HostsFile.applying(address: "1.2.3.4", portal: "trinity.actual.battle.net", to: baseHosts)
        #expect(result.contains("localhost"))
        #expect(result.contains("broadcasthost"))
        #expect(result.contains(HostsFile.beginMarker))
        #expect(result.contains(HostsFile.endMarker))
        #expect(HostsFile.alreadyMaps(address: "1.2.3.4", portal: "trinity.actual.battle.net", in: result))
    }

    @Test("Switching server replaces the block instead of stacking a second one")
    func replacesBlock() {
        let first = HostsFile.applying(address: "1.2.3.4", portal: "trinity.actual.battle.net", to: baseHosts)
        let second = HostsFile.applying(address: "9.9.9.9", portal: "trinity.actual.battle.net", to: first)
        // Exactly one managed block.
        #expect(second.components(separatedBy: HostsFile.beginMarker).count - 1 == 1)
        #expect(!second.contains("1.2.3.4"))
        #expect(second.contains("9.9.9.9"))
        #expect(!HostsFile.alreadyMaps(address: "1.2.3.4", portal: "trinity.actual.battle.net", in: second))
    }

    @Test("Removing the block restores the original file exactly")
    func removesBlockExactly() {
        let withBlock = HostsFile.applying(address: "1.2.3.4", portal: "trinity.actual.battle.net", to: baseHosts)
        let removed = HostsFile.removingBlock(from: withBlock)
        #expect(removed == baseHosts)
    }

    @Test("Removing when there is no block leaves the file unchanged")
    func removeNoBlockIsNoOp() {
        #expect(HostsFile.removingBlock(from: baseHosts) == baseHosts)
    }

    @Test("alreadyMaps is false when the portal matches but the address does not")
    func detectsAddressMismatch() {
        let withBlock = HostsFile.applying(address: "1.2.3.4", portal: "trinity.actual.battle.net", to: baseHosts)
        #expect(!HostsFile.alreadyMaps(address: "5.6.7.8", portal: "trinity.actual.battle.net", in: withBlock))
    }

    @Test("A hosts file without a trailing newline still gets a clean block")
    func handlesNoTrailingNewline() {
        let noNewline = "127.0.0.1\tlocalhost"
        let result = HostsFile.applying(address: "1.2.3.4", portal: "p.example.net", to: noNewline)
        #expect(result.contains("127.0.0.1\tlocalhost"))
        #expect(HostsFile.alreadyMaps(address: "1.2.3.4", portal: "p.example.net", in: result))
        // No run-together line between the user's content and our marker.
        #expect(!result.contains("localhost# LatchKey"))
    }

    /// Regression test: markers followed by "\r" were not recognised, so applying a server added a
    /// second block instead of replacing the first.
    @Test("A hosts file with Windows line endings gets its block replaced, not duplicated")
    func handlesCRLF() {
        let crlf = "127.0.0.1\tlocalhost\r\n# LatchKey start\r\n1.1.1.1\ttrinity.actual.battle.net\r\n# LatchKey end\r\n"
        #expect(HostsFile.alreadyMaps(address: "1.1.1.1", portal: "trinity.actual.battle.net", in: crlf))
        let result = HostsFile.applying(address: "2.2.2.2", portal: "trinity.actual.battle.net", to: crlf)
        #expect(result.components(separatedBy: HostsFile.beginMarker).count == 2)
        #expect(!result.contains("1.1.1.1"))
        #expect(result.contains("127.0.0.1\tlocalhost"))
    }

    @Test("Indented markers are still recognised")
    func handlesIndentedMarkers() {
        let hosts = "127.0.0.1\tlocalhost\n  # LatchKey start\n1.1.1.1\ttrinity.actual.battle.net\n\t# LatchKey end\n"
        #expect(HostsFile.alreadyMaps(address: "1.1.1.1", portal: "trinity.actual.battle.net", in: hosts))
        #expect(HostsFile.removingBlock(from: hosts) == "127.0.0.1\tlocalhost\n")
    }

    @Test("A mapping outside the LatchKey block does not count")
    func ignoresMappingOutsideBlock() {
        let hosts = "1.1.1.1\ttrinity.actual.battle.net\n"
        #expect(!HostsFile.alreadyMaps(address: "1.1.1.1", portal: "trinity.actual.battle.net", in: hosts))
    }
}
