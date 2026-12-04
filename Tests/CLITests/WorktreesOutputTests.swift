import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct WorktreesOutputTests {
    @Test func theCompactFormNamesTheBaseAndLeavesOutUnsetFields() throws {
        let overview = WorktreeOverview(base: try base(), commonDir: "/r/.git", entries: [
            try entry("/r", branch: "refs/heads/main", main: true, lastActivity: activity,
                      comparison: comparison(ahead: 0, behind: 0, files: 0, paths: [], merged: .ancestor)),
            try entry("/r/.claude/worktrees/a", branch: "refs/heads/worktree-a", uncommitted: 2, lastActivity: activity,
                      comparison: comparison(ahead: 3, behind: 2, files: 30, paths: ["README.md"], merged: nil),
                      overlaps: [WorktreeOverlap(path: "/r/.claude/worktrees/b", paths: ["README.md"])]),
            try entry("/r/.claude/worktrees/c", locked: "agent at work", description: "Unused here", upstreamGone: true,
                      comparison: comparison(ahead: 1, behind: 4, files: 1, paths: ["a.txt"], merged: .content(try hash("c"))),
                      hints: [WorktreeHint(kind: .unlock, command: "git -C '/r/.git' worktree unlock '/r/.claude/worktrees/c'")]),
        ])

        #expect(CLI.worktreesOutput(overview, all: false, within: 25_000) == #"{"base":"origin/main","version":1,"worktrees":["#
            + #"{"ahead":0,"behind":0,"branch":"main","files":0,"lastActivity":"2026-12-02T18:40:00Z","merged":true,"path":"/r","uncommitted":0},"#
            + #"{"ahead":3,"behind":2,"branch":"worktree-a","files":30,"lastActivity":"2026-12-02T18:40:00Z","merged":false,"#
            + #""overlaps":[{"path":"/r/.claude/worktrees/b","paths":["README.md"]}],"path":"/r/.claude/worktrees/a","uncommitted":2},"#
            + #"{"ahead":1,"behind":4,"branch":"detached","files":1,"hints":["git -C '/r/.git' worktree unlock '/r/.claude/worktrees/c'"],"#
            + #""lastActivity":null,"locked":"agent at work","merged":true,"path":"/r/.claude/worktrees/c","uncommitted":0}]}"#)
    }

    @Test func theFullFormHasEveryFieldWithAnISO8601Time() throws {
        let overview = WorktreeOverview(base: try base(), commonDir: "/r/.git", entries: [
            try entry("/r", branch: "refs/heads/main", main: true),
            try entry("/r/.claude/worktrees/a", branch: "refs/heads/worktree-a", description: "Parse renames", upstreamGone: true,
                      lastActivity: activity,
                      comparison: comparison(ahead: 3, behind: 2, files: 2, paths: ["README.md", "web/app.js"], merged: .content(try hash("c"))),
                      overlaps: [WorktreeOverlap(path: "/r/.claude/worktrees/b", paths: ["README.md"])],
                      hints: [WorktreeHint(kind: .remove, command: "git -C '/r/.git' worktree remove '/r/.claude/worktrees/a'")]),
        ])

        #expect(CLI.worktreesOutput(overview, all: true, within: 25_000) == #"{"base":{"commit":"\#(full("b"))","name":"origin/main","#
            + #""ref":"refs/remotes/origin/main"},"commonDir":"/r/.git","version":1,"worktrees":["#
            + #"{"branch":"refs/heads/main","comparison":null,"description":null,"error":null,"head":"\#(full("d"))","hints":[],"#
            + #""lastActivity":null,"locked":null,"main":true,"overlaps":[],"path":"/r","prunable":false,"uncommitted":0,"upstreamGone":false},"#
            + #"{"branch":"refs/heads/worktree-a","comparison":{"ahead":3,"behind":2,"files":2,"mergeBase":"\#(full("a"))","#
            + #""merged":{"by":"content","commit":"\#(full("c"))"},"paths":["README.md","web/app.js"]},"description":"Parse renames","#
            + #""error":null,"head":"\#(full("d"))","hints":[{"command":"git -C '/r/.git' worktree remove '/r/.claude/worktrees/a'","#
            + #""kind":"remove"}],"lastActivity":"2026-12-02T18:40:00Z","locked":null,"main":false,"#
            + #""overlaps":[{"path":"/r/.claude/worktrees/b","paths":["README.md"]}],"path":"/r/.claude/worktrees/a","prunable":false,"#
            + #""uncommitted":0,"upstreamGone":true}]}"#)
    }

    @Test func withoutABaseTheBaseIsNullAndNoEntryHasAComparison() throws {
        let overview = WorktreeOverview(base: nil, commonDir: "/r/.git", entries: [try entry("/r", branch: "refs/heads/trunk", main: true)])

        #expect(CLI.worktreesOutput(overview, all: false, within: 25_000)
            == #"{"base":null,"version":1,"worktrees":[{"branch":"trunk","lastActivity":null,"path":"/r","uncommitted":0}]}"#)
        #expect(try object(CLI.worktreesOutput(overview, all: true, within: 25_000))["base"] == .null)
    }

    @Test func aPrunableEntryIsMarkedWithItsHintAndNoCount() throws {
        let overview = WorktreeOverview(base: try base(), commonDir: "/r/.git", entries: [
            try entry("/r/.claude/worktrees/p", branch: "refs/heads/worktree-p", prunable: true, uncommitted: nil,
                      hints: [WorktreeHint(kind: .prune, command: "git -C '/r/.git' worktree prune")]),
        ])

        #expect(CLI.worktreesOutput(overview, all: false, within: 25_000) == #"{"base":"origin/main","version":1,"worktrees":["#
            + #"{"branch":"worktree-p","hints":["git -C '/r/.git' worktree prune"],"lastActivity":null,"path":"/r/.claude/worktrees/p","#
            + #""prunable":true,"uncommitted":null}]}"#)
    }

    @Test func anEntryWhoseReadsFailedCarriesGitsMessage() throws {
        let overview = WorktreeOverview(base: try base(), commonDir: "/r/.git", entries: [
            try entry("/r/.claude/worktrees/e", branch: "refs/heads/worktree-e", uncommitted: nil, error: "fatal: not a git repository"),
        ])

        #expect(CLI.worktreesOutput(overview, all: false, within: 25_000) == #"{"base":"origin/main","version":1,"worktrees":["#
            + #"{"branch":"worktree-e","error":"fatal: not a git repository","lastActivity":null,"path":"/r/.claude/worktrees/e","#
            + #""uncommitted":null}]}"#)
    }

    @Test func aLargePathListIsHalvedUntilTheOutputFitsAndKeepsItsTotal() throws {
        let paths = longPaths(1_000)
        let overview = WorktreeOverview(base: nil, commonDir: "/r/.git", entries: [
            try entry("/r/big", branch: "refs/heads/big", comparison: comparison(ahead: 1, behind: 0, files: 1_000, paths: paths, merged: nil)),
        ])

        let output = CLI.worktreesOutput(overview, all: true, within: 25_000)

        #expect(output.utf16.count <= 25_000)
        let printed = try #require(try worktrees(output).first?["comparison"])
        guard case .object(let fields) = printed else { Issue.record("comparison isn't an object"); return }
        #expect(fields["paths"] == .array(paths.prefix(125).map(JSONValue.string)))
        #expect(fields["pathCount"] == .number(1_000))
    }

    @Test func aLargeOverlapListIsHalvedWithTheCountLeftOut() throws {
        let paths = longPaths(1_000)
        let overview = WorktreeOverview(base: nil, commonDir: "/r/.git", entries: [
            try entry("/r/big", branch: "refs/heads/big", overlaps: [WorktreeOverlap(path: "/r/other", paths: paths)]),
        ])

        let output = CLI.worktreesOutput(overview, all: false, within: 25_000)

        #expect(output.utf16.count <= 25_000)
        #expect(try worktrees(output).first?["overlaps"]
            == .array([.object(["path": .string("/r/other"), "paths": .array(paths.prefix(125).map(JSONValue.string)), "more": .number(875)])]))
    }

    @Test func outputsThatFitKeepEveryPathWithoutCounts() throws {
        let overview = WorktreeOverview(base: nil, commonDir: "/r/.git", entries: [
            try entry("/r/a", comparison: comparison(ahead: 1, behind: 0, files: 2, paths: ["a.txt", "b.txt"], merged: nil),
                      overlaps: [WorktreeOverlap(path: "/r/b", paths: ["a.txt", "b.txt"])]),
        ])

        let output = CLI.worktreesOutput(overview, all: true, within: 6_000)

        #expect(!output.contains("pathCount") && !output.contains("more"))
        #expect(output.contains(#""paths":["a.txt","b.txt"]},"description""#))
    }

    @Test func manyWorktreesLeaveOutTheLastOnesAndCountThem() throws {
        let entries = try (0..<300).map { index in try entry("/r/w/" + String(format: "%04d-", index) + String(repeating: "x", count: 190)) }
        let overview = WorktreeOverview(base: nil, commonDir: "/r/.git", entries: entries)

        let output = CLI.worktreesOutput(overview, all: false, within: 25_000)

        #expect(output.utf16.count <= 25_000)
        #expect(try object(output)["omitted"] == .number(207))
        #expect(try worktrees(output).map { $0["path"] ?? .null } == entries.prefix(93).map { .string($0.worktree.root) })
    }

    @Test(arguments: AgentCosts.sizeLimits)
    func everyOutputStaysWithinTheLimit(limit: Int) throws {
        let roots = (0..<12).map { "/r/.claude/worktrees/agent-\($0)" }
        let entries = try roots.map { root in
            try entry(
                root, branch: "refs/heads/" + root.split(separator: "/").last!, lastActivity: activity,
                comparison: comparison(ahead: 4, behind: 1, files: 300, paths: shortPaths(300, in: root), merged: nil),
                overlaps: roots.filter { $0 != root }.map { WorktreeOverlap(path: $0, paths: shortPaths(100, in: "shared")) },
                hints: [WorktreeHint(kind: .remove, command: "git -C '/r/.git' worktree remove '\(root)'")])
        }
        let overview = WorktreeOverview(base: try base(), commonDir: "/r/.git", entries: entries)

        for all in [false, true] {
            let output = CLI.worktreesOutput(overview, all: all, within: limit)
            #expect(output.utf16.count <= limit, "all: \(all)")
            #expect(try !worktrees(output).isEmpty, "all: \(all)")
        }
    }
}

