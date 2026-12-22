//
//  GameInstall.swift
//  LatchKey
//

import Foundation

/// Locates the WoW Forever client and reads its version.
///
/// The Forever client lives in the `_forever_` folder of a normal World of Warcraft installation. The
/// client finds its data relative to its own bundle, so the patched copy LatchKey launches has to sit in
/// that same folder rather than somewhere of our own choosing.
struct GameInstall: Hashable {
    /// The World of Warcraft folder, the one that contains `_forever_`.
    let gameFolder: URL

    /// Default Battle.net install location.
    static let defaultGameFolder = URL(filePath: "/Applications/World of Warcraft", directoryHint: .isDirectory)

    static let foreverFolderName = "_forever_"
    static let clientAppName = "World of Warcraft.app"

    /// The ad-hoc re-signed copy LatchKey launches. Blizzard's own app uses the hardened runtime, which
    /// stops anything from injecting into it, so the copy is the only one we can patch.
    static let patchedClientAppName = "LatchKey Client.app"

    // MARK: - Paths

    var foreverFolder: URL {
        gameFolder.appending(path: Self.foreverFolderName, directoryHint: .isDirectory)
    }

    /// Blizzard's untouched client.
    var originalClientApp: URL {
        foreverFolder.appending(path: Self.clientAppName, directoryHint: .isDirectory)
    }

    /// The copy LatchKey creates, re-signs and launches.
    var patchedClientApp: URL {
        foreverFolder.appending(path: Self.patchedClientAppName, directoryHint: .isDirectory)
    }

    var wtfFolder: URL {
        foreverFolder.appending(path: "WTF", directoryHint: .isDirectory)
    }

    /// The user's own settings file. LatchKey reads it once and never writes to it.
    var configFile: URL {
        wtfFolder.appending(path: "Config.wtf", directoryHint: .notDirectory)
    }

    /// The settings file LatchKey owns and passes to the client with `-config`.
    var latchKeyConfigFile: URL {
        wtfFolder.appending(path: "LatchKey.wtf", directoryHint: .notDirectory)
    }

    // MARK: - Detection

    /// True when this folder really contains a Forever client.
    var isValid: Bool {
        FileManager.default.fileExists(atPath: originalClientApp.path(percentEncoded: false))
    }

    /// The client's full build, for example `1.60.1.71346`. The server must accept this build number.
    var clientBuild: String? {
        Self.bundleVersion(ofAppAt: originalClientApp)
    }

    /// The build of the copy LatchKey launches, or `nil` when the copy does not exist yet.
    var patchedClientBuild: String? {
        Self.bundleVersion(ofAppAt: patchedClientApp)
    }

    /// Whether the patched copy exists and matches the client Blizzard currently has installed.
    /// A mismatch means Blizzard updated the client and the copy has to be made again.
    var isPatchedClientUpToDate: Bool {
        guard let build = clientBuild, let patchedBuild = patchedClientBuild else { return false }
        return build == patchedBuild
    }

    /// Reads `CFBundleVersion` from an app bundle.
    private static func bundleVersion(ofAppAt url: URL) -> String? {
        let plistURL = url.appending(path: "Contents/Info.plist", directoryHint: .notDirectory)
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["CFBundleVersion"] as? String
    }

    /// Returns the default install if it holds a Forever client, otherwise `nil` so the user can pick one.
    static func detect() -> GameInstall? {
        let install = GameInstall(gameFolder: defaultGameFolder)
        return install.isValid ? install : nil
    }
}
