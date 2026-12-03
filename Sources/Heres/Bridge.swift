import AppKit
import GitCore
import WebKit

/// Answers the page's bridge requests for one window's repo, keeps its preferences, and sends it events.
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    /// The page reaches the bridge as `window.webkit.messageHandlers.heres`.
    static let name = "heres"

    /// An event for the page's `window.heres.onEvent`.
    enum Event {
        case refresh, worktree, focusSearch, toggleDiffLayout, toggleUncommitted, fetch, pull, navigate, sendSelection, previousNote, nextNote, replies
        case addComment, sendReview, previousComment, nextComment
    }

    private enum Navigation {
        case target(OpenTarget)
        case notes(NoteSet)
    }

    private static let globalPrefsKey = "prefs.global"

    weak var webView: WKWebView?
    private let client: GitClient
    private let selections: SelectionStore
    private let defaults: UserDefaults
    private var pendingNavigation: Navigation?
    private var pendingReplies: [ReviewReplies] = []
    private var isClosed = false
    /// The page's count of unsent comments, as its latest `setReview` or `sendReview` gave it.
    private(set) var unsentComments = 0

    init(client: GitClient, selections: SelectionStore, defaults: UserDefaults = .standard) {
        self.client = client
        self.selections = selections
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
        case .worktree: ["type": "worktree"]
        case .focusSearch: ["type": "command", "name": "focusSearch"]
        case .toggleDiffLayout: ["type": "command", "name": "toggleDiffLayout"]
        case .toggleUncommitted: ["type": "command", "name": "toggleUncommitted"]
        case .fetch: ["type": "command", "name": "fetch"]
        case .pull: ["type": "command", "name": "pull"]
        case .navigate: ["type": "navigate"]
        case .sendSelection: ["type": "command", "name": "sendSelection"]
        case .previousNote: ["type": "command", "name": "previousNote"]
        case .nextNote: ["type": "command", "name": "nextNote"]
        case .replies: ["type": "replies"]
        case .addComment: ["type": "command", "name": "addComment"]
        case .sendReview: ["type": "command", "name": "sendReview"]
        case .previousComment: ["type": "command", "name": "previousComment"]
        case .nextComment: ["type": "command", "name": "nextComment"]
        }
        webView?.callAsyncJavaScript("window.heres?.onEvent(event)", arguments: ["event": payload], in: nil, in: .page, completionHandler: nil)
    }

    /// Keeps a target for the page to take with `takeNavigation`, replacing any it hasn't taken, and tells the page.
    func queueNavigation(_ target: OpenTarget) {
        pendingNavigation = .target(target)
        send(.navigate)
    }

    /// Keeps a note set for the page to take with `takeNavigation`, replacing any target or set it hasn't taken, and tells the page.
    func queueNotes(_ set: NoteSet) {
        pendingNavigation = .notes(set)
        send(.navigate)
    }

    /// Keeps an agent's replies for the page to take with `takeReplies`, after any it hasn't taken, and tells the page.
    func queueReplies(_ replies: ReviewReplies) {
        pendingReplies.append(replies)
        send(.replies)
    }

    /// Stops storing the page's selection reports and reviews, once its window has closed.
    func close() {
        isClosed = true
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
            return .repoInfo(client.repo)
        case .git(let gitRequest):
            return await BridgeReply.run(gitRequest, on: client)
        case .action(let action):
            do throws(GitError) {
                try await client.perform(action)
                return .success([:])
            } catch {
                return BridgeReply(error)
            }
        case .prefs:
            var data: [String: JSONValue] = [:]
            for (name, key) in ["global": Self.globalPrefsKey, "repo": Self.repoPrefsKey(client.repo.root)] {
                do {
                    data[name] = .object(try prefs(key))
                } catch {
                    return Self.prefsFailure(key, error)
                }
            }
            return .success(data)
        case .setPrefs(let global, let repo):
            if let repo {
                let reply = merge(repo, into: Self.repoPrefsKey(client.repo.root))
                guard case .success = reply else { return reply }
            }
            return global.map { merge($0, into: Self.globalPrefsKey) } ?? .success([:])
        case .copyText(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return .success([:])
        case .takeNavigation:
            defer { pendingNavigation = nil }
            switch pendingNavigation {
            case .target(let target): return .navigation(target)
            case .notes(let set): return .notes(set)
            case nil: return .success([:])
            }
        case .setSelection(let report), .sendSelection(let report):
            // a report the page sent as its window closed would bring the window's entry back
            guard !isClosed else { return .success([:]) }
            let key = RepoKey(root: client.repo.root)
            do {
                if case .sendSelection = request {
                    try selections.send(report, for: key, commonDir: client.repo.commonDir, id: UUID(), at: Date())
                } else {
                    try selections.update(report, for: key, commonDir: client.repo.commonDir)
                }
                return .success([:])
            } catch {
                return .failure(code: "selectionFailed", message: error.localizedDescription)
            }
        case .setReview(let review, let unsent):
            return storeReview(unsent: unsent) { key, commonDir in try selections.updateReview(review, for: key, commonDir: commonDir) }
        case .sendReview(let review, let sent, let unsent):
            return storeReview(unsent: unsent) { key, commonDir in
                try selections.sendReview(review, sent: sent, for: key, commonDir: commonDir, id: UUID(), at: Date())
            }
        case .takeReplies:
            defer { pendingReplies = [] }
            return .replies(pendingReplies)
        }
    }

    private func storeReview(unsent: Int, _ store: (RepoKey, String) throws -> Void) -> BridgeReply {
        // a review the page sent as its window closed would bring the window's entry back
        guard !isClosed else { return .success([:]) }
        unsentComments = unsent
        do {
            try store(RepoKey(root: client.repo.root), client.repo.commonDir)
            return .success([:])
        } catch {
            let message = if let error = error as? GitError, case .failure(_, let text) = BridgeReply(error) { text } else { error.localizedDescription }
            return .failure(code: "reviewFailed", message: message)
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

    /// The value as the Foundation object a script message reply carries.
    static func foundationObject(_ value: JSONValue) -> Any {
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
