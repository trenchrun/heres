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
        self.init(scheme: "http", host: "localhost", port: localPort)
    }

    private init(scheme: String, host: String, port: Int) {
        (self.scheme, self.host, self.port) = (scheme, host, port)
    }

    /// The same scheme and host at another port, from 1 to 65535.
    func at(port: Int) -> ServerOrigin {
        ServerOrigin(scheme: scheme, host: host, port: port)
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

/// An entry of launch.json: its name, its address, whether it attaches to a server the user runs, its place in the file from 0, and its command.
public struct LaunchServer: Sendable, Equatable {
    public let name: String?, origin: ServerOrigin, attaches: Bool, entry: Int, command: LaunchCommand?

    public init(name: String?, origin: ServerOrigin, attaches: Bool, entry: Int = 0, command: LaunchCommand? = nil) {
        self.name = name
        self.origin = origin
        self.attaches = attaches
        self.entry = entry
        self.command = command
    }
}

/// A server Heres started: the entry it came from, its process group, and the port Heres chose.
public struct StartedServer: Sendable, Equatable {
    public let id: UUID, server: LaunchServer, group: Int32, port: Int

    public init(id: UUID, server: LaunchServer, group: Int32, port: Int) {
        self.id = id
        self.server = server
        self.group = group
        self.port = port
    }
}

/// A process listening on a TCP port: its start time in microseconds since 1970, its process group and its folder, nil when unreadable.
public struct Listener: Sendable, Hashable {
    public let pid: Int32, started: Int64, group: Int32, folder: String?, port: Int

    public init(pid: Int32, started: Int64, group: Int32, folder: String?, port: Int) {
        self.pid = pid
        self.started = started
        self.group = group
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
    /// Its entry, when it has a command to start it with.
    public let launch: LaunchServer?
    /// The id of the started server it is; nil for one Heres didn't start.
    public let run: UUID?

    public init(
        name: String?, origin: ServerOrigin, state: State, place: String?, instance: String?, attaches: Bool, launch: LaunchServer? = nil, run: UUID? = nil
    ) {
        self.name = name
        self.origin = origin
        self.state = state
        self.place = place
        self.instance = instance
        self.attaches = attaches
        self.launch = launch
        self.run = run
    }
}

/// How a server Heres started is doing: its phase, the end of its output, and why it failed.
public struct SiteServerRun: Sendable, Equatable {
    public enum Phase: String, Sendable {
        case starting, running, failed
    }

    public let id: UUID, phase: Phase, output: String, reason: String?

    public init(id: UUID, phase: Phase, output: String, reason: String?) {
        self.id = id
        self.phase = phase
        self.output = output
        self.reason = reason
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
                let (server, commandProblem) = try server(entry, at: index, label: "Entry \(index + 1) in \(path)")
                servers.append(server)
                problem = problem ?? commandProblem
            } catch {
                problem = problem ?? error.text
            }
        }
        return (servers, problem)
    }

    // the entry's server, and why its command can't be used
    private static func server(_ entry: JSONValue, at index: Int, label: String) throws(EntryProblem) -> (LaunchServer, commandProblem: String?) {
        guard case .object(let object) = entry else { throw EntryProblem(text: "\(label) isn't an object.") }
        let fields = object.filter { $0.value != .null }
        let name: String?
        switch fields["name"] {
        case nil, .string(""): name = nil
        case .string(let text): name = text
        default: throw EntryProblem(text: "\(label) has a name that isn't text.")
        }
        let label = name.map { "“\($0)” in \(path)" } ?? label
        let origin = try origin(fields, label: label), attaches = fields["url"] != nil && fields["runtimeExecutable"] == nil && fields["program"] == nil
        var command: LaunchCommand?, problem: String?
        do throws(LaunchCommand.Problem) {
            command = try LaunchCommand(fields: fields)
        } catch {
            problem = "\(label) \(error.reason)"
        }
        return (LaunchServer(name: name, origin: origin, attaches: attaches, entry: index, command: command), problem)
    }

    private static func origin(_ fields: [String: JSONValue], label: String) throws(EntryProblem) -> ServerOrigin {
        guard let url = fields["url"] else {
            guard let port = port(fields["port"]) else { throw EntryProblem(text: "\(label) \(ServerOrigin.badPort).") }
            return ServerOrigin(localPort: port)
        }
        guard case .string(let address) = url else { throw EntryProblem(text: "\(label) has a url that isn't text.") }
        do throws(GitError) {
            return try ServerOrigin(address)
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

    /// The named servers, the started ones without an entry, then the worktree's other ports; a process is in the deepest worktree holding its folder.
    public static func resolve(
        named: [LaunchServer], started: [StartedServer], listeners: [Listener], worktree: RepoKey, others: [RepoKey]
    ) -> [SiteServer] {
        let worktrees = [worktree] + others
        let placed = Set(listeners).sorted { $0.pid < $1.pid }.map { listener in
            let folder = listener.folder.map { RepoKey(root: $0).path }
            let owner = folder.flatMap { folder in worktrees.filter { relative(folder, to: $0) != nil }.max { $0.path.utf8.count < $1.path.utf8.count } }
            return Placed(listener: listener, folder: folder, owner: owner)
        }
        let byPort = Dictionary(grouping: placed, by: \.listener.port), groups = Set(started.map(\.group))
        let (matched, unmatched) = match(started, to: named)

        func running(_ run: StartedServer, as entry: LaunchServer, launch: LaunchServer?) -> SiteServer? {
            let ports = Dictionary(grouping: placed.filter { $0.listener.group == run.group }, by: \.listener.port)
            guard let port = ports[run.port] == nil ? ports.keys.min() : run.port, let group = ports[port] else { return nil }
            return server(entry, at: entry.origin.at(port: port), state: .running, group, launch: launch, run: run.id, worktree: worktree)
        }
        func waiting(_ run: StartedServer, as entry: LaunchServer, launch: LaunchServer?) -> SiteServer {
            server(entry, at: entry.origin.at(port: run.port), state: .notRunning, [], launch: launch, run: run.id, worktree: worktree)
        }

        let known = named.indices.map { index in
            let entry = named[index], launch = entry.command == nil ? nil : entry
            let all = byPort[entry.origin.port] ?? [], own = all.filter { $0.owner == worktree }, others = all.filter { $0.owner != nil }
            if let run = matched[index] {
                if let server = running(run, as: entry, launch: launch) { return server }
                // a port another started server took doesn't make this one run
                if own.allSatisfy({ groups.contains($0.listener.group) }) { return waiting(run, as: entry, launch: launch) }
            }
            let (state, group): (SiteServer.State, [Placed]) = if !own.isEmpty {
                (.running, own)
            } else if !others.isEmpty {
                (.otherWorktree, others)
            } else {
                (all.isEmpty ? .notRunning : entry.attaches ? .running : .elsewhere, all)
            }
            return server(entry, at: entry.origin, state: state, group, launch: launch, run: nil, worktree: worktree)
        } + unmatched.map { run in
            running(run, as: run.server, launch: nil) ?? waiting(run, as: run.server, launch: nil)
        }
        // a started server that doesn't listen holds no port
        let knownPorts = Set(known.filter { $0.run == nil || $0.state == .running }.map(\.origin.port))
        return known + byPort.filter { !knownPorts.contains($0.key) }.sorted { $0.key < $1.key }.compactMap { port, all in
            let own = all.filter { $0.owner == worktree }, origin = ServerOrigin(localPort: port)
            guard !own.isEmpty else { return nil }
            let found = LaunchServer(name: nil, origin: origin, attaches: false)
            return server(found, at: origin, state: .running, own, launch: nil, run: nil, worktree: worktree)
        }
    }

    // each started server by the index of the entry with its name and command, the one at its place in the file first, and those without one
    private static func match(_ started: [StartedServer], to named: [LaunchServer]) -> (matched: [Int: StartedServer], unmatched: [StartedServer]) {
        var matched: [Int: StartedServer] = [:], unmatched: [StartedServer] = []
        for run in started {
            let free = named.indices.filter { matched[$0] == nil && named[$0].name == run.server.name && named[$0].command == run.server.command }
            if let index = free.first(where: { named[$0].entry == run.server.entry }) ?? free.first {
                matched[index] = run
            } else {
                unmatched.append(run)
            }
        }
        return (matched, unmatched)
    }

    private static func server(
        _ entry: LaunchServer, at origin: ServerOrigin, state: SiteServer.State, _ group: [Placed], launch: LaunchServer?, run: UUID?, worktree: RepoKey
    ) -> SiteServer {
        let place = group.lazy.compactMap { placed in
            placed.folder.map { folder in
                (placed.owner == worktree ? relative(folder, to: worktree) : nil) ?? URL(fileURLWithPath: folder, isDirectory: true).lastPathComponent
            }
        }.first
        let instance = group.map { "\($0.listener.pid):\($0.listener.started)" }.sorted().joined(separator: ",")
        return SiteServer(
            name: entry.name, origin: origin, state: state, place: place, instance: instance.isEmpty ? nil : instance, attaches: entry.attaches,
            launch: launch, run: run
        )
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
