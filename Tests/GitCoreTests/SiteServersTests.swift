import Foundation
import GitCore
import RepoBuilder
import Testing

private func refusal(_ text: String) -> String? {
    do throws(GitError) {
        _ = try ServerOrigin(text)
        return nil
    } catch {
        guard case .invalidRequest(field: "url", let reason) = error else { return "\(error)" }
        return reason
    }
}

private let badPort = "has a port that isn't a whole number from 1 to 65535"

@Suite struct ServerOriginTests {
    @Test(arguments: [
        ("http://localhost:3000", "http://localhost:3000", "localhost", 3000), ("http://localhost:3000/", "http://localhost:3000", "localhost", 3000),
        ("http://localhost", "http://localhost", "localhost", 80), ("http://localhost:80", "http://localhost", "localhost", 80),
        ("https://localhost", "https://localhost", "localhost", 443), ("https://localhost:443/", "https://localhost", "localhost", 443),
        ("https://localhost:80", "https://localhost:80", "localhost", 80), ("HTTP://LocalHost:5173", "http://localhost:5173", "localhost", 5173),
        ("http://shop.localhost:3000", "http://shop.localhost:3000", "shop.localhost", 3000),
        ("http://a-b.my_app.localhost:1", "http://a-b.my_app.localhost:1", "a-b.my_app.localhost", 1),
        ("http://127.0.0.1:65535", "http://127.0.0.1:65535", "127.0.0.1", 65535), ("http://[::1]:8080", "http://[::1]:8080", "::1", 8080),
        ("https://[::1]", "https://[::1]", "::1", 443),
    ] as [(String, String, String, Int)])
    func aLocalAddressIsAccepted(text: String, description: String, host: String, port: Int) throws {
        let origin = try ServerOrigin(text)

        #expect(origin.description == description)
        #expect(origin.host == host)
        #expect(origin.port == port)
    }

    @Test(arguments: [
        ("ftp://localhost:3000", "isn't an http or https address"), ("localhost:3000", "isn't an http or https address"),
        ("", "isn't an http or https address"), ("https://staging.example.com", "isn't on this Mac"),
        ("http://localhost.evil.com:3000", "isn't on this Mac"), ("http://evil-localhost:3000", "isn't on this Mac"),
        ("http://.localhost", "isn't on this Mac"), ("http://a..localhost", "isn't on this Mac"), ("http://a%2f.localhost", "isn't on this Mac"),
        ("http://192.168.1.4:3000", "isn't on this Mac"), ("http://0.0.0.0:3000", "isn't on this Mac"), ("http://127.0.0.1.evil.com", "isn't on this Mac"),
        ("http://[::2]:3000", "isn't on this Mac"), ("http://:3000", "isn't on this Mac"), ("http://", "isn't on this Mac"),
        ("http://max@localhost:3000", "has a user name or password"), ("http://localhost:3000@evil.com", "has a user name or password"),
        ("http://localhost:3000/admin", "has a path, a query or a fragment"), ("http://localhost:3000?a=1", "has a path, a query or a fragment"),
        ("http://localhost:3000/#top", "has a path, a query or a fragment"), ("http://localhost:0", badPort), ("http://localhost:65536", badPort),
        ("http://localhost:+80", badPort), ("http://localhost:", badPort), ("http://localhost:99999999999999999999", badPort),
        ("http://[::1]3000", badPort),
    ])
    func anyOtherAddressIsRefusedNamingWhy(text: String, reason: String) {
        #expect(refusal(text) == reason)
    }

    @Test func aPortAloneIsLocalhostOverHTTP() throws {
        #expect(try ServerOrigin(localPort: 3000) == ServerOrigin("http://localhost:3000"))
    }
}

private func parse(_ text: String) -> (servers: [LaunchServer], problem: String?) {
    LaunchFile.parse(Data(text.utf8))
}

private func launch(_ name: String?, _ url: String, attaches: Bool = false, entry: Int = 0, command: LaunchCommand? = nil) throws -> LaunchServer {
    LaunchServer(name: name, origin: try ServerOrigin(url), attaches: attaches, entry: entry, command: command)
}

private func command(_ program: String, _ arguments: [String] = []) -> LaunchCommand {
    LaunchCommand(program: program, arguments: arguments, folder: "", environment: [:], fixedPort: false)
}

