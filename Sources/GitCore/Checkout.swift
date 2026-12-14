import Foundation

/// What the page showed as checked out: its branch, nil when detached, and its commit.
public struct ShownHead: Sendable, Equatable {
    public let branch: RefName?
    public let commit: CommitHash

    public init(branch: RefName?, commit: CommitHash) {
        self.branch = branch
        self.commit = commit
    }
}

/// Where a switch goes: a local branch, a new local branch tracking a remote one, or a new branch at a commit.
public enum SwitchTarget: Sendable, Equatable {
    case branch(RefName, tip: CommitHash)
    case remote(RefName, tip: CommitHash)
    case create(RefName, start: CommitHash)

    /// The target's name without `refs/heads/`, or without `refs/remotes/` for a remote branch.
    public var shortName: String {
        switch self {
        case .branch(let name, _), .create(let name, _): String(name.value.dropFirst("refs/heads/".count))
        case .remote(let name, _): String(name.value.dropFirst("refs/remotes/".count))
        }
    }
}

/// A switch as the page asks for it: the HEAD it showed, the target, Switch and Pull, and whether a Claude Code session works in the worktree.
public struct SwitchRequest: Sendable, Equatable {
    public let head: ShownHead
    public let target: SwitchTarget
    public let pull: Bool
    public let agentSession: Bool

    public init(head: ShownHead, target: SwitchTarget, pull: Bool, agentSession: Bool) {
        self.head = head
        self.target = target
        self.pull = pull
        self.agentSession = agentSession
    }
}

/// A question asked before the switch goes on; false cancels it.
public enum SwitchQuestion: Sendable, Equatable {
    case agentSession, leaveCommits(count: Int), bringChanges(gitMessage: String)
}

/// What a Bring Changes stash came to.
public enum StashOutcome: Sendable, Equatable {
    case restored, kept(name: String, gitMessage: String)
}

/// A finished switch: the branch now checked out, and what else happened.
public struct SwitchResult: Sendable, Equatable {
    public let branch: RefName
    public let stash: StashOutcome?
    public let pullError: String?
    public let hookError: String?

    public init(branch: RefName, stash: StashOutcome? = nil, pullError: String? = nil, hookError: String? = nil) {
        self.branch = branch
        self.stash = stash
        self.pullError = pullError
        self.hookError = hookError
    }
}

extension GitClient {
    private enum SwitchOutcome {
        case switched(hookError: String?), blocked(gitMessage: String)
    }

    /// Runs a switch from its checks to its outcome; nil when an answer cancels it; throws `failed` with the refusal or git's message.
    public func switchBranch(_ request: SwitchRequest, ask: @Sendable (SwitchQuestion) async -> Bool) async throws(GitError) -> SwitchResult? {
        let branch = try await checkHead(request.head)
        let destination = try await destination(of: request.target)
        if request.agentSession, await !ask(.agentSession) { return nil }
        // a new branch at HEAD's commit keeps what HEAD holds
        if branch == nil, request.target != .create(destination, start: request.head.commit) {
            let count = try await leftBehindCount()
            if count > 0, await !ask(.leaveCommits(count: count)) { return nil }
        }
        let command = Self.switchCommand(request.target, to: destination)
        switch try await runSwitch(command, from: branch) {
        case .switched(let hookError):
            return SwitchResult(branch: destination, pullError: request.pull ? await pullError() : nil, hookError: hookError)
        case .blocked(let gitMessage):
            guard await ask(.bringChanges(gitMessage: gitMessage)) else { return nil }
            return try await bringChanges(request, command: command, from: branch, to: destination, refusal: gitMessage)
        }
    }

    /// Creates a branch at a commit, without switching or tracking; throws `failed` with the refusal or git's message.
    public func createBranch(_ name: RefName, at start: CommitHash) async throws(GitError) {
        guard try await resolveCommit(Revision(name.value)) == nil else {
            throw Self.refusal("A branch named \(name.value.dropFirst("refs/heads/".count)) already exists.")
        }
        _ = try await git(.createBranch(name, start: start))
    }

    /// Throws a refusal unless HEAD is the commit and branch the page showed; returns the branch.
    func checkHead(_ shown: ShownHead) async throws(GitError) -> RefName? {
        // an unborn HEAD resolves to no commit, and git can't name its branch
        guard try await resolveCommit(Revision("HEAD")) == shown.commit, try await headBranch() == shown.branch else {
            throw Self.refusal("HEAD moved since the page read it.")
        }
        return shown.branch
    }

