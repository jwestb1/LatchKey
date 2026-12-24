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
        // Use a throwaway server list so tests never touch the user's real servers.
        app.launchArguments += ["-LatchKeyUITesting"]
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

    @Test("The Add Server guide walks through every step and adds the server")
    func addServerGuide() throws {
        let app = launchedApp()
        #expect(app.windows.firstMatch.waitForExistence(timeout: 10))

        // The test store starts empty, so the empty-state button is shown.
        let start = app.buttons["Add Server…"]
        try #require(start.waitForExistence(timeout: 5))
        start.click()

        let sheet = app.sheets.firstMatch
        try #require(sheet.waitForExistence(timeout: 5))
        let next = sheet.buttons["Next"]

        // Step 1: name.
        #expect(!next.isEnabled, "Next stays disabled until a name is entered")
        let name = sheet.textFields["serverName"]
        name.click()
        name.typeText("UI Test Realm")
        next.click()

        // Step 2: address. An invalid one is explained and blocks Next.
        let address = sheet.textFields["serverAddress"]
        try #require(address.waitForExistence(timeout: 5))
        address.click()
        address.typeText("http://bad")
        #expect(sheet.descendants(matching: .any)["serverAddressWarning"].firstMatch.waitForExistence(timeout: 2))
        #expect(!next.isEnabled)
        address.typeKey("a", modifierFlags: .command)
        address.typeText("192.168.1.50")
        #expect(next.isEnabled)
        next.click()

        // Step 3: certificate (optional), step 4: standard settings.
        next.click()
        next.click()

        // Step 5: review and add.
        let add = sheet.buttons["Add Server"]
        try #require(add.waitForExistence(timeout: 5))
        add.click()

        #expect(sheet.waitForNonExistence(timeout: 5))
        #expect(app.staticTexts["UI Test Realm"].waitForExistence(timeout: 5))
    }
}
