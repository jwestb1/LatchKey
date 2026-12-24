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

        var errorDescription: String? {
            "The original World of Warcraft client was not found to copy from."
        }
    }

    /// Creates (or rebuilds) the re-signed client copy. Safe to call again after a client update.
    ///
    /// Runs off the main actor because the copy and signing take a few seconds.
    static func prepareClient(install: GameInstall) async throws {
        guard install.isValid else { throw PatchError.originalMissing }

        let fileManager = FileManager.default
        let source = install.originalClientApp
        let destination = install.patchedClientApp

        // Built under a temporary name and renamed into place only once signed, so a copy interrupted by a
        // crash or a full disk is never mistaken for a ready client (readiness only compares the build).
        let staging = destination.deletingLastPathComponent()
            .appending(path: destination.lastPathComponent + ".partial", directoryHint: .isDirectory)

        try await Task.detached(priority: .userInitiated) {
            for leftover in [staging, destination]
            where fileManager.fileExists(atPath: leftover.path(percentEncoded: false)) {
                try fileManager.removeItem(at: leftover)
            }
            try fileManager.copyItem(at: source, to: staging)

            do {
                let path = staging.path(percentEncoded: false)
                try ProcessRunner.runChecked("/usr/bin/xattr", ["-cr", path])
                try ProcessRunner.runChecked("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", path])
                try fileManager.moveItem(at: staging, to: destination)
            } catch {
                try? fileManager.removeItem(at: staging)
                throw error
            }
        }.value
    }
}
