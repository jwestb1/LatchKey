//
//  GameLauncher.swift
//  LatchKey
//

import Foundation
import Observation

/// Prepares the client's settings file and launches the patched client with the injector loaded.
///
/// The client is started by running its executable directly rather than through `open`, because the
/// injector is passed in the environment and `open` hands the launch to `launchd`, which drops it.
@Observable
final class GameLauncher {
    enum LaunchError: LocalizedError {
        case injectorMissing
        case patchedClientMissing
        case serverIncomplete
        case alreadyRunning

        var errorDescription: String? {
            switch self {
            case .injectorMissing:
                "LatchKey's injector library is missing from the app bundle."
            case .patchedClientMissing:
                "The patched client has not been prepared yet."
            case .serverIncomplete:
                "This server is missing a valid address, portal or public key."
            case .alreadyRunning:
                "The game is already running from LatchKey. Quit it before launching again."
            }
        }
    }

    /// Lines the injector has written for the current launch, oldest first.
    private(set) var logLines: [String] = []

    /// True once the injector reports that the server key is in place.
    var isReady: Bool {
        logLines.contains { $0.hasSuffix("READY") }
    }

    private var runningProcess: Process?
    private var logTask: Task<Void, Never>?

    /// Whether the client LatchKey launched is still running. Stored (not read from `Process`) so the UI
    /// updates when the game quits; the process's termination handler clears it.
    private(set) var isRunning = false

    // MARK: - Configuration

    /// Writes `LatchKey.wtf`, seeding it from the user's `Config.wtf` the first time.
    ///
    /// The user's own `Config.wtf` is never modified; the client is pointed at this copy with `-config`
    /// so their normal retail settings and portal stay untouched.
    static func writeConfiguration(for server: Server, install: GameInstall) throws {
        let fileManager = FileManager.default
        let destination = install.latchKeyConfigFile

        var config: WTFConfig
        if let existing = try? String(contentsOf: destination, encoding: .utf8) {
            config = WTFConfig(text: existing)
        } else if let original = try? String(contentsOf: install.configFile, encoding: .utf8) {
            // Start from the user's settings so graphics and sound options carry over.
            config = WTFConfig(text: original)
        } else {
            config = WTFConfig()
        }

        config.set("portal", to: server.portal.trimmingCharacters(in: .whitespacesAndNewlines))

        try fileManager.createDirectory(at: install.wtfFolder, withIntermediateDirectories: true)
        try config.text.write(to: destination, atomically: true, encoding: .utf8)
    }

    // MARK: - Launching

    /// The injector library inside LatchKey.app.
    static var injectorURL: URL? {
        Bundle.main.url(forResource: "libLatchKeyInjector", withExtension: "dylib")
    }

    /// Launches the patched client for a server, with the injector loaded and configured.
    ///
    /// Returns once the process has started; the key patch happens inside the client and is reported
    /// through `logLines`.
    func launch(server: Server, install: GameInstall) throws {
        guard !isRunning else { throw LaunchError.alreadyRunning }
        guard server.isComplete else { throw LaunchError.serverIncomplete }
        guard let injector = Self.injectorURL else { throw LaunchError.injectorMissing }

        let executable = install.patchedClientApp
            .appending(path: "Contents/MacOS", directoryHint: .isDirectory)
            .appending(path: "World of Warcraft", directoryHint: .notDirectory)
        guard FileManager.default.isExecutableFile(atPath: executable.path(percentEncoded: false)) else {
            throw LaunchError.patchedClientMissing
        }

        try Self.writeConfiguration(for: server, install: install)

        // Start from an empty log so the UI only shows this launch.
        let logURL = AppStorageLocations.patchLogFile
        try AppStorageLocations.ensureDirectoryExists(at: AppStorageLocations.supportDirectory)
        try Data().write(to: logURL, options: .atomic)
        logLines = []

        var environment = ProcessInfo.processInfo.environment
        environment["DYLD_INSERT_LIBRARIES"] = injector.path(percentEncoded: false)
        environment["LATCHKEY_PUBLIC_KEY"] = server.normalizedPublicKey
        environment["LATCHKEY_REGION_GROUP"] = String(server.regionGroup)
        environment["LATCHKEY_LOG"] = logURL.path(percentEncoded: false)

        let process = Process()
        process.executableURL = executable
        // The client resolves its data relative to the bundle, so it must run from the Forever folder.
        process.currentDirectoryURL = install.foreverFolder
        process.arguments = ["-config", install.latchKeyConfigFile.lastPathComponent]
        process.environment = environment

        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.isRunning = false
                self?.runningProcess = nil
            }
        }

        try process.run()
        runningProcess = process
        isRunning = true
        startTailing(logURL)
    }

    /// Follows the injector's log file and publishes new lines as they appear.
    private func startTailing(_ url: URL) {
        logTask?.cancel()
        logTask = Task { [weak self] in
            var offset: UInt64 = 0
            var carry = ""
            while !Task.isCancelled {
                if let handle = try? FileHandle(forReadingFrom: url) {
                    defer { try? handle.close() }
                    try? handle.seek(toOffset: offset)
                    if let data = try? handle.readToEnd(), !data.isEmpty {
                        offset += UInt64(data.count)
                        carry += String(decoding: data, as: UTF8.self)
                        // Keep any partial final line until its newline arrives.
                        var parts = carry.components(separatedBy: "\n")
                        carry = parts.removeLast()
                        let newLines = parts.filter { !$0.isEmpty }
                        if !newLines.isEmpty {
                            await MainActor.run { self?.logLines.append(contentsOf: newLines) }
                        }
                    }
                }
                // One last read after the game quits picks up its final lines, then stop.
                guard let self, self.isRunning else { break }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    /// Stops following the log. The client keeps running; quitting it is up to the user.
    func stopTailing() {
        logTask?.cancel()
        logTask = nil
    }
}
