import Foundation

/// A site server's address on this Mac: http or https, a loopback host in lowercase, `::1` without brackets, and a port.
public struct ServerOrigin: Sendable, Hashable, CustomStringConvertible {
    static let ports = 1...65_535
    static let badPort = "has a port that isn't a whole number from 1 to 65535"
    private static let defaultPorts = ["http": 80, "https": 443]
    private static let labelCharacters = Set("abcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    public let scheme: String, host: String, port: Int

    /// Parses an address without a path; throws `invalidRequest` naming `url` for one that isn't on this Mac or holds more than an origin.
    public init(_ text: String) throws(GitError) {
        func reject(_ reason: String) -> GitError { .invalidRequest(field: "url", reason: reason) }
        guard let separator = text.range(of: "://") else { throw reject("isn't an http or https address") }
        let scheme = text[..<separator.lowerBound].lowercased(), rest = text[separator.upperBound...]
        guard let defaultPort = Self.defaultPorts[scheme] else { throw reject("isn't an http or https address") }
        let authority = rest.prefix { !"/?#".contains($0) }
        if authority.contains("@") { throw reject("has a user name or password") }
        let host = authority.hasPrefix("[::1]") ? authority.prefix(5) : authority.prefix { $0 != ":" }
        guard Self.isLoopback(host.lowercased()) else { throw reject("isn't on this Mac") }
        let port = authority.dropFirst(host.count)
        if port.isEmpty {
            self.port = defaultPort
        } else {
            let digits = port.dropFirst()
            guard port.hasPrefix(":"), digits.utf8.allSatisfy((UInt8(ascii: "0")...UInt8(ascii: "9")).contains), let number = Int(digits),
                  Self.ports.contains(number)
            else { throw reject(Self.badPort) }
            self.port = number
        }
        guard ["", "/"].contains(rest.dropFirst(authority.count)) else { throw reject("has a path, a query or a fragment") }
        self.scheme = scheme
        self.host = host.hasPrefix("[") ? "::1" : host.lowercased()
    }

    /// `localhost` over http at a port from 1 to 65535.
    public init(localPort: Int) {
        (scheme, host, port) = ("http", "localhost", localPort)
    }

    /// The origin as a page's `location.origin` gives it.
    public var description: String {
        "\(scheme)://\(host.contains(":") ? "[\(host)]" : host)" + (port == Self.defaultPorts[scheme] ? "" : ":\(port)")
    }

    private static func isLoopback(_ host: String) -> Bool {
        if ["localhost", "127.0.0.1", "[::1]"].contains(host) { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count > 1 && labels.last == "localhost" && labels.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy(labelCharacters.contains) }
    }
}

/// An entry of launch.json: its name, its address, and whether it attaches to a server the user runs.
public struct LaunchServer: Sendable, Equatable {
    public let name: String?, origin: ServerOrigin, attaches: Bool

    public init(name: String?, origin: ServerOrigin, attaches: Bool) {
        self.name = name
        self.origin = origin
        self.attaches = attaches
    }
}

/// A process listening on a TCP port: its start time in microseconds since 1970 and its folder, nil when unreadable.
public struct Listener: Sendable, Hashable {
    public let pid: Int32, started: Int64, folder: String?, port: Int

    public init(pid: Int32, started: Int64, folder: String?, port: Int) {
        self.pid = pid
        self.started = started
        self.folder = folder
        self.port = port
    }
}

/// A worktree's site server, named by launch.json or found by the folder its process works in.
public struct SiteServer: Sendable, Equatable {
    public enum State: String, Sendable {
        case running, notRunning, otherWorktree, elsewhere
    }

    public let name: String?, origin: ServerOrigin, state: State
    /// Its process's folder: relative to the worktree when in it, `""` for the top level, else its last component; nil when unknown.
    public let place: String?
    /// The listening processes, which a restart changes; nil when none is seen.
    public let instance: String?
    public let attaches: Bool

    public init(name: String?, origin: ServerOrigin, state: State, place: String?, instance: String?, attaches: Bool) {
        self.name = name
        self.origin = origin
        self.state = state
        self.place = place
        self.instance = instance
        self.attaches = attaches
    }
}

/// Reads the servers a worktree's `.claude/launch.json` names, skipping what it can't use.
public enum LaunchFile {
    static let path = ".claude/launch.json"
    /// The most bytes of the file that are read: 256 KB.
    static let limit = 256 << 10
    private static let defaultPort = 3_000

    private struct EntryProblem: Error {
        let text: String
    }

    /// The entries' servers in the file's order, and the first problem in it; the file may have comments and trailing commas.
    public static func parse(_ data: Data) -> (servers: [LaunchServer], problem: String?) {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        guard let file = try? decoder.decode([String: JSONValue].self, from: data) else { return ([], "\(path) isn't a JSON object.") }
        guard case .array(let entries) = file["configurations"] else { return ([], "\(path) has no list of configurations.") }
        var servers: [LaunchServer] = [], problem: String?
        for (index, entry) in entries.enumerated() {
            do throws(EntryProblem) {
                servers.append(try server(entry, label: "Entry \(index + 1) in \(path)"))
            } catch {
                problem = problem ?? error.text
            }
        }
        return (servers, problem)
    }

