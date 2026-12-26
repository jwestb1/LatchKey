//
//  HostResolver.swift
//  LatchKey
//

import Foundation

/// Turns a server's address into the IP address that goes into `/etc/hosts`.
///
/// The hosts file only maps IP addresses to names: a line that starts with a hostname is ignored by macOS,
/// which leaves the portal unresolvable. So a hostname has to be looked up before the entry is written.
nonisolated enum HostResolver {
    enum ResolveError: LocalizedError {
        case notFound(String)

        var errorDescription: String? {
            switch self {
            case .notFound(let host):
                "Could not find an IP address for \"\(host)\". Check the name and your network or VPN connection, or enter the server's IP address instead."
            }
        }
    }

    /// The IP address for `address`. An IP address is returned unchanged; a hostname is looked up now, so a
    /// server whose IP changed is followed.
    ///
    /// `current` is the IP the hosts file uses today. It is kept while the name still resolves to it, so a
    /// name with several addresses does not cause a new administrator prompt on every launch.
    static func ipAddress(for address: String, keeping current: String? = nil) async throws -> String {
        if Server.isIPAddress(address) { return address }
        guard Server.isHostname(address) else { throw ResolveError.notFound(address) }
        // `getaddrinfo` blocks, possibly for many seconds, so it stays off the main actor.
        let candidates = await Task.detached(priority: .userInitiated) { lookUp(address) }.value
        guard let choice = choose(from: candidates, keeping: current) else {
            throw ResolveError.notFound(address)
        }
        return choice
    }

    /// Picks the current address if it is still valid, then the first IPv4 address (ForeverCore listens on
    /// IPv4 by default), then whatever is left.
    static func choose(from candidates: [String], keeping current: String?) -> String? {
        if let current, candidates.contains(current) { return current }
        return candidates.first { !$0.contains(":") } ?? candidates.first
    }

    /// Every IP address the system resolver returns for `host`, in its order of preference.
    private static func lookUp(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }

        var addresses: [String] = []
        var next = list
        while let entry = next {
            next = entry.pointee.ai_next
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(entry.pointee.ai_addr, entry.pointee.ai_addrlen, &buffer, socklen_t(buffer.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let address = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            // Skips link-local IPv6 addresses with an interface suffix, which only work on one network.
            if Server.isIPAddress(address), !addresses.contains(address) { addresses.append(address) }
        }
        return addresses
    }
}
