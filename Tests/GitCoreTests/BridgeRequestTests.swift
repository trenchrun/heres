import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

private func invalidField(_ error: any Error) -> String? {
    guard case GitError.invalidRequest(field: let field, reason: _) = error else { return nil }
    return field
}

private func line(kind: String = " ", old: JSONValue = .number(1), new: JSONValue = .number(1), text: JSONValue? = .string("x")) -> JSONValue {
    var object: [String: JSONValue] = ["kind": .string(kind), "old": old, "new": new]
    object["text"] = text
    return .object(object)
}

private let selectionParams: [String: JSONValue] = [
    "commit": .string(hashA), "parent": .string(hashB), "file": .object(["path": .string("a.txt")]), "lines": .array([line()]), "truncated": .bool(false),
]

private let reviewID = "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"

private func codedComment(_ number: Int, file: JSONValue = .string("a.txt")) -> JSONValue {
    .object(["number": .number(Double(number)), "uncommitted": .bool(true), "file": file, "text": .string("Comment \(number).")])
}

private func codedReview(_ count: Int) -> JSONValue {
    .object(["id": .string(reviewID), "comments": .array((1...count).map { codedComment($0) })])
}

private func review(_ count: Int) throws -> Review {
    try Review(id: UUID(uuidString: reviewID)!, comments: (1...count).map { number in
        try ReviewComment(
            number: number, anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("a.txt"), lines: nil), diffLines: [],
            text: "Comment \(number).", reply: nil
        )
    }, sent: nil)
}

private func reviewWithLine(_ text: String) -> JSONValue {
    .object(["id": .string(reviewID), "comments": .array([.object([
        "number": .number(1), "uncommitted": .bool(true), "file": .string("a.txt"),
        "lines": .object(["side": .string("new"), "start": .number(1), "end": .number(1)]),
        "diffLines": .array([line(kind: "+", old: .null, new: .number(1), text: .string(text))]), "text": .string("x"),
    ])])])
}

