//
//  LatchKeyUITests.swift
//  LatchKeyUITests
//

import Testing
import XCUIAutomation

@MainActor
struct LatchKeyUITests {
    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        // Ignore saved window state: if the app last quit with its window closed, macOS would otherwise
        // relaunch it with no windows and the test would depend on how the app was used before.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        return app
    }

    @Test("The app launches, shows a window, and stays in the foreground")
    func launchesWithWindow() {
        let app = launchedApp()
        #expect(app.windows.firstMatch.waitForExistence(timeout: 10))
        // Confirm it is actually running, not crashed on launch.
        #expect(app.wait(for: .runningForeground, timeout: 10))
    }
}
