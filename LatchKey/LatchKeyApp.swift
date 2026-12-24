//
//  LatchKeyApp.swift
//  LatchKey
//

import SwiftUI

@main
struct LatchKeyApp: App {
    @State private var model = LatchKeyApp.makeModel()

    /// Launch argument UI tests pass so they work on a throwaway server list in the temporary folder and
    /// never read or change the user's real one.
    static let uiTestingArgument = "-LatchKeyUITesting"

    private static func makeModel() -> AppModel {
        guard ProcessInfo.processInfo.arguments.contains(uiTestingArgument) else { return AppModel() }
        let url = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-uitest-\(UUID().uuidString).json", directoryHint: .notDirectory)
        return AppModel(store: ServerStore(fileURL: url))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
