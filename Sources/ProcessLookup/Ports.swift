import Darwin

extension ProcessLookup {
    private static let freePortTries = 20

    /// Whether nothing listens on a port, on any address of either IP version.
    public static func isFree(port: Int) -> Bool {
        guard let port = in_port_t(exactly: port), port > 0 else { return false }
        // one after the other, since the IPv6 socket may take both
        return boundPort(AF_INET, port) != nil && boundPort(AF_INET6, port) != nil
    }

    /// A port the system picks that is free on both; nil when it finds none.
    public static func freePort() -> Int? {
        for _ in 0..<freePortTries {
            if let port = boundPort(AF_INET6, 0), isFree(port: port) { return port }
        }
        return nil
    }

    // the port a socket binds on a version's wildcard address, closed again; 0 has the system pick one
    private static func boundPort(_ family: Int32, _ port: in_port_t) -> Int? {
        let descriptor = socket(family, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        // both versions' addresses start with the same fields, and zeros after them are the wildcard
        var address = sockaddr_in6(), length = socklen_t(family == AF_INET ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
        address.sin6_len = UInt8(length)
        address.sin6_family = sa_family_t(family)
        address.sin6_port = port.bigEndian
        let isBound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0 }
        }
        return isBound ? Int(in_port_t(bigEndian: address.sin6_port)) : nil
    }
}
