//
//  ClientPatcher.swift
//  LatchKey
//

import Foundation

/// Prepares the ad-hoc re-signed client copy that LatchKey can inject into.
///
/// Blizzard's own client uses the hardened runtime, so nothing can load a library into it. LatchKey makes
/// a copy next to it, strips the copy's extended attributes, and re-signs it ad-hoc. That copy accepts
/// `DYLD_INSERT_LIBRARIES`, which is how the key patch gets in. No file of Blizzard's is changed.
///
/// The recipe was verified on macOS 27.2.1:
///   1. copy `World of Warcraft.app` → `LatchKey Client.app`
///   2. `xattr -cr` the copy (the inherited `com.apple.provenance` attribute otherwise blocks injection)
///   3. `codesign --force --deep --sign -` (ad-hoc; `--deep` re-signs the nested voice-proxy helper and
///      seals the `icudt78l.dat` data file that sits in `Contents/MacOS`)
enum ClientPatcher {
    enum PatchError: LocalizedError {
        case originalMissing
        case commandFailed(tool: String, output: String)

        var errorDescription: String? {
            switch self {
            case .originalMissing:
                "The original World of Warcraft client was not found to copy from."
            case .commandFailed(let tool, let output):
                "\(tool) failed: \(output)"
            }
        }
    }

    /// Whether the patched copy exists and matches the installed client build.
    static func isPrepared(install: GameInstall) -> Bool {
        install.isPatchedClientUpToDate
    }

    /// Creates (or rebuilds) the re-signed client copy. Safe to call again after a client update.
    ///
    /// Runs off the main actor because the copy and signing take a few seconds.
    static func prepareClient(install: GameInstall) async throws {
        guard install.isValid else { throw PatchError.originalMissing }

        let fileManager = FileManager.default
        let source = install.originalClientApp
        let destination = install.patchedClientApp

        try await Task.detached(priority: .userInitiated) {
            // Start from a clean copy so a previous, differently-signed copy never lingers.
            if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: source, to: destination)

            let path = destination.path(percentEncoded: false)
            try run("/usr/bin/xattr", ["-cr", path])
            try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", path])
        }.value
    }

    /// Runs a tool and throws with its output if it exits non-zero.
    ///
    /// `nonisolated` because `prepareClient` calls it from a detached background task; it touches no
    /// shared state, so it does not need the main actor (the project's default isolation).
    nonisolated private static func run(_ launchPath: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw PatchError.commandFailed(tool: (launchPath as NSString).lastPathComponent, output: output)
        }
    }
}
