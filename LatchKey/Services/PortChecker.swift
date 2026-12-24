//
//  PortChecker.swift
//  LatchKey
//

import Foundation
import Network
import os

/// Checks that a server is reachable on the ports a ForeverCore realm uses.
///
/// This is a plain TCP connect test: it says whether something is listening, not whether it is a healthy
/// realm. It gives the user a quick answer to "is the server up and am I allowed through?".
enum PortChecker {
    /// A port LatchKey checks, with a label for the UI.
    struct Port: Identifiable, Hashable {
        var id: UInt16 { number }
        let number: UInt16
        let label: String
    }

    /// The ports a ForeverCore server listens on.
    nonisolated static let defaultPorts: [Port] = [
        Port(number: 1119, label: "Battle.net"),
        Port(number: 8081, label: "Login (REST)"),
        Port(number: 8085, label: "World"),
    ]

    struct Result: Identifiable, Hashable {
        var id: UInt16 { port.number }
        let port: Port
        let isReachable: Bool
    }

    /// Attempts a TCP connection to `host:port`, returning whether it succeeded within `timeout`.
    nonisolated static func isReachable(host: String, port: UInt16, timeout: Duration = .seconds(5)) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort)

        let parameters = NWParameters.tcp
        let connection = NWConnection(to: endpoint, using: parameters)

        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    // `resume` must run exactly once; this guard enforces it across the state handler
                    // and the timeout task racing each other. The connection is cancelled in exactly one
                    // place, after the group finishes, so the Network framework never logs a redundant
                    // "already cancelled" cancel.
                    let resumed = OSAllocatedUnfairLock(initialState: false)
                    @Sendable func finish(_ value: Bool) {
                        let shouldResume = resumed.withLock { done -> Bool in
                            if done { return false }
                            done = true
                            return true
                        }
                        if shouldResume {
                            continuation.resume(returning: value)
                        }
                    }
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            finish(true)
                        case .failed, .cancelled:
                            finish(false)
                        default:
                            break
                        }
                    }
                    connection.start(queue: .global(qos: .utility))
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }

            // The first task to finish wins; cancel the rest and tear the connection down. On a
            // timeout this cancel moves the connection to `.cancelled`, which resumes the waiting task.
            let result = await group.next() ?? false
            group.cancelAll()
            connection.cancel()
            return result
        }
    }

    /// Checks every default port against a host, concurrently, preserving the defined order.
    nonisolated static func check(host: String, ports: [Port] = defaultPorts) async -> [Result] {
        await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, port) in ports.enumerated() {
                group.addTask {
                    (index, await isReachable(host: host, port: port.number))
                }
            }
            var byIndex: [Int: Bool] = [:]
            for await (index, reachable) in group {
                byIndex[index] = reachable
            }
            return ports.enumerated().map { index, port in
                Result(port: port, isReachable: byIndex[index] ?? false)
            }
        }
    }
}