    private func destination(of target: SwitchTarget) async throws(GitError) -> RefName {
        switch target {
        case .branch(let name, let tip):
            try await checkTip(name, tip, shortName: target.shortName)
            return name
        case .remote(let name, let tip):
            try await checkTip(name, tip, shortName: target.shortName)
            let prefixes = try await git(.remotes).split(separator: "\n").map { "refs/remotes/\($0)/" }
            guard let prefix = prefixes.filter({ name.value.hasPrefix($0) }).max(by: { $0.count < $1.count }) else {
                throw Self.refusal("\(target.shortName) isn't a branch of a configured remote.")
            }
            let localName = String(name.value.dropFirst(prefix.count)), local = try RefName("refs/heads/" + localName)
            guard try await resolveCommit(Revision(local.value)) == nil else { throw Self.refusal("A local branch \(localName) already exists.") }
            return local
        case .create(let name, let start):
            guard try await resolveCommit(Revision(name.value)) == nil else { throw Self.refusal("A branch named \(target.shortName) already exists.") }
            guard try await resolveCommit(Revision(start.value)) != nil else {
                throw Self.refusal("\(start.value.prefix(7)) isn't a commit in this repository.")
            }
            return name
        }
    }

    private func checkTip(_ name: RefName, _ tip: CommitHash, shortName: String) async throws(GitError) {
        guard let current = try await resolveCommit(Revision(name.value)) else { throw Self.refusal("\(shortName) no longer exists.") }
        guard current == tip else { throw Self.refusal("\(shortName) moved since the page read it.") }
    }

    private static func switchCommand(_ target: SwitchTarget, to destination: RefName) -> GitCommand {
        switch target {
        case .branch(let name, _): .switchTo(name)
        case .remote(let name, _): .createTracking(local: destination, remote: name)
        case .create(let name, let start): .createAndSwitch(name, start: start)
        }
    }

    // a failing post-checkout hook exits after HEAD moved; exit 1 with HEAD in place is git refusing to overwrite local changes
    private func runSwitch(_ command: GitCommand, from branch: RefName?) async throws(GitError) -> SwitchOutcome {
        do {
            _ = try await git(command)
            return .switched(hookError: nil)
        } catch .failed(let exitCode, let stderr) where exitCode > 0 {
            if try await headBranch() != branch { return .switched(hookError: Self.message(.failed(exitCode: exitCode, stderr: stderr))) }
            guard exitCode == 1 else { throw .failed(exitCode: exitCode, stderr: stderr) }
            return .blocked(gitMessage: stderr)
        }
    }

    private func bringChanges(
        _ request: SwitchRequest, command: GitCommand, from branch: RefName?, to destination: RefName, refusal: String
    ) async throws(GitError) -> SwitchResult {
        let from = branch.map { String($0.value.dropFirst("refs/heads/".count)) } ?? String(request.head.commit.value.prefix(7))
        let message = "Heres: \(from) → \(request.target.shortName)"
        guard let stash = try await pushStash(.stashPush(message: message), message: message) else { throw .failed(exitCode: 1, stderr: refusal) }

        let hookError: String?
        do throws(GitError) {
            switch try await runSwitch(command, from: branch) {
            case .switched(let error): hookError = error
            case .blocked(let gitMessage): throw .failed(exitCode: 1, stderr: gitMessage)
            }
        } catch {
            // HEAD didn't move, so the changes go back where they came from
            guard case .kept(let name, _) = await restoreStash(stash.hash) else { throw error }
            throw .failed(exitCode: 0, stderr: Self.message(error) + "\nYour changes are in \(name).")
        }
        let pullError = request.pull ? await pullError() : nil
        return SwitchResult(branch: destination, stash: await restoreStash(stash.hash), pullError: pullError, hookError: hookError)
    }

    /// Pushes a stash and returns its entry, found by its message; nil when git stashed nothing; throws naming the message when another stash is newest.
    func pushStash(_ command: GitCommand, message: String) async throws(GitError) -> StashEntry? {
        let previous = try await stashEntries().first?.hash
        _ = try await git(command)
        let unnamed = "Your changes are stashed as “\(message)”; find them with git stash list."
        let entries: [StashEntry]
        do throws(GitError) {
            entries = try await stashEntries()
        } catch {
            throw .failed(exitCode: 0, stderr: Self.message(error) + "\n" + unnamed)
        }
        guard let stash = entries.first, stash.hash != previous else { return nil }
        // another worktree stashed in between, so the newest entry isn't this one
        guard stash.subject.hasSuffix(message) else { throw Self.refusal(unnamed) }
        return stash
    }

