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

@Suite struct BridgeRequestTests {
    @Test func repoInfoDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "repoInfo", params: [:]) == .repoInfo)
    }

    @Test func refsDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "refs", params: [:]) == .git(.refs))
    }

    @Test func logDecodesEachScope() throws {
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all"]) == .git(.log(.all)))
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
        #expect(try BridgeRequest.decode(kind: "log", params: ["scope": "all", "base": "HEAD", "head": 42]) == .git(.log(.all)))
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
            global: ["diffLayout": .string("split")],
            repo: ["splits": .object(["log": .number(0.5), "top": .number(0.25)]), "pinned": .bool(true), "scope": .null]
        ))
    }

    @Test func setPrefsDecodesWithoutEitherObject() throws {
        #expect(try BridgeRequest.decode(kind: "setPrefs", params: ["repo": ["scope": "all"]]) == .setPrefs(global: nil, repo: ["scope": .string("all")]))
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

        #expect(try BridgeRequest.decode(kind: "setPrefs", params: ["global": ["note": note]]) == .setPrefs(global: ["note": .string(note)], repo: nil))
    }
}