@Suite struct LaunchFileTests {
    @Test func entriesAreReadThroughCommentsTrailingCommasAndUnknownKeys() throws {
        let (servers, problem) = parse("""
        {
          // written by hand
          "version": "0.0.1",
          "autoVerify": true,
          "configurations": [
            { "name": "web", "runtimeExecutable": "npm", "runtimeArgs": ["run", "dev"], "port": 5173, "autoPort": true, },
            /* the default port */
            { "name": "docs", "program": "server.js" },
          ],
        }
        """)

        #expect(try servers == [
            launch("web", "http://localhost:5173", command: command("npm", ["run", "dev"])),
            launch("docs", "http://localhost:3000", entry: 1, command: command("node", ["server.js"])),
        ])
        #expect(problem == nil)
    }

    @Test(arguments: [
        (#""url": "https://shop.localhost:8443""#, true, nil), (#""url": "https://shop.localhost:8443", "port": 3000"#, true, nil),
        (#""url": "https://shop.localhost:8443", "runtimeExecutable": "npm""#, false, command("npm")),
        (#""url": "https://shop.localhost:8443", "program": "a.js""#, false, command("node", ["a.js"])),
    ] as [(String, Bool, LaunchCommand?)])
    func aURLIsTheEntrysAddressAndAttachesWithoutACommand(fields: String, attaches: Bool, command: LaunchCommand?) throws {
        let (servers, problem) = parse("{\"configurations\": [{\"name\": \"web\", \(fields)}]}")

        #expect(try servers == [launch("web", "https://shop.localhost:8443", attaches: attaches, command: command)])
        #expect(problem == nil)
    }

    @Test(arguments: [#"{"port": 4000}"#, #"{"name": null, "port": 4000}"#, #"{"name": "", "port": 4000}"#])
    func anEntryWithoutANameIsUnnamed(entry: String) throws {
        let (servers, problem) = parse("{\"configurations\": [\(entry)]}")

        #expect(try servers == [launch(nil, "http://localhost:4000")])
        #expect(problem == nil)
    }

    @Test(arguments: [
        (#"{"name": "staging", "url": "https://staging.example.com"}"#, "“staging” in .claude/launch.json isn't on this Mac: https://staging.example.com"),
        (#"{"name": "admin", "url": "http://localhost:3000/admin"}"#,
         "“admin” in .claude/launch.json has a path, a query or a fragment: http://localhost:3000/admin"),
        (#"{"name": "api", "port": 70000}"#, "“api” in .claude/launch.json has a port that isn't a whole number from 1 to 65535."),
        (#"{"name": "api", "port": 3000.5}"#, "“api” in .claude/launch.json has a port that isn't a whole number from 1 to 65535."),
        (#"{"name": "api", "port": "3000"}"#, "“api” in .claude/launch.json has a port that isn't a whole number from 1 to 65535."),
        (#"{"name": "api", "url": 3000}"#, "“api” in .claude/launch.json has a url that isn't text."),
        (#"{"name": 7, "port": 3000}"#, "Entry 1 in .claude/launch.json has a name that isn't text."),
        (#"{"url": "http://10.0.0.1"}"#, "Entry 1 in .claude/launch.json isn't on this Mac: http://10.0.0.1"),
        (#""web""#, "Entry 1 in .claude/launch.json isn't an object."),
    ])
    func aBadEntryIsSkippedAndNamedBesideAGoodOne(entry: String, expected: String) throws {
        let (servers, problem) = parse("{\"configurations\": [\(entry), {\"name\": \"web\", \"port\": 5173}]}")

        #expect(try servers == [launch("web", "http://localhost:5173", entry: 1)])
        #expect(problem == expected)
    }

    @Test func theFirstBadEntryIsTheOneReported() {
        let problem = parse(#"{"configurations": [{"port": 1}, {"name": "b", "port": 0}, {"name": "c", "port": 0}]}"#).problem

        #expect(problem == "“b” in .claude/launch.json has a port that isn't a whole number from 1 to 65535.")
    }

    @Test(arguments: [
        ("", ".claude/launch.json isn't a JSON object."), ("{\"configurations\": [", ".claude/launch.json isn't a JSON object."),
        ("[]", ".claude/launch.json isn't a JSON object."), ("{}", ".claude/launch.json has no list of configurations."),
        (#"{"configurations": {"name": "web"}}"#, ".claude/launch.json has no list of configurations."),
    ])
    func aMalformedFileGivesNoServersAndAProblem(text: String, expected: String) {
        let (servers, problem) = parse(text)

        #expect(servers.isEmpty)
        #expect(problem == expected)
    }
}

@Suite struct LaunchFileReadTests {
    private static func read(_ prepare: (RepoBuilder) throws -> Void) async throws -> (servers: [LaunchServer], problem: String?) {
        let repo = try RepoBuilder()
        try prepare(repo)
        return try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory)).launchServers()
    }

    @Test func theTopLevelsFileIsRead() async throws {
        let (servers, problem) = try await Self.read { try $0.write(".claude/launch.json", #"{"configurations": [{"name": "web", "port": 5173}]}"#) }

        #expect(try servers == [launch("web", "http://localhost:5173")])
        #expect(problem == nil)
    }

    @Test func aMissingFileGivesNoServersAndNoProblem() async throws {
        let (servers, problem) = try await Self.read { _ in }

        #expect(servers.isEmpty)
        #expect(problem == nil)
    }

    @Test func aSymlinkIsntFollowed() async throws {
        let (servers, problem) = try await Self.read { repo in
            try repo.write("elsewhere/launch.json", #"{"configurations": [{"name": "web"}]}"#)
            try FileManager.default.createSymbolicLink(
                at: repo.root.appendingPathComponent(".claude"), withDestinationURL: repo.root.appendingPathComponent("elsewhere")
            )
        }

        #expect(servers.isEmpty)
        #expect(problem == ".claude/launch.json isn't a regular file, or is behind a symlink, which Heres doesn't follow.")
    }

    @Test func aFileOver256KBIsntRead() async throws {
        let (servers, problem) = try await Self.read { try $0.write(".claude/launch.json", String(repeating: " ", count: 256 << 10) + "{}") }

        #expect(servers.isEmpty)
        #expect(problem == ".claude/launch.json is over 256 KB.")
    }
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}

private let shop = "/tmp/heres-tests/shop"

private func listener(_ pid: Int32, _ folder: String?, _ port: Int, group: Int32 = 1) -> Listener {
    Listener(pid: pid, started: Int64(pid) * 10, group: group, folder: folder, port: port)
}

private func resolve(
    _ named: [LaunchServer], started: [StartedServer] = [], _ listeners: [Listener], others: [String] = []
) -> [SiteServer] {
    SiteServers.resolve(named: named, started: started, listeners: listeners, worktree: RepoKey(root: shop), others: others.map(RepoKey.init))
}

@Suite struct SiteServersTests {
    private let web = LaunchServer(name: "web", origin: ServerOrigin(localPort: 3000), attaches: false)
    private let attached = LaunchServer(name: "web", origin: ServerOrigin(localPort: 3000), attaches: true)

    private func server(
        _ state: SiteServer.State, name: String? = "web", port: Int = 3000, place: String?, instance: String?, attaches: Bool = false
    ) -> SiteServer {
        SiteServer(name: name, origin: ServerOrigin(localPort: port), state: state, place: place, instance: instance, attaches: attaches)
    }

    @Test(arguments: [(shop, ""), (shop + "/apps/web", "apps/web")])
    func anEntryRunsWhenItsPortsProcessWorksInTheWorktree(folder: String, place: String) {
        #expect(resolve([web], [listener(5, folder, 3000)]) == [server(.running, place: place, instance: "5:50")])
    }

    @Test func anEntryWithoutAListenerIsntRunning() {
        #expect(resolve([web], [listener(5, shop, 3001)]).first == server(.notRunning, place: nil, instance: nil))
    }

    @Test func anEntryWhosePortAnotherWorktreeUsesBelongsToThatWorktree() {
        let servers = resolve([web, attached], [listener(5, "/tmp/heres-tests/shop-blue/site", 3000)], others: ["/tmp/heres-tests/shop-blue"])

        #expect(servers == [
            server(.otherWorktree, place: "site", instance: "5:50"), server(.otherWorktree, place: "site", instance: "5:50", attaches: true),
        ])
    }

    @Test(arguments: [("/tmp/heres-tests/api" as String?, "api" as String?), (shop + "-old", "shop-old"), (nil, nil)])
    func anEntryWhosePortAnotherFolderUsesIsElsewhereUnlessItAttaches(folder: String?, place: String?) {
        let servers = resolve([web, attached], [listener(5, folder, 3000)])

        #expect(servers == [server(.elsewhere, place: place, instance: "5:50"), server(.running, place: place, instance: "5:50", attaches: true)])
    }

    @Test func aProcessInANestedWorktreeBelongsToIt() {
        let nested = shop + "/.claude/worktrees/blue"

        let servers = resolve([web], [listener(5, nested, 3000), listener(6, nested + "/site", 3001)], others: [nested])

        #expect(servers == [server(.otherWorktree, place: "blue", instance: "5:50")])
    }

    @Test func aProcessInAWorktreeNestedInAnotherOneBelongsToTheNestedOne() {
        #expect(resolve([web], [listener(5, shop, 3000)], others: ["/tmp/heres-tests"]) == [server(.running, place: "", instance: "5:50")])
    }

    @Test func theWorktreesListenerWinsAPortOthersShare() {
        let servers = resolve([web], [listener(4, "/tmp/heres-tests/api", 3000), listener(5, shop, 3000)])

        #expect(servers == [server(.running, place: "", instance: "5:50")])
    }

    @Test func severalListenersOnAPortAreOneServer() {
        let listeners = [listener(7, shop, 3000), listener(5, shop, 3000), listener(5, shop, 3000), listener(9, shop, 4000), listener(8, shop, 4000)]

        #expect(resolve([web], listeners) == [
            server(.running, place: "", instance: "5:50,7:70"), server(.running, name: nil, port: 4000, place: "", instance: "8:80,9:90"),
        ])
    }

    @Test func foundServersFollowTheNamedOnesByPort() {
        let named = [LaunchServer(name: "web", origin: ServerOrigin(localPort: 9000), attaches: false), web]
        let listeners = [listener(1, shop, 8080), listener(2, shop + "/docs", 4321), listener(3, "/tmp/heres-tests/api", 5000), listener(4, shop, 3000)]

        #expect(resolve(named, listeners) == [
            server(.notRunning, port: 9000, place: nil, instance: nil), server(.running, place: "", instance: "4:40"),
            server(.running, name: nil, port: 4321, place: "docs", instance: "2:20"), server(.running, name: nil, port: 8080, place: "", instance: "1:10"),
        ])
    }
}

@Suite struct StartedServersTests {
    private static let blue = "/tmp/heres-tests/shop-blue"
    private let run = UUID(), otherRun = UUID()
    private let web = LaunchServer(name: "web", origin: ServerOrigin(localPort: 3000), attaches: false, command: command("npm", ["run", "dev"]))
    private let api = LaunchServer(name: "api", origin: ServerOrigin(localPort: 3000), attaches: false, entry: 1, command: command("npm", ["run", "api"]))

    private func started(_ server: LaunchServer, port: Int) -> StartedServer {
        StartedServer(id: run, server: server, group: 70, port: port)
    }

    private func server(
        _ state: SiteServer.State, _ launch: LaunchServer?, name: String? = "web", port: Int, instance: String? = nil, run: UUID? = nil
    ) -> SiteServer {
        SiteServer(
            name: name, origin: ServerOrigin(localPort: port), state: state, place: instance == nil ? nil : "", instance: instance, attaches: false,
            launch: launch, run: run
        )
    }

    @Test func anEntryWithACommandCanStart() {
        #expect(resolve([web], []) == [server(.notRunning, web, port: 3000)])
        #expect(resolve([web], [listener(5, shop, 3000)]) == [server(.running, web, port: 3000, instance: "5:50")])
    }

    @Test(arguments: [3000, 49_812])
    func aStartedServerRunsOnItsChosenPort(port: Int) {
        let servers = resolve([web], started: [started(web, port: port)], [listener(71, shop, port, group: 70)])

        #expect(servers == [server(.running, web, port: port, instance: "71:710", run: run)])
    }

    @Test func aStartedServerRunsOnTheLowestPortItsGroupTookWithoutTheChosenOne() {
        let listeners = [listener(72, shop, 24_678, group: 70), listener(71, shop, 5173, group: 70)]

        #expect(resolve([web], started: [started(web, port: 3000)], listeners).first == server(.running, web, port: 5173, instance: "71:710", run: run))
    }

    @Test func aStartedServerOnTwoPortsRunsOnTheChosenOneAndTheOtherIsFound() {
        let listeners = [listener(71, shop, 3000, group: 70), listener(71, shop, 1234, group: 70)]

        #expect(resolve([web], started: [started(web, port: 3000)], listeners) == [
            server(.running, web, port: 3000, instance: "71:710", run: run), server(.running, nil, name: nil, port: 1234, instance: "71:710"),
        ])
    }

    @Test func aStartedServersAddressKeepsItsEntrysSchemeAndHost() throws {
        let secure = LaunchServer(name: "web", origin: try ServerOrigin("https://shop.localhost:3000"), attaches: false, command: web.command)

        let servers = resolve([secure], started: [started(secure, port: 49_812)], [listener(71, shop, 49_812, group: 70)])

        #expect(servers.map(\.origin.description) == ["https://shop.localhost:49812"])
    }

    @Test func aStartedServerThatDoesntListenIsntRunningAtItsChosenPort() {
        #expect(resolve([web], started: [started(web, port: 49_812)], []) == [server(.notRunning, web, port: 49_812, run: run)])
    }

    @Test func anEntryAnotherProcessOfTheWorktreeRunsHasNoRunWhileItsStartedServerDoesntListen() {
        let servers = resolve([web], started: [started(web, port: 49_812)], [listener(5, shop, 3000)])

        #expect(servers == [server(.running, web, port: 3000, instance: "5:50")])
    }

    @Test func aStartedServerIsntTakenForTheOneThatHoldsItsPort() {
        let holder = StartedServer(id: otherRun, server: web, group: 80, port: 3000)

        let servers = resolve([web, api], started: [holder, started(api, port: 49_812)], [listener(81, shop, 3000, group: 80)])

        #expect(servers == [
            server(.running, web, port: 3000, instance: "81:810", run: otherRun), server(.notRunning, api, name: "api", port: 49_812, run: run),
        ])
    }

    @Test(arguments: [true, false])
    func aStartedServerIsItsWorktreesBesideOneAnotherWorktreeRuns(listens: Bool) {
        let theirs = listener(5, Self.blue, 3000), ours = listener(71, shop, 49_812, group: 70)

        let servers = resolve([web], started: [started(web, port: 49_812)], listens ? [theirs, ours] : [theirs], others: [Self.blue])

        #expect(servers == [server(listens ? .running : .notRunning, web, port: 49_812, instance: listens ? "71:710" : nil, run: run)])
    }

    @Test func aStartedServerWhoseEntryWasEditedIsListedAfterTheNamedOnesAndCantStart() {
        let edited = LaunchServer(name: "web", origin: web.origin, attaches: false, command: command("yarn", ["dev"]))

        let running = resolve([edited], started: [started(web, port: 49_812)], [listener(71, shop, 49_812, group: 70), listener(5, shop, 4000)])
        let failed = resolve([edited], started: [started(web, port: 49_812)], [])

        #expect(running == [
            server(.notRunning, edited, port: 3000), server(.running, nil, port: 49_812, instance: "71:710", run: run),
            server(.running, nil, name: nil, port: 4000, instance: "5:50"),
        ])
        #expect(failed == [server(.notRunning, edited, port: 3000), server(.notRunning, nil, port: 49_812, run: run)])
    }

    @Test func entriesWithTheSameNameAndCommandKeepTheirOwnStartedServer() {
        let first = LaunchServer(name: nil, origin: ServerOrigin(localPort: 3000), attaches: false, entry: 0, command: web.command)
        let second = LaunchServer(name: nil, origin: ServerOrigin(localPort: 3001), attaches: false, entry: 1, command: web.command)

        let servers = resolve([first, second], started: [started(second, port: 3001)], [listener(71, shop, 3001, group: 70)])

        #expect(servers == [server(.notRunning, first, name: nil, port: 3000), server(.running, second, name: nil, port: 3001, instance: "71:710", run: run)])
    }

    @Test func theEntrysOwnPortIsFoundWhenAnotherProcessTakesItAfterAMove() {
        let listeners = [listener(71, shop, 49_812, group: 70), listener(5, shop, 3000)]

        #expect(resolve([web], started: [started(web, port: 49_812)], listeners) == [
            server(.running, web, port: 49_812, instance: "71:710", run: run), server(.running, nil, name: nil, port: 3000, instance: "5:50"),
        ])
    }
}
