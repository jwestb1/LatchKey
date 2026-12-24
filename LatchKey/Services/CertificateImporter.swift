//
//  CertificateImporter.swift
//  LatchKey
//

import Foundation
import UniformTypeIdentifiers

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

    /// File types offered when picking a CA certificate. `.data` is included because many servers hand
    /// out certificates with extensions macOS does not recognise as certificates.
    static let pickableTypes: [UTType] = [
        UTType(filenameExtension: "pem"), UTType(filenameExtension: "crt"),
        UTType(filenameExtension: "cer"), .x509Certificate, .data,
    ].compactMap { $0 }

    /// Where a stored certificate with this file name lives, whether or not it exists.
    static func storedURL(forFileName fileName: String) -> URL {
        AppStorageLocations.certificatesDirectory.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Copies the certificate at `sourceURL` into the certificates folder under a name derived from the
    /// server id, and returns the stored file name.
    static func importCertificate(from sourceURL: URL, forServerID id: Server.ID) throws -> String {
        let fileManager = FileManager.default
        try AppStorageLocations.ensureDirectoryExists(at: AppStorageLocations.certificatesDirectory)

        let fileExtension = sourceURL.pathExtension.isEmpty ? "pem" : sourceURL.pathExtension
        let fileName = "\(id.uuidString).\(fileExtension)"
        let destination = storedURL(forFileName: fileName)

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
        let url = storedURL(forFileName: fileName)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }
}
