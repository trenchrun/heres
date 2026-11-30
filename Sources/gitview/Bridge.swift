import AppKit
import GitCore
import WebKit

/// Answers the page's bridge requests for one window's repo, keeps its preferences, and sends it events.
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    /// The page reaches the bridge as `window.webkit.messageHandlers.gitview`.
    static let name = "gitview"

    /// An event for the page's `window.gitview.onEvent`.
    enum Event {
        case refresh, focusSearch, toggleDiffLayout
    }

    private static let globalPrefsKey = "prefs.global"
    private static let noRepository = BridgeReply.failure(code: "noRepository", message: "No repository is open in this window.")

    weak var webView: WKWebView?
    private let repo: Task<Result<GitClient, GitError>, Never>?
    private let defaults: UserDefaults

    /// Opens the repo containing a folder for the page's requests; without a folder, repo requests reply `noRepository`.
    init(repoPath: URL?, defaults: UserDefaults = .standard) {
        repo = repoPath.map { path in Task { await Self.open(path) } }
        self.defaults = defaults
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        let request: BridgeRequest
        do throws(GitError) {
            request = try Self.decode(message.body)
        } catch {
            replyHandler(Self.foundationObject(BridgeReply(error).json), nil)
            return
        }
        Task {
            replyHandler(Self.foundationObject(await reply(to: request).json), nil)
        }
    }

    /// Sends the page an event; the page drops events that arrive before it has loaded.
    func send(_ event: Event) {
        let payload: [String: Any] = switch event {
        case .refresh: ["type": "refresh"]
        case .focusSearch: ["type": "command", "name": "focusSearch"]
        case .toggleDiffLayout: ["type": "command", "name": "toggleDiffLayout"]
        }
        webView?.callAsyncJavaScript("window.gitview?.onEvent(event)", arguments: ["event": payload], in: nil, in: .page, completionHandler: nil)
    }

    private static func open(_ path: URL) async -> Result<GitClient, GitError> {
        do throws(GitError) {
            let runner = GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
            return .success(try await GitClient.open(path, runner: runner))
        } catch {
            return .failure(error)
        }
    }

    private static func decode(_ body: Any) throws(GitError) -> BridgeRequest {
        guard let body = body as? [String: Any], let kind = body["kind"] as? String else {
            throw .invalidRequest(field: "kind", reason: "expected a string")
        }
        guard let params = body["params"] as? [String: Any] else { throw .invalidRequest(field: "params", reason: "expected an object") }
        return try BridgeRequest.decode(kind: kind, params: params)
    }

    private func reply(to request: BridgeRequest) async -> BridgeReply {
        switch request {
        case .repoInfo:
            return await withClient { client in .repoInfo(client.repo) }
        case .git(let gitRequest):
            return await withClient { client in await BridgeReply.run(gitRequest, on: client) }
        case .prefs:
            var keys = ["global": Self.globalPrefsKey]
            if let repo, case .success(let client) = await repo.value { keys["repo"] = Self.repoPrefsKey(client.repo.root) }
            var data: [String: JSONValue] = ["repo": .object([:])]
            for (name, key) in keys {
                do {
                    data[name] = .object(try prefs(key))
                } catch {
                    return Self.prefsFailure(key, error)
                }
            }
            return .success(data)
        case .setPrefs(let global, let repo):
            if let repo {
                let reply = await withClient { client in merge(repo, into: Self.repoPrefsKey(client.repo.root)) }
                guard case .success = reply else { return reply }
            }
            return global.map { merge($0, into: Self.globalPrefsKey) } ?? .success([:])
        case .copyText(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return .success([:])
        }
    }

    private func withClient(_ body: (GitClient) async -> BridgeReply) async -> BridgeReply {
        guard let repo else { return Self.noRepository }
        switch await repo.value {
        case .success(let client): return await body(client)
        case .failure(let error): return BridgeReply(error)
        }
    }

    private func prefs(_ key: String) throws -> [String: JSONValue] {
        guard let stored = defaults.object(forKey: key) else { return [:] }
        guard let data = stored as? Data else { throw CocoaError(.coderReadCorrupt) }
        return try JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    // top-level keys replace the stored ones; others are kept
    private func merge(_ changes: [String: JSONValue], into key: String) -> BridgeReply {
        do {
            defaults.set(try JSONEncoder().encode(try prefs(key).merging(changes) { $1 }), forKey: key)
            return .success([:])
        } catch {
            return Self.prefsFailure(key, error)
        }
    }

    private static func repoPrefsKey(_ root: String) -> String {
        "prefs.repo.\(root)"
    }

    private static func prefsFailure(_ key: String, _ error: any Error) -> BridgeReply {
        .failure(code: "prefsFailed", message: "The preferences under \(key) couldn't be read or saved: \(error.localizedDescription)")
    }

    private static func foundationObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: NSNull()
        case .bool(let bool): bool
        case .number(let number): number
        case .string(let string): string
        case .array(let array): array.map(foundationObject)
        case .object(let object): object.mapValues(foundationObject)
        }
    }
}
