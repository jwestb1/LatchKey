//
//  LatchKeyApp.swift
//  LatchKey
//

import SwiftUI

@main
struct LatchKeyApp: App {
    @State private var model = AppModel()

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
