//
//  AppStorageLocations.swift
//  LatchKey
//

import Foundation

/// The folders and files LatchKey owns inside Application Support.
///
/// Nothing here touches the game folder; those paths live in `GameInstall`.
enum AppStorageLocations {
    /// `~/Library/Application Support/LatchKey`, created on first use.
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "LatchKey", directoryHint: .isDirectory)
    }

    /// Where the server list is persisted.
    static var serversFile: URL {
        supportDirectory.appending(path: "servers.json", directoryHint: .notDirectory)
    }

    /// Copies of the CA certificates the user added, one file per server.
    static var certificatesDirectory: URL {
        supportDirectory.appending(path: "CertificateAuthorities", directoryHint: .isDirectory)
    }

    /// Where the injected dylib writes its progress so the UI can show it.
    static var patchLogFile: URL {
        supportDirectory.appending(path: "patch.log", directoryHint: .notDirectory)
    }

    /// Creates a directory if it does not exist yet. Safe to call repeatedly.
    static func ensureDirectoryExists(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