    /// Applies a stash with its index and drops it, or keeps it, naming it, when either fails.
    func restoreStash(_ stash: CommitHash) async -> StashOutcome {
        do throws(GitError) {
            _ = try await git(.stashApply(stash))
        } catch {
            return .kept(name: await stashName(stash), gitMessage: Self.message(error))
        }
        do throws(GitError) {
            guard let entry = try await stashEntries().first(where: { $0.hash == stash }) else {
                return .kept(name: String(stash.value.prefix(7)), gitMessage: "Heres restored your changes but couldn't find their stash to drop it.")
            }
            _ = try await git(.stashDrop(entry: entry))
            return .restored
        } catch {
            return .kept(name: await stashName(stash), gitMessage: Self.message(error))
        }
    }

    /// A stash's selector, or its first 7 hash characters when it is no longer listed.
    func stashName(_ stash: CommitHash) async -> String {
        let entry = try? await stashEntries().first { $0.hash == stash }
        return entry?.name ?? String(stash.value.prefix(7))
    }

    private func pullError() async -> String? {
        do throws(GitError) {
            try await perform(.pull)
            return nil
        } catch {
            return Self.message(error)
        }
    }

    private func headBranch() async throws(GitError) -> RefName? {
        let output = try await git(.headBranch)
        guard output.hasSuffix("\n") else { throw Self.malformedHeadBranch }
        let name = String(output.dropLast())
        if name == "HEAD" { return nil }
        guard let ref = try? RefName(name) else { throw Self.malformedHeadBranch }
        return ref
    }

    private static let malformedHeadBranch = GitError.failed(exitCode: 0, stderr: "Unexpected output from git rev-parse: expected HEAD's full ref name")

    private func leftBehindCount() async throws(GitError) -> Int {
        let output = try await git(.leftBehindCount)
        guard output.hasSuffix("\n"), let count = Int(output.dropLast()) else {
            throw .failed(exitCode: 0, stderr: "Unexpected output from git rev-list: expected a count of commits")
        }
        return count
    }

    /// The stash's entries, newest first.
    func stashEntries() async throws(GitError) -> [StashEntry] {
        try StashEntry.list(parsing: try await git(.stashEntries))
    }

    private static func refusal(_ reason: String) -> GitError {
        .failed(exitCode: 0, stderr: reason)
    }

    private static func message(_ error: GitError) -> String {
        guard case .failure(_, let message) = BridgeReply(error) else { return "\(error)" }
        return message
    }
}

/// A stash entry as `stashEntries` lists it: its position, its commit and its reflog subject.
public struct StashEntry: Sendable, Equatable {
    public let index: Int
    public let hash: CommitHash
    public let subject: String

    /// The entry's selector, such as `stash@{0}`.
    public var name: String { "stash@{\(index)}" }

    /// Reads `stashEntries`' output, newest first; throws `failed` naming what was expected.
    public static func list(parsing output: String) throws(GitError) -> [StashEntry] {
        var lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.removeLast().isEmpty else { throw malformed("each entry to end with a newline") }
        var entries: [StashEntry] = []
        for line in lines {
            let fields = line.split(separator: "\u{0}", omittingEmptySubsequences: false)
            guard fields.count == 3 else { throw malformed("a selector, a commit and a subject, NUL-separated") }
            let selector = fields[0]
            guard selector.hasPrefix("stash@{"), selector.hasSuffix("}"),
                  let index = Int(selector.dropFirst("stash@{".count).dropLast()), index >= 0
            else { throw malformed("a selector such as stash@{0}") }
            guard [40, 64].contains(fields[1].utf8.count), let hash = try? CommitHash(String(fields[1])) else {
                throw malformed("a full commit hash")
            }
            entries.append(StashEntry(index: index, hash: hash, subject: String(fields[2])))
        }
        return entries
    }

    private static func malformed(_ expected: String) -> GitError {
        .failed(exitCode: 0, stderr: "Unexpected output from git log -g: expected \(expected)")
    }
}
