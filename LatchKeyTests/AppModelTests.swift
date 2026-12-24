//
//  AppModelTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

/// `saveServer` stores certificates in LatchKey's real Application Support folder, so each test uses a
/// fresh server id and removes exactly the files it created.
@MainActor
@Suite("Saving servers")
struct AppModelTests {
    private func makeModel() -> (AppModel, URL) {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-model-\(UUID().uuidString).json", directoryHint: .notDirectory)
        return (AppModel(store: ServerStore(fileURL: url)), url)
    }

    private func writeTemp(_ text: String, extension ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "latchkey-cert-\(UUID().uuidString).\(ext)", directoryHint: .notDirectory)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func removeStoredCertificates(for id: Server.ID) {
        for ext in ["pem", "crt", "cer"] {
            try? FileManager.default.removeItem(at: CertificateImporter.storedURL(forFileName: "\(id.uuidString).\(ext)"))
        }
    }

    private func sampleServer() -> Server {
        Server(name: "  Realm  ", address: " 192.168.1.10 ", publicKey: Server.trinityCorePublicKey.lowercased() + " ")
    }

    @Test("Saving trims fields, normalizes the key and selects the new server")
    func trimsAndSelects() async throws {
        let (model, url) = makeModel()
        defer { try? FileManager.default.removeItem(at: url) }

        try await model.saveServer(sampleServer(), certificateURL: nil, isNew: true)

        let saved = try #require(model.store.servers.first)
        #expect(saved.name == "Realm")
        #expect(saved.address == "192.168.1.10")
        #expect(saved.publicKey == Server.trinityCorePublicKey)
        #expect(model.selectedServerID == saved.id)
    }

    @Test("A file that is not a certificate is refused and nothing is saved")
    func refusesNonCertificate() async throws {
        let (model, url) = makeModel()
        defer { try? FileManager.default.removeItem(at: url) }
        let notACert = try writeTemp("just some text", extension: "pem")
        defer { try? FileManager.default.removeItem(at: notACert) }
        let server = sampleServer()
        defer { removeStoredCertificates(for: server.id) }

        await #expect(throws: CertificateInspector.InspectionError.self) {
            try await model.saveServer(server, certificateURL: notACert, isNew: true)
        }
        #expect(model.store.servers.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: CertificateImporter.storedURL(forFileName: "\(server.id.uuidString).pem").path(percentEncoded: false)))
    }

    /// Same certificate, new file extension: the old copy must not be left behind. (The contents are
    /// identical, so no untrust dialog is involved.)
    @Test("Replacing a certificate removes the old stored copy")
    func replacingRemovesOldCopy() async throws {
        let (model, url) = makeModel()
        defer { try? FileManager.default.removeItem(at: url) }
        var server = sampleServer()
        defer { removeStoredCertificates(for: server.id) }

        let pem = try writeTemp(CertificateInspectorTests.constrainedPEM, extension: "pem")
        let crt = try writeTemp(CertificateInspectorTests.constrainedPEM, extension: "crt")
        defer {
            try? FileManager.default.removeItem(at: pem)
            try? FileManager.default.removeItem(at: crt)
        }

        try await model.saveServer(server, certificateURL: pem, isNew: true)
        server = try #require(model.store.servers.first)
        #expect(server.certificateFileName == "\(server.id.uuidString).pem")

        try await model.saveServer(server, certificateURL: crt, isNew: false)
        let updated = try #require(model.store.servers.first)
        #expect(updated.certificateFileName == "\(server.id.uuidString).crt")
        let oldPath = CertificateImporter.storedURL(forFileName: "\(server.id.uuidString).pem").path(percentEncoded: false)
        #expect(!FileManager.default.fileExists(atPath: oldPath))
        #expect(CertificateImporter.certificateURL(for: updated) != nil)
    }

    @Test("A certificate counts as shared only when another server stores the same contents")
    func sharedCertificateDetection() async throws {
        let (model, url) = makeModel()
        defer { try? FileManager.default.removeItem(at: url) }
        let pemA = try writeTemp(CertificateInspectorTests.constrainedPEM, extension: "pem")
        let pemB = try writeTemp(CertificateInspectorTests.unconstrainedPEM, extension: "pem")
        defer {
            try? FileManager.default.removeItem(at: pemA)
            try? FileManager.default.removeItem(at: pemB)
        }

        let first = sampleServer(), second = sampleServer(), third = sampleServer()
        defer { [first, second, third].forEach { removeStoredCertificates(for: $0.id) } }
        try await model.saveServer(first, certificateURL: pemA, isNew: true)
        try await model.saveServer(second, certificateURL: pemA, isNew: true)
        try await model.saveServer(third, certificateURL: pemB, isNew: true)

        let saved = model.store.servers
        let firstURL = try #require(CertificateImporter.certificateURL(for: saved[0]))
        let thirdURL = try #require(CertificateImporter.certificateURL(for: saved[2]))
        #expect(AppModel.certificate(at: firstURL, isUsedByAnyOf: [saved[1]]))
        #expect(!AppModel.certificate(at: firstURL, isUsedByAnyOf: [saved[2]]))
        #expect(!AppModel.certificate(at: thirdURL, isUsedByAnyOf: [saved[0], saved[1]]))
    }
}
