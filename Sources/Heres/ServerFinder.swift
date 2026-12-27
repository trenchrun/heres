import Foundation
import GitCore
import ProcessLookup

/// What servers answered at `/`: whether it was HTML, kept while the same processes listen.
struct ServerAnswers {
    private struct Key: Hashable {
        let origin: ServerOrigin, instance: String
    }

    private static let redirects: Set = [301, 302, 303, 307, 308], htmlTypes: Set = ["text/html", "application/xhtml+xml"]
    private var kept: [Key: Bool] = [:]

    /// Whether an answer is a page, at any status, or a redirect.
    static func isHTML(status: Int, contentType: String?) -> Bool {
        if redirects.contains(status) { return true }
        let type = (contentType ?? "").prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
        return htmlTypes.contains(type)
    }

    /// Whether a server is asked: one that runs, or a port where no process is seen, since another user's isn't visible, unless Heres started its server.
    static func asks(_ server: SiteServer) -> Bool {
        server.state == .running || server.state == .notRunning && server.run == nil
    }

    /// The server as its answer leaves it, nil when left out, which one Heres started never is; `html` is nil without an answer.
    static func settled(_ server: SiteServer, html: Bool?) -> SiteServer? {
        if server.name == nil, server.run == nil, html == false { return nil }
        guard server.state == .notRunning, html != nil else { return server }
        return SiteServer(
            name: server.name, origin: server.origin, state: server.attaches ? .running : .elsewhere, place: server.place, instance: server.instance,
            attaches: server.attaches, launch: server.launch, run: server.run
        )
    }

    func kept(for server: SiteServer) -> Bool? {
        server.instance.flatMap { kept[Key(origin: server.origin, instance: $0)] }
    }

    /// Keeps a lookup's answers in place of the ones before.
    mutating func keep(_ answers: [(server: SiteServer, html: Bool?)]) {
        kept = [:]
        for (server, html) in answers {
            guard let html, let instance = server.instance else { continue }
            kept[Key(origin: server.origin, instance: instance)] = html
        }
    }
}

/// Finds a worktree's site servers and asks each running one whether it serves HTML at `/`.
@MainActor
final class ServerFinder {
    private static let timeout: TimeInterval = 3
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        // a system proxy never sees a local address
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration, delegate: LocalServerDelegate(), delegateQueue: nil)
    }()

    private let client: GitClient
    private let runs: ServerRuns
    private let others: @MainActor () -> [String]
    private var answers = ServerAnswers()

    /// Finds the servers of the client's worktree, those in `runs` included; `others` gives the repository's other worktrees' top levels.
    init(client: GitClient, runs: ServerRuns, others: @escaping @MainActor () -> [String]) {
        self.client = client
        self.runs = runs
        self.others = others
    }

    /// The `servers` reply, once each server asked has answered or had 3 seconds.
    func reply() async -> BridgeReply {
        let started = runs.started(in: RepoKey(root: client.repo.root))
        let (found, problem) = await Self.look(client, started: started, others: others())
        let servers = runs.settled(found, of: started)
        var html = servers.map(answers.kept)
        await withTaskGroup(of: (Int, Bool?).self) { group in
            for (index, server) in servers.enumerated() where html[index] == nil && ServerAnswers.asks(server) {
                group.addTask { (index, await Self.ask(server.origin)) }
            }
            for await (index, answer) in group { html[index] = answer }
        }
        let answered = zip(servers, html).map { (server: $0, html: $1) }
        answers.keep(answered)
        return .servers(
            answered.compactMap { server, html in ServerAnswers.settled(server, html: html).map { ($0, html, runs.siteRun(of: server)) } }, problem: problem
        )
    }

    @concurrent private static func look(
        _ client: GitClient, started: [StartedServer], others: [String]
    ) async -> (servers: [SiteServer], problem: String?) {
        let (named, problem) = client.launchServers(), worktree = RepoKey(root: client.repo.root)
        let servers = SiteServers.resolve(
            named: named, started: started, listeners: ProcessLookup.listeners(), worktree: worktree, others: others.map(RepoKey.init)
        )
        return (servers, problem)
    }

    // whether `/` is HTML, from the answer's headers; nil without an answer
    @concurrent private static func ask(_ origin: ServerOrigin) async -> Bool? {
        guard let url = URL(string: "\(origin)/") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (body, response) = try? await session.bytes(for: request) else { return nil }
        body.task.cancel()
        return (response as? HTTPURLResponse).map {
            ServerAnswers.isHTML(status: $0.statusCode, contentType: $0.value(forHTTPHeaderField: "Content-Type"))
        }
    }
}

/// Answers for the finder's requests, all to this Mac: redirects aren't followed, and self-signed certificates are accepted.
private final class LocalServerDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let trust = challenge.protectionSpace.serverTrust else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }
}
