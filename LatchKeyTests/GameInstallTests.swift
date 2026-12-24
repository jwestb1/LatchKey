//
//  GameInstallTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Game install detection")
struct GameInstallTests {
    /// Builds a fake `_forever_` folder with app bundles that only contain an Info.plist.
    private func makeInstall(originalBuild: String?, patchedBuild: String?) throws -> GameInstall {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-install-\(UUID().uuidString)", directoryHint: .isDirectory)
        let install = GameInstall(gameFolder: root)
        for (app, build) in [(install.originalClientApp, originalBuild), (install.patchedClientApp, patchedBuild)] {
            guard let build else { continue }
            let contents = app.appending(path: "Contents", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleVersion": build], format: .xml, options: 0
            )
            try plist.write(to: contents.appending(path: "Info.plist"))
        }
        return install
    }

    private func remove(_ install: GameInstall) {
        try? FileManager.default.removeItem(at: install.gameFolder)
    }

    @Test("A folder without the Forever client is not valid")
    func missingClient() throws {
        let install = try makeInstall(originalBuild: nil, patchedBuild: nil)
        defer { remove(install) }
        #expect(!install.isValid)
        #expect(install.clientBuild == nil)
        #expect(!install.isPatchedClientUpToDate)
    }

    @Test("The client build is read from Info.plist")
    func readsBuild() throws {
        let install = try makeInstall(originalBuild: "1.60.1.71346", patchedBuild: nil)
        defer { remove(install) }
        #expect(install.isValid)
        #expect(install.clientBuild == "1.60.1.71346")
        #expect(!install.isPatchedClientUpToDate, "no patched copy yet")
    }

    @Test("The patched copy is up to date only when its build matches")
    func patchedCopyMatchesBuild() throws {
        let current = try makeInstall(originalBuild: "1.60.1.71346", patchedBuild: "1.60.1.71346")
        defer { remove(current) }
        #expect(current.isPatchedClientUpToDate)

        let stale = try makeInstall(originalBuild: "1.60.2.72000", patchedBuild: "1.60.1.71346")
        defer { remove(stale) }
        #expect(!stale.isPatchedClientUpToDate, "a Blizzard update must trigger a new copy")
    }

    @Test("LatchKey's own files live next to the client, separate from the user's Config.wtf")
    func paths() {
        let install = GameInstall(gameFolder: URL(filePath: "/Applications/World of Warcraft", directoryHint: .isDirectory))
        #expect(install.patchedClientApp.lastPathComponent == "LatchKey Client.app")
        #expect(install.latchKeyConfigFile.lastPathComponent == "LatchKey.wtf")
        #expect(install.latchKeyConfigFile.deletingLastPathComponent() == install.configFile.deletingLastPathComponent())
        #expect(install.latchKeyConfigFile != install.configFile)
    }
}
