//
//  ClientPatcherTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

/// Runs the real copy, `xattr` and `codesign` steps against a small fake client bundle.
@Suite("Client preparation")
struct ClientPatcherTests {
    private func makeFakeInstall() throws -> GameInstall {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-patcher-\(UUID().uuidString)", directoryHint: .isDirectory)
        let install = GameInstall(gameFolder: root)
        let contents = install.originalClientApp.appending(path: "Contents", directoryHint: .isDirectory)
        let macOS = contents.appending(path: "MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: macOS.appending(path: "World of Warcraft"))
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleExecutable": "World of Warcraft",
            "CFBundleIdentifier": "com.example.latchkey.fakeclient",
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1.60.1.71346",
        ], format: .xml, options: 0)
        try plist.write(to: contents.appending(path: "Info.plist"))
        return install
    }

    @Test("The copy is signed and only appears under its final name when complete")
    func preparesSignedCopy() async throws {
        let install = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: install.gameFolder) }

        // A copy left half-finished by an earlier crash must not survive.
        let staging = install.foreverFolder.appending(path: GameInstall.patchedClientAppName + ".partial")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        #expect(!install.isPatchedClientUpToDate)

        try await ClientPatcher.prepareClient(install: install)

        #expect(install.isPatchedClientUpToDate)
        #expect(!FileManager.default.fileExists(atPath: staging.path(percentEncoded: false)))
        let verify = try ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", install.patchedClientApp.path(percentEncoded: false)])
        #expect(verify.status == 0, "codesign --verify: \(verify.output)")
    }

    @Test("Preparing again replaces the previous copy")
    func rebuildsCopy() async throws {
        let install = try makeFakeInstall()
        defer { try? FileManager.default.removeItem(at: install.gameFolder) }

        try await ClientPatcher.prepareClient(install: install)
        let marker = install.patchedClientApp.appending(path: "Contents/stale-marker")
        try Data().write(to: marker)

        try await ClientPatcher.prepareClient(install: install)
        #expect(install.isPatchedClientUpToDate)
        #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
    }

    @Test("Preparing without an original client fails without creating anything")
    func missingOriginal() async {
        let install = GameInstall(gameFolder: FileManager.default.temporaryDirectory.appending(path: "latchkey-none-\(UUID().uuidString)"))
        await #expect(throws: ClientPatcher.PatchError.self) {
            try await ClientPatcher.prepareClient(install: install)
        }
        #expect(!FileManager.default.fileExists(atPath: install.gameFolder.path(percentEncoded: false)))
    }
}
