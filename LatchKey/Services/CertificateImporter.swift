//
//  CertificateImporter.swift
//  LatchKey
//

import Foundation

/// Copies a CA certificate the user picked into LatchKey's own storage and reads its fingerprint.
///
/// Keeping a copy means the certificate is still available to trust or untrust later, even if the user
/// moves or deletes the file they originally chose.
enum CertificateImporter {
    enum ImportError: LocalizedError {
        case copyFailed(String)

        var errorDescription: String? {
            switch self {
            case .copyFailed(let message): message
            }
        }
    }

    /// Copies the certificate at `sourceURL` into the certificates folder under a name derived from the
    /// server id, and returns the stored file name.
    static func importCertificate(from sourceURL: URL, forServerID id: Server.ID) throws -> String {
        let fileManager = FileManager.default
        try AppStorageLocations.ensureDirectoryExists(at: AppStorageLocations.certificatesDirectory)

        let fileExtension = sourceURL.pathExtension.isEmpty ? "pem" : sourceURL.pathExtension
        let fileName = "\(id.uuidString).\(fileExtension)"
        let destination = AppStorageLocations.certificatesDirectory
            .appending(path: fileName, directoryHint: .notDirectory)

        do {
            if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: sourceURL, to: destination)
        } catch {
            throw ImportError.copyFailed(error.localizedDescription)
        }
        return fileName
    }

    /// The full path to a server's stored certificate, if it has one on disk.
    static func certificateURL(for server: Server) -> URL? {
        guard let fileName = server.certificateFileName else { return nil }
        let url = AppStorageLocations.certificatesDirectory
            .appending(path: fileName, directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }
}