private let activity = 1_796_236_800

private func hash(_ digit: Character) throws -> CommitHash {
    try CommitHash(full(digit))
}

private func full(_ digit: Character) -> String {
    String(repeating: digit, count: 40)
}

private func base() throws -> WorktreeBase {
    WorktreeBase(ref: "refs/remotes/origin/main", name: "origin/main", commit: try hash("b"))
}

private func comparison(ahead: Int, behind: Int, files: Int, paths: [String], merged: WorktreeMerge?) throws -> WorktreeComparison {
    WorktreeComparison(ahead: ahead, behind: behind, mergeBase: try hash("a"), files: files, paths: paths, merged: merged)
}

private func entry(
    _ root: String, branch: String? = nil, main: Bool = false, locked: String? = nil, prunable: Bool = false, uncommitted: Int? = 0,
    description: String? = nil, upstreamGone: Bool = false, lastActivity: Int? = nil, comparison: WorktreeComparison? = nil,
    overlaps: [WorktreeOverlap] = [], hints: [WorktreeHint] = [], error: String? = nil
) throws -> WorktreeEntry {
    WorktreeEntry(
        worktree: Worktree(root: root, isPrunable: prunable, head: try hash("d"), branch: branch, locked: locked), isMain: main,
        uncommitted: uncommitted, description: description, upstreamGone: upstreamGone, lastActivity: lastActivity, comparison: comparison,
        overlaps: overlaps, hints: hints, error: error)
}

private func longPaths(_ count: Int) -> [String] {
    (0..<count).map { String(format: "p%04d/", $0) + String(repeating: "x", count: 94) }
}

private func shortPaths(_ count: Int, in folder: String) -> [String] {
    (0..<count).map { "\(folder)/src/file-\($0).swift" }
}

private func object(_ output: String) throws -> [String: JSONValue] {
    guard case .object(let fields) = try JSONDecoder().decode(JSONValue.self, from: Data(output.utf8)) else {
        throw CLIError("the output isn't a JSON object")
    }
    return fields
}

private func worktrees(_ output: String) throws -> [[String: JSONValue]] {
    guard case .array(let items)? = try object(output)["worktrees"] else { throw CLIError("the output has no worktrees array") }
    return items.map { item in
        guard case .object(let fields) = item else { return [:] }
        return fields
    }
}