@Suite struct BridgeRequestTests {
    @Test func repoInfoDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "repoInfo", params: [:]) == .repoInfo)
    }

    @Test func refsDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "refs", params: [:]) == .git(.refs))
    }

    @Test func logDecodesEachScope() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all"]) == .git(.log(.all(heads: []))))
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "head"]) == .git(.log(.head)))
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "refs/remotes/origin/main"])
            == .git(.log(.ref(RefName("refs/remotes/origin/main")))))
    }

    @Test func logDecodesARangeWithAndWithoutAHead() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "range", "base": hashA, "head": hashB])
            == .git(.log(.range(base: CommitHash(hashA), head: CommitHash(hashB)))))
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "range", "base": hashA]) == .git(.log(.range(base: CommitHash(hashA), head: nil))))
    }

    @Test func logReadsANullRangeHeadAsHEAD() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "range", "base": hashA, "head": NSNull()])
            == .git(.log(.range(base: CommitHash(hashA), head: nil))))
    }

    @Test func logReadsBaseAndHeadOnlyForARange() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all", "base": "HEAD", "head": 42]) == .git(.log(.all(heads: []))))
    }

    @Test func logOfAllDecodesItsHeads() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all", "heads": [hashA, hashB]])
            == .git(.log(.all(heads: [CommitHash(hashA), CommitHash(hashB)]))))
    }

    @Test func logOfAllReadsNullHeadsAsNone() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all", "heads": NSNull()]) == .git(.log(.all(heads: []))))
    }

    @Test func logOfAllTakesUpTo1000Heads() throws {
        #expect(BridgeRequest.logHeadsLimit == 1_000)
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all", "heads": Array(repeating: hashA, count: 1_000)])
            == .git(.log(.all(heads: Array(repeating: CommitHash(hashA), count: 1_000)))))
    }

    @Test func logReadsHeadsOnlyForAll() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "head", "heads": "x"]) == .git(.log(.head)))
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "refs/heads/main", "heads": 7]) == .git(.log(.ref(RefName("refs/heads/main")))))
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "range", "base": hashA, "heads": ["HEAD"]])
            == .git(.log(.range(base: CommitHash(hashA), head: nil))))
    }

    @Test func commitDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "commit", params: ["hash": hashA]) == .git(.commit(CommitHash(hashA))))
    }

    @Test func changesDecodeAParentHashOrTheEmptyTree() throws {
        #expect(try BridgeRequest.decode(kind: "changes", params: ["hash": hashA, "parent": hashB])
            == .git(.changes(CommitHash(hashA), .commit(CommitHash(hashB)))))
        #expect(try BridgeRequest.decode(kind: "changes", params: ["hash": hashA, "parent": "empty"])
            == .git(.changes(CommitHash(hashA), .emptyTree)))
    }

    @Test func fileDiffDecodesWithAndWithoutAnOldPath() throws {
        #expect(try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": hashB, "path": "src/b.txt", "oldPath": "src/a.txt"])
            == .git(.fileDiff(commit: CommitHash(hashA), parent: .commit(CommitHash(hashB)), path: RepoPath("src/b.txt"), oldPath: RepoPath("src/a.txt"))))
        #expect(try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": "empty", "path": "README.md"])
            == .git(.fileDiff(commit: CommitHash(hashA), parent: .emptyTree, path: RepoPath("README.md"), oldPath: nil)))
    }

    @Test func uncommittedDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "uncommitted", params: [:]) == .git(.uncommitted(base: nil)))
    }

    @Test func uncommittedDecodesABase() throws {
        #expect(try BridgeRequest.decode(kind: "uncommitted", params: ["base": hashA]) == .git(.uncommitted(base: CommitHash(hashA))))
    }

    @Test func uncommittedReadsANullBaseAsNone() throws {
        #expect(try BridgeRequest.decode(kind: "uncommitted", params: ["base": NSNull()]) == .git(.uncommitted(base: nil)))
    }

    @Test func uncommittedDiffDecodesAParentHashOrTheEmptyTreeWithAndWithoutAnOldPath() throws {
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": hashA, "path": "src/b.txt", "oldPath": "src/a.txt"])
            == .git(.uncommittedDiff(parent: .commit(CommitHash(hashA)), path: RepoPath("src/b.txt"), oldPath: RepoPath("src/a.txt"))))
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": "empty", "path": "README.md"])
            == .git(.uncommittedDiff(parent: .emptyTree, path: RepoPath("README.md"), oldPath: nil)))
    }

    @Test func uncommittedDiffReadsANullOldPathAsAbsent() throws {
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": hashA, "path": "a.txt", "oldPath": NSNull()])
            == .git(.uncommittedDiff(parent: .commit(CommitHash(hashA)), path: RepoPath("a.txt"), oldPath: nil)))
    }

    @Test func untrackedDiffDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "untrackedDiff", params: ["path": "notes/todo.txt"]) == .git(.untrackedDiff(RepoPath("notes/todo.txt"))))
    }

    @Test func blobsDecode() throws {
        #expect(try BridgeRequest.decode(kind: "blobs", params: ["ids": [hashA, hashB]]) == .git(.blobs([CommitHash(hashA), CommitHash(hashB)])))
    }

    @Test func aheadBehindDecodesAFullRef() throws {
        #expect(try BridgeRequest.decode(kind: "aheadBehind", params: ["upstream": "refs/remotes/origin/main"])
            == .git(.aheadBehind(RefName("refs/remotes/origin/main"))))
    }

    @Test func fetchAndPullDecodeToTheirActions() throws {
        #expect(try BridgeRequest.decode(kind: "fetch", params: [:]) == .action(.fetch))
        #expect(try BridgeRequest.decode(kind: "pull", params: [:]) == .action(.pull))
    }

    @Test func downloadDecodesAParentHashOrTheEmptyTree() throws {
        #expect(try BridgeRequest.decode(kind: "download", params: ["hash": hashA, "parent": hashB])
            == .action(.download(CommitHash(hashA), .commit(CommitHash(hashB)))))
        #expect(try BridgeRequest.decode(kind: "download", params: ["hash": hashA, "parent": "empty"])
            == .action(.download(CommitHash(hashA), .emptyTree)))
    }

    @Test func prefsDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "prefs", params: [:]) == .prefs)
    }

    @Test func setPrefsDecodesItsObjects() throws {
        let request = try BridgeRequest.decode(kind: "setPrefs", params: [
            "global": ["diffLayout": "split"], "repo": ["splits": ["log": 0.5, "top": 0.25], "pinned": true, "scope": NSNull()],
        ])

        #expect(request == .setPrefs(
            global: ["diffLayout": .string("split")], window: nil,
            repo: ["splits": .object(["log": .number(0.5), "top": .number(0.25)]), "pinned": .bool(true), "scope": .null]
        ))
    }

    @Test func setPrefsDecodesWithoutEitherObject() throws {
        #expect(try BridgeRequest.decode(kind: "setPrefs", params: ["repo": ["scope": "all"]])
            == .setPrefs(global: nil, window: nil, repo: ["scope": .string("all")]))
    }

    @Test func setPrefsDecodesWindow() throws {
        #expect(try BridgeRequest.decode(kind: "setPrefs", params: ["window": ["splits": ["log": 0.5, "top": 0.25]]])
            == .setPrefs(global: nil, window: ["splits": .object(["log": .number(0.5), "top": .number(0.25)])], repo: nil))
    }

    @Test func showWorktreeDecodesAnAbsolutePath() throws {
        #expect(try BridgeRequest.decode(kind: "showWorktree", params: ["path": "/work/repo/.claude/worktrees/a"])
            == .showWorktree(path: "/work/repo/.claude/worktrees/a"))
    }

    @Test func copyTextDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "copyText", params: ["text": hashA]) == .copyText(hashA))
    }

    @Test func takeNavigationDecodesIgnoringItsParams() throws {
        #expect(try BridgeRequest.decode(kind: "takeNavigation", params: [:]) == .takeNavigation)
        #expect(try BridgeRequest.decode(kind: "takeNavigation", params: ["commit": hashA]) == .takeNavigation)
    }

    @Test func setSelectionDecodesTheReport() throws {
        let request = try BridgeRequest.decode(kind: "setSelection", params: [
            "commit": hashA, "parent": "empty", "file": ["path": "src/b.txt", "oldPath": "src/a.txt"],
            "lines": [["kind": "-", "old": 4, "new": NSNull(), "text": "old"], ["kind": "+", "old": NSNull(), "new": 4, "text": "new"]],
            "truncated": true,
        ])

        guard case .setSelection(let report) = request else {
            Issue.record("expected setSelection, got \(request)")
            return
        }
        #expect(report.commit == (try CommitHash(hashA)))
        #expect(report.parent == .emptyTree)
        #expect(report.file?.path == (try RepoPath("src/b.txt")))
        #expect(report.file?.oldPath == (try RepoPath("src/a.txt")))
        #expect(report.lines.map(\.kind) == [.removed, .added])
        #expect(report.lines.map(\.old) == [4, nil])
        #expect(report.lines.map(\.new) == [nil, 4])
        #expect(report.lines.map(\.text) == ["old", "new"])
        #expect(report.truncated)
    }

    @Test func setSelectionDecodesWithoutACommit() throws {
        guard case .setSelection(let report) = try BridgeRequest.decode(kind: "setSelection", params: [
            "commit": NSNull(), "parent": NSNull(), "file": NSNull(), "lines": [], "truncated": false,
        ]) else {
            Issue.record("expected setSelection")
            return
        }
        #expect(report.commit == nil && report.parent == nil && report.file == nil && report.lines.isEmpty && !report.truncated)
    }

    @Test(arguments: [
        ("commit", JSONValue.string("HEAD"), "commit"),
        ("commit", .string("empty"), "commit"),
        ("parent", .string("HEAD"), "parent"),
        ("file", .string("a.txt"), "file"),
        ("file", .object(["oldPath": .null]), "file.path"),
        ("file", .object(["path": .string("/etc/passwd")]), "file.path"),
        ("file", .object(["path": .string("b.txt"), "oldPath": .string("")]), "file.oldPath"),
        ("lines", .null, "lines"),
        ("lines", .string("x"), "lines"),
        ("lines", .array([.string("x")]), "lines[0]"),
        ("lines", .array([line(), line(kind: "x")]), "lines[1].kind"),
        ("lines", .array([line(old: .number(0))]), "lines[0].old"),
        ("lines", .array([line(old: .string("3"))]), "lines[0].old"),
        ("lines", .array([line(new: .number(1.5))]), "lines[0].new"),
        ("lines", .array([line(new: .number(-2))]), "lines[0].new"),
        ("lines", .array([line(text: nil)]), "lines[0].text"),
        ("truncated", .null, "truncated"),
        ("truncated", .string("no"), "truncated"),
        ("uncommitted", .string("yes"), "uncommitted"),
    ])
    func anInvalidSelectionNamesTheField(key: String, value: JSONValue, field: String) {
        var params = selectionParams
        params[key] = value

        #expect { try BridgeRequest.decode(kind: "setSelection", params: params) } throws: { invalidField($0) == field }
    }

    @Test func setSelectionDecodesTheCurrentNote() throws {
        var params = selectionParams
        params["note"] = .object(["number": .number(2), "count": .number(5), "text": .string("Replaced below.")])

        guard case .setSelection(let report) = try BridgeRequest.decode(kind: "setSelection", params: params) else {
            Issue.record("expected setSelection")
            return
        }
        #expect(report.note?.number == 2)
        #expect(report.note?.count == 5)
        #expect(report.note?.text == "Replaced below.")
    }

    @Test func setSelectionWithAnInvalidNoteNamesItsField() {
        var params = selectionParams
        params["note"] = .object(["number": .number(0), "count": .number(5), "text": .string("Replaced below.")])

        #expect { try BridgeRequest.decode(kind: "setSelection", params: params) } throws: { invalidField($0) == "note.number" }
    }

    @Test func setSelectionTakes400Lines() throws {
        var params = selectionParams
        params["lines"] = .array(Array(repeating: line(), count: 400))

        guard case .setSelection(let report) = try BridgeRequest.decode(kind: "setSelection", params: params) else {
            Issue.record("expected setSelection")
            return
        }
        #expect(report.lines.count == 400)
    }

    @Test func setSelectionWith401LinesNamesTheLines() {
        var params = selectionParams
        params["lines"] = .array(Array(repeating: line(), count: 401))

        #expect { try BridgeRequest.decode(kind: "setSelection", params: params) } throws: { invalidField($0) == "lines" }
    }

    @Test func setSelectionOver256KBIsRejected() {
        var params = selectionParams
        params["lines"] = .array([line(text: .string(String(repeating: "x", count: 256 << 10)))])

        #expect { try BridgeRequest.decode(kind: "setSelection", params: params) } throws: { invalidField($0) == "params" }
    }

    @Test func setSelectionJustUnder256KBDecodes() throws {
        var params = selectionParams
        params["lines"] = .array([line(text: .string(String(repeating: "x", count: (256 << 10) - 1024)))])

        #expect(throws: Never.self) { try BridgeRequest.decode(kind: "setSelection", params: params) }
    }

    @Test func sendSelectionDecodesTheReport() throws {
        #expect(try BridgeRequest.decode(kind: "sendSelection", params: selectionParams) == .sendSelection(try SelectionReport(params: selectionParams)))
    }

    @Test func sendSelectionOver256KBIsRejected() {
        var params = selectionParams
        params["lines"] = .array([line(text: .string(String(repeating: "x", count: 256 << 10)))])

        #expect { try BridgeRequest.decode(kind: "sendSelection", params: params) } throws: { invalidField($0) == "params" }
    }

    @Test func setReviewDecodesTheReviewAndTheDraftCount() throws {
        let request = try BridgeRequest.decode(kind: "setReview", params: ["review": codedReview(3), "drafts": .number(2)])

        #expect(request == .setReview(try review(3), unsent: 2))
    }

    @Test(arguments: [["review": JSONValue.null, "drafts": .number(4)], ["drafts": .number(4)]])
    func setReviewReadsANullOrAbsentReviewAsNone(params: [String: JSONValue]) throws {
        #expect(try BridgeRequest.decode(kind: "setReview", params: params) == .setReview(nil, unsent: 4))
    }

    @Test func sendReviewDecodesTheReviewTheSentNumbersAndTheDraftCount() throws {
        let request = try BridgeRequest.decode(kind: "sendReview", params: [
            "review": codedReview(3), "sent": .array([.number(2), .number(3)]), "drafts": .number(0),
        ])

        #expect(request == .sendReview(try review(3), sent: [2, 3], unsent: 0))
    }

    @Test(arguments: ["setReview", "sendReview"])
    func aReviewWithASendIsRejectedAsHeresSetsIt(kind: String) {
        guard case .object(var review) = codedReview(1) else { return }
        review["sent"] = .object(["id": .string(reviewID), "at": .string("2026-12-01T14:03:22Z"), "comments": .array([.number(1)])])

        #expect(throws: GitError.invalidRequest(field: "review.sent", reason: "is set by Heres")) {
            try BridgeRequest.decode(kind: kind, params: ["review": .object(review), "sent": .array([.number(1)]), "drafts": .number(0)])
        }
    }

    @Test(arguments: ["setReview", "sendReview"])
    func anInvalidReviewNamesItsFieldUnderReview(kind: String) {
        let review = JSONValue.object(["id": .string(reviewID), "comments": .array([codedComment(1, file: .null)])])

        #expect(throws: GitError.invalidRequest(field: "review.comments[0].file", reason: "is required for a comment")) {
            try BridgeRequest.decode(kind: kind, params: ["review": review, "sent": .array([.number(1)]), "drafts": .number(0)])
        }
    }

    @Test func sendReviewWithoutAReviewIsRejected() {
        #expect(throws: GitError.invalidRequest(field: "review", reason: "is missing")) {
            try BridgeRequest.decode(kind: "sendReview", params: ["review": .null, "sent": .array([.number(1)]), "drafts": .number(0)])
        }
    }

    @Test(arguments: [
        (JSONValue.array([]), "expected at least one comment number"),
        (.array([.number(1), .number(2), .number(1)]), "repeats comment 1"),
        (.array([.number(2), .number(4)]), "names comment 4, which the review doesn't have"),
        (.array([.number(0)]), "names comment 0, which the review doesn't have"),
        (.array([.string("1")]), "expected an array of comment numbers"),
        (.number(1), "expected an array of comment numbers"),
        (.null, "is missing"),
    ])
    func sendReviewWithSentNumbersThatAreNoneRepeatedOrUnknownNamesTheSent(sent: JSONValue, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "sent", reason: reason)) {
            try BridgeRequest.decode(kind: "sendReview", params: ["review": codedReview(3), "sent": sent, "drafts": .number(0)])
        }
    }

    @Test(arguments: ["setReview", "sendReview"])
    func aNegativeDraftCountIsRejected(kind: String) {
        #expect(throws: GitError.invalidRequest(field: "drafts", reason: "expected 0 or more")) {
            try BridgeRequest.decode(kind: kind, params: ["review": codedReview(1), "sent": .array([.number(1)]), "drafts": .number(-1)])
        }
    }

    @Test(arguments: [JSONValue.null, .number(1.5), .string("2")])
    func aMissingOrNonWholeDraftCountNamesIt(drafts: JSONValue) {
        #expect { try BridgeRequest.decode(kind: "setReview", params: ["review": .null, "drafts": drafts]) } throws: { invalidField($0) == "drafts" }
    }

    @Test(arguments: ["setReview", "sendReview"])
    func aReviewOver4MiBIsRejected(kind: String) {
        let params = ["review": reviewWithLine(String(repeating: "x", count: 4 << 20)), "sent": .array([.number(1)]), "drafts": .number(0)]

        #expect(throws: GitError.invalidRequest(field: "params", reason: "is over 4 MiB once encoded")) {
            try BridgeRequest.decode(kind: kind, params: params)
        }
    }

    @Test func aReviewJustUnder4MiBDecodes() throws {
        let params = ["review": reviewWithLine(String(repeating: "x", count: (4 << 20) - 1024)), "sent": .array([.number(1)]), "drafts": .number(0)]

        #expect(throws: Never.self) { try BridgeRequest.decode(kind: "sendReview", params: params) }
    }

    @Test func takeRepliesDecodesIgnoringItsParams() throws {
        #expect(try BridgeRequest.decode(kind: "takeReplies", params: [:]) == .takeReplies)
        #expect(try BridgeRequest.decode(kind: "takeReplies", params: ["review": .string(reviewID)]) == .takeReplies)
    }

    @Test func agentStatusDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "agentStatus", params: [:]) == .agentStatus)
    }

    @Test func anUnknownKindNamesTheKind() {
        #expect { try BridgeRequest.decode(kind: "push", params: [:]) } throws: { invalidField($0) == "kind" }
    }

    @Test(arguments: [
        ("commit", "hash"), ("log", "scope"), ("changes", "parent"), ("fileDiff", "path"), ("blobs", "ids"), ("copyText", "text"),
        ("aheadBehind", "upstream"), ("download", "hash"), ("download", "parent"), ("uncommittedDiff", "parent"), ("uncommittedDiff", "path"),
        ("untrackedDiff", "path"),
    ])
    func aMissingParamNamesTheField(kind: String, field: String) {
        var params: [String: Any] = [
            "hash": hashA, "scope": "all", "parent": hashB, "path": "README.md", "ids": [hashA], "text": "x", "upstream": "refs/remotes/origin/main",
        ]
        params[field] = nil

        #expect { try BridgeRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test func aWrongTypeNamesTheField() {
        #expect { try BridgeRequest.decode(kind: "commit", params: ["hash": 42]) } throws: { invalidField($0) == "hash" }
    }

    @Test(arguments: ["uncommittedDiff", "untrackedDiff"])
    func aNonStringPathNamesThePath(kind: String) {
        #expect { try BridgeRequest.decode(kind: kind, params: ["parent": hashA, "path": 42]) } throws: { invalidField($0) == "path" }
    }

    @Test func aWrongTypedIdNamesTheIds() {
        #expect { try BridgeRequest.decode(kind: "blobs", params: ["ids": [hashA, 7]]) } throws: { invalidField($0) == "ids" }
    }

    @Test(arguments: [nil, JSONValue.number(7), .string("relative/path"), .string("/work/a\u{0}b")])
    func anInvalidWorktreePathNamesThePath(path: JSONValue?) {
        let params: [String: JSONValue] = path.map { ["path": $0] } ?? [:]

        #expect { try BridgeRequest.decode(kind: "showWorktree", params: params) } throws: { invalidField($0) == "path" }
    }

    @Test func aWrongTypedPrefsObjectNamesTheField() {
        #expect { try BridgeRequest.decode(kind: "setPrefs", params: ["global": "split"]) } throws: { invalidField($0) == "global" }
    }

    @Test(arguments: [
        ("commit", "hash"), ("changes", "parent"), ("blobs", "ids"), ("download", "hash"), ("download", "parent"), ("uncommittedDiff", "parent"),
        ("uncommitted", "base"),
    ])
    func anInvalidHashNamesTheField(kind: String, field: String) {
        var params: [String: Any] = ["hash": hashA, "parent": hashB, "ids": [hashA], "path": "a.txt"]
        params[field] = field == "ids" ? ["HEAD"] : "HEAD"

        #expect { try BridgeRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [JSONValue.string(hashA), .array([.string(hashA), .number(7)]), .array([.string(hashA), .string("HEAD")])])
    func invalidHeadsOfAllNameTheHeads(heads: JSONValue) {
        #expect { try BridgeRequest.decode(kind: "log", params: ["scope": .string("all"), "heads": heads]) } throws: { invalidField($0) == "heads" }
    }

    @Test func moreThan1000HeadsAreRejected() {
        #expect(throws: GitError.invalidRequest(field: "heads", reason: "has more than 1,000 hashes")) {
            try BridgeRequest.decode(kind: "log", params: ["scope": "all", "heads": Array(repeating: hashA, count: 1_001)])
        }
    }

    @Test func aRangeWithoutABaseNamesTheBase() {
        #expect { try BridgeRequest.decode(kind: "log", params: ["scope": "range", "head": hashB]) } throws: { invalidField($0) == "base" }
    }

    @Test(arguments: ["base", "head"])
    func aRangeWithAnInvalidEndNamesIt(field: String) {
        var params: [String: Any] = ["scope": "range", "base": hashA, "head": hashB]
        params[field] = "HEAD"

        #expect { try BridgeRequest.decode(kind: "log", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: ["main", "refs/notes/commits", "--all"])
    func aScopeOutsideTheAllowedRefsNamesTheScope(scope: String) {
        #expect { try BridgeRequest.decode(kind: "log", params: ["scope": scope]) } throws: { invalidField($0) == "scope" }
    }

    @Test(arguments: ["main", "refs/notes/commits", "--all"])
    func anUpstreamOutsideTheAllowedRefsNamesTheUpstream(upstream: String) {
        #expect { try BridgeRequest.decode(kind: "aheadBehind", params: ["upstream": upstream]) } throws: { invalidField($0) == "upstream" }
    }

    @Test func anAbsoluteOldPathNamesTheOldPath() {
        #expect {
            try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": hashB, "path": "a.txt", "oldPath": "/etc/passwd"])
        } throws: { invalidField($0) == "oldPath" }
    }

    @Test(arguments: [
        ("uncommittedDiff", "path", "a/../b.txt"), ("uncommittedDiff", "oldPath", "../a.txt"), ("untrackedDiff", "path", "notes/../../x"),
    ])
    func aPathWithADotDotComponentNamesTheField(kind: String, field: String, raw: String) {
        var params: [String: Any] = ["parent": hashA, "path": "b.txt"]
        params[field] = raw

        #expect { try BridgeRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test func setPrefsOver64KBIsRejected() {
        let large = String(repeating: "x", count: 64 << 10)

        #expect { try BridgeRequest.decode(kind: "setPrefs", params: ["global": ["note": large]]) } throws: { invalidField($0) == "params" }
    }

    @Test func setPrefsJustUnder64KBDecodes() throws {
        // {"global":{"note":"…"}} adds 22 bytes around the string
        let note = String(repeating: "x", count: (64 << 10) - 22)

        #expect(try BridgeRequest.decode(kind: "setPrefs", params: ["global": ["note": note]])
            == .setPrefs(global: ["note": .string(note)], window: nil, repo: nil))
    }
}
