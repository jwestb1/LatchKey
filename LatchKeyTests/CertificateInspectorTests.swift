//
//  CertificateInspectorTests.swift
//  LatchKeyTests
//

import Testing
import Foundation
@testable import LatchKey

@Suite("Certificate inspection")
struct CertificateInspectorTests {
    /// A test root CA with `nameConstraints=critical,permitted;DNS:actual.battle.net`. Public cert only.
    static let constrainedPEM = """
    -----BEGIN CERTIFICATE-----
    MIIBxjCCAW6gAwIBAgIUd9yuF4lK3YkB0ZCnbuYYGxWRATEwCgYIKoZIzj0EAwIw
    HjEcMBoGA1UEAwwTVGVzdCBDb25zdHJhaW5lZCBDQTAeFw0yNjEyMjQwMDIyMzFa
    Fw0yNzAxMjMwMDIyMzFaMB4xHDAaBgNVBAMME1Rlc3QgQ29uc3RyYWluZWQgQ0Ew
    WTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATPcv518PbroWkTXEGQuskIkmyGQuhE
    GjM6L0raZeN69Bu1lcEX9IqP2/oeC8gRxybZAmG6dqmjdyTA/4BgikjVo4GJMIGG
    MB0GA1UdDgQWBBTD/nDqYlM+IQC8q8X1EI1RvNtlqTAfBgNVHSMEGDAWgBTD/nDq
    YlM+IQC8q8X1EI1RvNtlqTAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIB
    BjAjBgNVHR4BAf8EGTAXoBUwE4IRYWN0dWFsLmJhdHRsZS5uZXQwCgYIKoZIzj0E
    AwIDRgAwQwIfAliW6ST7t4HUV0iimbicEMbGC0MItjGyFlywgBiz0AIgYLsTumIR
    IixvfIrptuRr2taii0p8WbNikdbo8kEcybY=
    -----END CERTIFICATE-----
    """

    /// A test root CA with no name constraints. Public cert only.
    static let unconstrainedPEM = """
    -----BEGIN CERTIFICATE-----
    MIIBgzCCASmgAwIBAgIUXDZE/unOPQfgAd8jG4Eoe4RFa4IwCgYIKoZIzj0EAwIw
    FzEVMBMGA1UEAwwMVGVzdCBPcGVuIENBMB4XDTI2MTIyNDAwMjIzMVoXDTI3MDEy
    MzAwMjIzMVowFzEVMBMGA1UEAwwMVGVzdCBPcGVuIENBMFkwEwYHKoZIzj0CAQYI
    KoZIzj0DAQcDQgAEl3/WTHzm4xdSkPN/LFt1k/MecDw0uLuuBo4SHGc08JtCZzkX
    1UMUt76VxfJmV33h+lkZP1PlxUWx7CbMQEOOkKNTMFEwHQYDVR0OBBYEFILK/ja2
    tkOywDdxZY1cD78m0cHZMB8GA1UdIwQYMBaAFILK/ja2tkOywDdxZY1cD78m0cHZ
    MA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIhAJ521GiOj9JV9LXp
    U+NSDc3KgCUKv4e50NpVJFMwbbh3AiAKQUgcW0Nv0BQTXPBI3W96zGQbjHrHx9Z3
    DaglBh8phQ==
    -----END CERTIFICATE-----
    """

    @Test("A name-constrained CA is recognised as limited to the portal's domain")
    func constrainedIsLimited() throws {
        let cert = try CertificateInspector.certificate(from: Data(Self.constrainedPEM.utf8))
        #expect(CertificateInspector.permittedDNSNames(of: cert) == ["actual.battle.net"])
        #expect(CertificateInspector.scope(of: cert, portal: Server.defaultPortal) == .limited(to: ["actual.battle.net"]))
    }

    @Test("A CA without name constraints is unrestricted")
    func unconstrainedIsUnrestricted() throws {
        let cert = try CertificateInspector.certificate(from: Data(Self.unconstrainedPEM.utf8))
        #expect(CertificateInspector.scope(of: cert, portal: Server.defaultPortal) == .unrestricted)
    }

    @Test("DER-encoded certificates load too")
    func loadsDER() throws {
        let body = Self.constrainedPEM.split(separator: "\n").filter { !$0.hasPrefix("-----") }.joined()
        let der = try #require(Data(base64Encoded: body))
        let cert = try CertificateInspector.certificate(from: der)
        #expect(CertificateInspector.scope(of: cert, portal: Server.defaultPortal).isLimited)
    }

    @Test("Files that are not certificates are refused")
    func rejectsNonCertificates() {
        #expect(throws: CertificateInspector.InspectionError.self) {
            try CertificateInspector.certificate(from: Data("hello, not a certificate".utf8))
        }
        #expect(throws: CertificateInspector.InspectionError.self) {
            try CertificateInspector.certificate(from: Data("-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----".utf8))
        }
    }

    @Test("Permitted domains must all cover the portal and be more than a top-level domain", arguments: [
        (["actual.battle.net"], true),
        ([".actual.battle.net"], true),
        (["trinity.actual.battle.net"], true),
        (["battle.net"], true),
        (["actual.battle.net", ".com"], false),
        (["net"], false),
        (["example.com"], false),
        (["tle.net"], false), // suffix match must respect label boundaries
    ])
    func scopeClassification(names: [String], limited: Bool) {
        let scope = CertificateInspector.scope(permittedDNSNames: names, portal: "trinity.actual.battle.net")
        #expect(scope.isLimited == limited)
    }

    @Test("A certificate that has never been trusted reports notTrusted")
    func untrustedState() throws {
        let cert = try CertificateInspector.certificate(from: Data(Self.unconstrainedPEM.utf8))
        #expect(CertificateInspector.trustState(of: cert) == .notTrusted)
    }
}