    private static func server(_ entry: JSONValue, label: String) throws(EntryProblem) -> LaunchServer {
        guard case .object(let object) = entry else { throw EntryProblem(text: "\(label) isn't an object.") }
        let fields = object.filter { $0.value != .null }
        let name: String?
        switch fields["name"] {
        case nil, .string(""): name = nil
        case .string(let text): name = text
        default: throw EntryProblem(text: "\(label) has a name that isn't text.")
        }
        let label = name.map { "“\($0)” in \(path)" } ?? label
        guard let url = fields["url"] else {
            guard let port = port(fields["port"]) else { throw EntryProblem(text: "\(label) \(ServerOrigin.badPort).") }
            return LaunchServer(name: name, origin: ServerOrigin(localPort: port), attaches: false)
        }
        guard case .string(let address) = url else { throw EntryProblem(text: "\(label) has a url that isn't text.") }
        do throws(GitError) {
            let attaches = fields["runtimeExecutable"] == nil && fields["program"] == nil
            return LaunchServer(name: name, origin: try ServerOrigin(address), attaches: attaches)
        } catch {
            guard case .invalidRequest(_, let reason) = error else { throw EntryProblem(text: "\(label) has a url Heres can't read.") }
            throw EntryProblem(text: "\(label) \(reason): \(address)")
        }
    }

    private static func port(_ value: JSONValue?) -> Int? {
        guard let value else { return defaultPort }
        guard case .number(let number) = value, let port = Int(exactly: number), ServerOrigin.ports.contains(port) else { return nil }
        return port
    }
}

/// Gives a worktree's servers their states from the processes that listen.
public enum SiteServers {
    private struct Placed {
        let listener: Listener, folder: String?, owner: RepoKey?
    }

    /// The named servers in order, then the worktree's other listening ports, ascending; a process belongs to the deepest worktree that holds its folder.
    public static func resolve(named: [LaunchServer], listeners: [Listener], worktree: RepoKey, others: [RepoKey]) -> [SiteServer] {
        let worktrees = [worktree] + others
        let placed = Set(listeners).sorted { $0.pid < $1.pid }.map { listener in
            let folder = listener.folder.map { RepoKey(root: $0).path }
            let owner = folder.flatMap { folder in worktrees.filter { relative(folder, to: $0) != nil }.max { $0.path.utf8.count < $1.path.utf8.count } }
            return Placed(listener: listener, folder: folder, owner: owner)
        }
        let byPort = Dictionary(grouping: placed, by: \.listener.port)
        let namedPorts = Set(named.map(\.origin.port))
        return named.map { entry in
            let all = byPort[entry.origin.port] ?? [], own = all.filter { $0.owner == worktree }, others = all.filter { $0.owner != nil }
            let (state, group): (SiteServer.State, [Placed]) = if !own.isEmpty {
                (.running, own)
            } else if !others.isEmpty {
                (.otherWorktree, others)
            } else {
                (all.isEmpty ? .notRunning : entry.attaches ? .running : .elsewhere, all)
            }
            return server(name: entry.name, origin: entry.origin, state: state, group, attaches: entry.attaches, worktree: worktree)
        } + byPort.filter { !namedPorts.contains($0.key) }.sorted { $0.key < $1.key }.compactMap { port, all in
            let own = all.filter { $0.owner == worktree }
            guard !own.isEmpty else { return nil }
            return server(name: nil, origin: ServerOrigin(localPort: port), state: .running, own, attaches: false, worktree: worktree)
        }
    }

    private static func server(
        name: String?, origin: ServerOrigin, state: SiteServer.State, _ group: [Placed], attaches: Bool, worktree: RepoKey
    ) -> SiteServer {
        let place = group.lazy.compactMap { placed in
            placed.folder.map { folder in
                (placed.owner == worktree ? relative(folder, to: worktree) : nil) ?? URL(fileURLWithPath: folder, isDirectory: true).lastPathComponent
            }
        }.first
        let instance = group.map { "\($0.listener.pid):\($0.listener.started)" }.sorted().joined(separator: ",")
        return SiteServer(name: name, origin: origin, state: state, place: place, instance: instance.isEmpty ? nil : instance, attaches: attaches)
    }

    // the folder's path from a worktree that is or holds it, else nil
    private static func relative(_ folder: String, to worktree: RepoKey) -> String? {
        if folder == worktree.path { return "" }
        let prefix = worktree.path.hasSuffix("/") ? worktree.path : worktree.path + "/"
        return folder.hasPrefix(prefix) ? String(folder.dropFirst(prefix.count)) : nil
    }
}

extension GitClient {
    /// Reads the servers the working tree's `.claude/launch.json` names, and why it or an entry couldn't be used; a missing file names none.
    public func launchServers() -> (servers: [LaunchServer], problem: String?) {
        do throws(GitError) {
            guard let file = try workingFile(try RepoPath(LaunchFile.path), limit: LaunchFile.limit) else {
                guard FileManager.default.fileExists(atPath: root.appendingPathComponent(LaunchFile.path).path) else { return ([], nil) }
                return ([], "\(LaunchFile.path) isn't a regular file, or is behind a symlink, which Heres doesn't follow.")
            }
            guard let bytes = file.bytes else { return ([], "\(LaunchFile.path) is over 256 KB.") }
            return LaunchFile.parse(bytes)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { return ([], "\(LaunchFile.path) couldn't be read.") }
            return ([], message)
        }
    }
}
