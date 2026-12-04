import Foundation
import GitCore

extension CLI {
    /// The overview as `heres worktrees` prints it: compact, or every field with `all`, cut to fit `limit` characters.
    static func worktreesOutput(_ overview: WorktreeOverview, all: Bool, within limit: Int) -> String {
        var top: [String: JSONValue], worktrees: [PrintedWorktree]
        if all {
            guard case .object(var fields) = overview.json, case .array(let items)? = fields.removeValue(forKey: "worktrees"),
                  items.count == overview.entries.count
            else { preconditionFailure("WorktreeOverview.json is an object with an item per entry in worktrees") }
            top = fields
            worktrees = zip(overview.entries, items).map { PrintedWorktree(full: $0, json: $1) }
        } else {
            top = ["base": overview.base.map { .string($0.name) } ?? .null]
            worktrees = overview.entries.map(PrintedWorktree.init(compact:))
        }
        top["version"] = .number(1)
        func output(_ count: Int) -> String {
            encodedJSON(.object(top.merging(["worktrees": .array(worktrees.prefix(count).map(\.json))]) { $1 }))
        }

        var text = output(worktrees.count), length = text.utf16.count
        while length > limit, let (index, list) = longestList(in: worktrees) {
            length -= worktrees[index].halve(list)
            if length <= limit {
                text = output(worktrees.count)
                length = text.utf16.count
            }
        }
        guard length > limit else { return text }

        // the empty list's brackets hold the kept worktrees, with a comma between each two
        let lengths = worktrees.map { encodedJSON($0.json).utf16.count }
        var kept = worktrees.count, listed = lengths.reduce(0, +) + max(kept - 1, 0)
        while kept > 0, output(0).utf16.count + listed > limit {
            kept -= 1
            listed -= lengths[kept] + (kept > 0 ? 1 : 0)
            top["omitted"] = .number(Double(worktrees.count - kept))
        }
        return output(kept)
    }

    private static func longestList(in worktrees: [PrintedWorktree]) -> (Int, PrintedWorktree.List)? {
        var longest: (index: Int, list: PrintedWorktree.List, kept: Int)?
        for (index, worktree) in worktrees.enumerated() {
            for (list, kept) in worktree.lists where kept > (longest?.kept ?? 1) {
                longest = (index, list, kept)
            }
        }
        return longest.map { ($0.index, $0.list) }
    }
}

/// One worktree of `heres worktrees`' output, with its path lists kept apart for cutting.
private struct PrintedWorktree {
    enum List { case comparison, overlap(Int) }

    var fields: [String: JSONValue]
    /// The full form's comparison, without its paths.
    var comparison: [String: JSONValue]?
    var paths = PathList([])
    var overlaps: [(path: String, paths: PathList)]

    init(compact entry: WorktreeEntry) {
        let worktree = entry.worktree
        fields = [
            "path": .string(worktree.root),
            "branch": .string(worktree.branch.map { $0.hasPrefix("refs/heads/") ? String($0.dropFirst("refs/heads/".count)) : $0 } ?? "detached"),
            "uncommitted": entry.uncommitted.map { .number(Double($0)) } ?? .null, "lastActivity": time(entry.lastActivity),
        ]
        if let comparison = entry.comparison {
            fields["ahead"] = .number(Double(comparison.ahead))
            fields["behind"] = .number(Double(comparison.behind))
            fields["files"] = .number(Double(comparison.files))
            fields["merged"] = .bool(comparison.merged != nil)
        }
        if let locked = worktree.locked { fields["locked"] = .string(locked) }
        if worktree.isPrunable { fields["prunable"] = .bool(true) }
        if !entry.hints.isEmpty { fields["hints"] = .array(entry.hints.map { .string($0.command) }) }
        if let error = entry.error { fields["error"] = .string(error) }
        overlaps = entry.overlaps.map { ($0.path, PathList($0.paths)) }
    }

    init(full entry: WorktreeEntry, json: JSONValue) {
        guard case .object(var fields) = json else { preconditionFailure("a WorktreeEntry's JSON is an object") }
        fields["lastActivity"] = time(entry.lastActivity)
        if case .object(var comparison)? = fields["comparison"], let compared = entry.comparison {
            comparison["paths"] = nil
            self.comparison = comparison
            paths = PathList(compared.paths)
        }
        self.fields = fields
        overlaps = entry.overlaps.map { ($0.path, PathList($0.paths)) }
    }

    /// Every path list, with how many of its paths are kept.
    var lists: [(List, Int)] {
        (comparison == nil ? [] : [(.comparison, paths.kept)]) + overlaps.indices.map { (.overlap($0), overlaps[$0].paths.kept) }
    }

    var json: JSONValue {
        var fields = self.fields
        if var comparison {
            comparison["paths"] = paths.json
            if let count = count(of: .comparison) { comparison[count.key] = .number(Double(count.value)) }
            fields["comparison"] = .object(comparison)
        }
        if !overlaps.isEmpty {
            fields["overlaps"] = .array(overlaps.indices.map { index in
                var overlap: [String: JSONValue] = ["path": .string(overlaps[index].path), "paths": overlaps[index].paths.json]
                if let count = count(of: .overlap(index)) { overlap[count.key] = .number(Double(count.value)) }
                return .object(overlap)
            })
        }
        return .object(fields)
    }

    /// Halves a list, keeping one path at least, and returns how many characters that saves.
    mutating func halve(_ list: List) -> Int {
        let countBefore = countLength(list)
        let dropped = switch list {
        case .comparison: paths.halve()
        case .overlap(let index): overlaps[index].paths.halve()
        }
        return dropped + countBefore - countLength(list)
    }

    private func count(of list: List) -> (key: String, value: Int)? {
        switch list {
        case .comparison: paths.isCut ? ("pathCount", paths.all.count) : nil
        case .overlap(let index): overlaps[index].paths.isCut ? ("more", overlaps[index].paths.all.count - overlaps[index].paths.kept) : nil
        }
    }

    private func countLength(_ list: List) -> Int {
        // either key sorts before `paths`, so a comma follows it in its object, in place of the braces it is encoded in alone
        count(of: list).map { encodedJSON(.object([$0.key: .number(Double($0.value))])).utf16.count - 1 } ?? 0
    }
}

/// Paths of which the first `kept` are printed.
private struct PathList {
    let all: [String]
    private(set) var kept: Int

    init(_ paths: [String]) {
        all = paths
        kept = paths.count
    }

    var isCut: Bool { kept < all.count }
    var json: JSONValue { .array(all.prefix(kept).map(JSONValue.string)) }

    /// Keeps the first half, one path at least, and returns how many characters the dropped paths took.
    mutating func halve() -> Int {
        let half = max(kept / 2, 1)
        defer { kept = half }
        // each dropped path took a comma before it; alone, they are encoded with one comma fewer and two brackets
        return encodedJSON(.array(all[half..<kept].map(JSONValue.string))).utf16.count - 1
    }
}

private func time(_ seconds: Int?) -> JSONValue {
    seconds.map { .string(Date(timeIntervalSince1970: TimeInterval($0)).formatted(.iso8601)) } ?? .null
}

private func encodedJSON(_ value: JSONValue) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    do {
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    } catch {
        preconditionFailure("A JSONValue of finite numbers always encodes: \(error)")
    }
}
