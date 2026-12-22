//
//  AppModel.swift
//  LatchKey
//

import Foundation
import Observation
import SwiftUI

/// Shared application state: the server list, the detected game install, and the launcher.
///
/// Injected into the SwiftUI environment so every view works from the same store and selection.
@MainActor
@Observable
final class AppModel {
    let store: ServerStore
    let launcher = GameLauncher()

    /// The current game folder. Persisted so a user who moved their install is not asked every launch.
    var gameInstall: GameInstall {
        didSet { Self.savedGameFolder = gameInstall.gameFolder }
    }

    /// The server currently shown in the detail pane.
    var selectedServerID: Server.ID?

    init(store: ServerStore = ServerStore()) {
        self.store = store
        if let saved = Self.savedGameFolder {
            gameInstall = GameInstall(gameFolder: saved)
        } else {
            gameInstall = GameInstall.detect() ?? GameInstall(gameFolder: GameInstall.defaultGameFolder)
        }
        selectedServerID = store.servers.first?.id
    }

    var selectedServer: Server? {
        guard let selectedServerID else { return nil }
        return store.server(withID: selectedServerID)
    }

    // MARK: - Persisted game folder

    private static let gameFolderDefaultsKey = "gameFolderPath"

    private static var savedGameFolder: URL? {
        get {
            guard let path = UserDefaults.standard.string(forKey: gameFolderDefaultsKey) else { return nil }
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        set {
            UserDefaults.standard.set(newValue?.path(percentEncoded: false), forKey: gameFolderDefaultsKey)
        }
    }
}
