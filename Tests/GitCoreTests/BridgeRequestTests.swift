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

private func strings(_ items: [String] = []) -> JSONValue {
    .array(items.map(JSONValue.string))
}

private func previewFrame(
    side: String = "after", url: String = "heres-site://w0.r/", x: Double = 0, y: Double = 0, width: Double = 300, height: Double = 200,
    visible: Bool = true, extra: [String: JSONValue] = [:]
) -> JSONValue {
    let frame: [String: JSONValue] = [
        "side": .string(side), "url": .string(url), "x": .number(x), "y": .number(y), "width": .number(width), "height": .number(height),
        "visible": .bool(visible),
    ]
    return .object(frame.merging(extra) { $1 })
}

private func screenshotRect(x: Double = 0, y: Double = 0, width: Double = 1, height: Double = 1, extra: [String: JSONValue] = [:]) -> JSONValue {
    .object(["x": .number(x), "y": .number(y), "width": .number(width), "height": .number(height)].merging(extra) { $1 })
}

private func pin(key: JSONValue = .number(1), number: JSONValue = .number(1), extra: [String: JSONValue] = [:]) -> JSONValue {
    .object(["key": key, "number": number, "current": .bool(false)].merging(extra) { $1 })
}

private func pinElement(path: String = "main > h1", html: String = "<h1>") -> JSONValue {
    .object(["path": .string(path), "html": .string(html)])
}

private let cloudSession = "session_01AbCdEfGhIjKlMnOpQrStUv"
private let reviewID = "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"

private func codedComment(_ number: Int, file: JSONValue = .string("a.txt")) -> JSONValue {
    .object(["number": .number(Double(number)), "uncommitted": .bool(true), "file": file, "text": .string("Comment \(number).")])
}

private func renderedComment(path: String = "main > h1") -> JSONValue {
    .object([
        "number": .number(1), "uncommitted": .bool(true), "file": .string("index.html"), "quote": .string("Care for every paw"), "side": .string("new"),
        "page": .string("/"), "element": .object(["path": .string(path), "html": .string("<h1>")]), "screenshot": .string("/tmp/heres/screenshots/a.png"),
        "text": .string("Make this friendlier."),
    ])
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

private func menuItem(id: String = "a", title: String = "A", extra: [String: JSONValue] = [:]) -> JSONValue {
    .object(["id": .string(id), "title": .string(title)].merging(extra) { $1 })
}

private func menuParams(items: JSONValue = .array([menuItem()])) -> [String: JSONValue] {
    ["items": items, "x": .number(1), "y": .number(1)]
}

private func worktreeItem(_ path: String, head: JSONValue = .null) -> JSONValue {
    .object(["path": .string(path), "head": head])
}

private func branchItem(_ name: String, tip: String = hashA) -> JSONValue {
    .object(["name": .string(name), "tip": .string(tip)])
}

private let branchTarget: JSONValue = .object(["branch": .string("refs/heads/feature"), "tip": .string(hashB)])

private func switchParams(
    head: JSONValue = .object(["branch": .string("refs/heads/main"), "commit": .string(hashA)]), target: JSONValue = branchTarget,
    pull: Bool = false, extra: [String: JSONValue] = [:]
) -> [String: JSONValue] {
    ["head": head, "target": target, "pull": .bool(pull), "agentSession": .bool(false)].merging(extra) { $1 }
}

private let undoID = "0A1B2C3D-4E5F-4061-8293-A4B5C6D7E8F9"

private func getBackParams(extra: [String: JSONValue] = [:]) -> [String: JSONValue] {
    [
        "head": .object(["branch": .string("refs/heads/main"), "commit": .string(hashA)]), "source": .string(hashB), "label": .string("“Draft intro”"),
        "agentSession": .bool(false),
    ].merging(extra) { $1 }
}

private func saveCopyParams(name: String = "site-bbbbbbb.zip", extra: [String: JSONValue] = [:]) -> [String: JSONValue] {
    ["commit": .string(hashB), "name": .string(name)].merging(extra) { $1 }
}

private let noteSetID = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
private let otherSetID = "0E3B5D4A-1C2F-4E6B-9A8D-7F1E2D3C4B5A"

private func noteImageParams(name: String) -> [String: JSONValue] {
    ["commit": .string(hashA), "set": .string(noteSetID), "name": .string(name)]
}

@Suite struct BridgeRequestTests {
    @Test func repoInfoDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "repoInfo", params: [:]) == .repoInfo)
    }

    @Test func refsDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "refs", params: [:]) == .git(.refs))
    }

    @Test func versionsDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "versions", params: [:]) == .git(.versions))
    }

    @Test func versionsRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "versions", params: ["folder": .string("/a")]) } throws: { invalidField($0) == "folder" }
    }

    @Test(arguments: [0, 1_700_000_000])
    func commitRepliesDecodeWithACodeAndATime(since: Int) throws {
        #expect(try BridgeRequest.decode(kind: "commitReplies", params: ["code": "1f3a", "since": since])
            == .git(.commitReplies(code: ReviewCode("1f3a"), since: since)))
    }

    @Test(arguments: [
        ([:], "code"), (["code": .string("1F3A"), "since": .number(0)], "code"), (["code": .string("1f3a0"), "since": .number(0)], "code"),
        (["code": .number(1234), "since": .number(0)], "code"), (["code": .string("1f3a")], "since"),
        (["code": .string("1f3a"), "since": .number(-1)], "since"), (["code": .string("1f3a"), "since": .number(1.5)], "since"),
        (["code": .string("1f3a"), "since": .string("yesterday")], "since"),
        (["code": .string("1f3a"), "since": .number(0), "ref": .string("refs/heads/main")], "ref"),
    ] as [([String: JSONValue], String)])
    func commitRepliesRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "commitReplies", params: params) } throws: { invalidField($0) == field }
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
            == .git(.fileDiff(
                commit: CommitHash(hashA), parent: .commit(CommitHash(hashB)), path: RepoPath("src/b.txt"), oldPath: RepoPath("src/a.txt"), context: .hunks
            )))
        #expect(try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": "empty", "path": "README.md"])
            == .git(.fileDiff(commit: CommitHash(hashA), parent: .emptyTree, path: RepoPath("README.md"), oldPath: nil, context: .hunks)))
    }

    @Test(arguments: [(true, DiffContext.wholeFile), (false, .hunks)])
    func fileDiffDecodesFullAsTheContext(full: Bool, context: DiffContext) throws {
        #expect(try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": hashB, "path": "a.md", "full": full])
            == .git(.fileDiff(commit: CommitHash(hashA), parent: .commit(CommitHash(hashB)), path: RepoPath("a.md"), oldPath: nil, context: context)))
    }

    @Test(arguments: ["fileDiff", "uncommittedDiff"])
    func aFullThatIsntABooleanIsRefused(kind: String) {
        #expect(throws: GitError.invalidRequest(field: "full", reason: "expected a boolean")) {
            try BridgeRequest.decode(kind: kind, params: ["hash": hashA, "parent": hashB, "path": "a.md", "full": "yes"])
        }
    }

    @Test func contentDecodesAtACommitOrInTheWorkingTree() throws {
        #expect(try BridgeRequest.decode(kind: "content", params: ["hash": hashA, "path": "images/cover.png"])
            == .git(.content(at: CommitHash(hashA), path: RepoPath("images/cover.png"))))
        #expect(try BridgeRequest.decode(kind: "content", params: ["path": "images/cover.png"]) == .git(.content(at: nil, path: RepoPath("images/cover.png"))))
    }

    @Test(arguments: [
        (["hash": JSONValue.string("HEAD"), "path": .string("a.png")], "hash"),
        (["hash": .number(1), "path": .string("a.png")], "hash"),
        (["hash": .string(hashA)], "path"),
        (["path": .string("/etc/passwd")], "path"),
        (["path": .string("../a.png")], "path"),
    ])
    func anInvalidContentRequestNamesTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "content", params: params) } throws: { invalidField($0) == field }
    }

    @Test func pdfDecodesAtACommitOrInTheWorkingTree() throws {
        #expect(try BridgeRequest.decode(kind: "pdf", params: ["hash": hashA, "path": "docs/a.pdf"])
            == .pdf(at: CommitHash(hashA), path: RepoPath("docs/a.pdf")))
        #expect(try BridgeRequest.decode(kind: "pdf", params: ["path": "docs/a.pdf"]) == .pdf(at: nil, path: RepoPath("docs/a.pdf")))
    }

    @Test func pdfPageDecodesAtACommitOrInTheWorkingTreeFromTheFirstToTheLastPageAndWidth() throws {
        #expect(try BridgeRequest.decode(kind: "pdfPage", params: ["hash": hashA, "path": "a.pdf", "page": 1, "width": 100])
            == .pdfPage(at: CommitHash(hashA), path: RepoPath("a.pdf"), page: 1, width: 100))
        #expect(try BridgeRequest.decode(kind: "pdfPage", params: ["path": "a.pdf", "page": 500, "width": 2_400])
            == .pdfPage(at: nil, path: RepoPath("a.pdf"), page: 500, width: 2_400))
    }

    @Test(arguments: [
        (["path": JSONValue.string("a.pdf"), "page": .number(1)], "page"), (["hash": .string("HEAD"), "path": .string("a.pdf")], "hash"),
        ([:], "path"), (["path": .string("../a.pdf")], "path"),
    ] as [([String: JSONValue], String)])
    func pdfRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "pdf", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        (["scale": JSONValue.number(2)], "scale"), (["page": .number(0)], "page"), (["page": .number(501)], "page"), (["page": .number(1.5)], "page"),
        (["page": .string("1")], "page"), (["width": .number(99)], "width"), (["width": .number(2_401)], "width"), (["width": .number(600.5)], "width"),
        (["hash": .string("main")], "hash"),
    ] as [([String: JSONValue], String)])
    func pdfPageRefusalsNameTheField(changes: [String: JSONValue], field: String) {
        let params = ["path": JSONValue.string("a.pdf"), "page": .number(2), "width": .number(600)].merging(changes) { $1 }

        #expect { try BridgeRequest.decode(kind: "pdfPage", params: params) } throws: { invalidField($0) == field }
    }

    @Test func pdfPageRefusalsNameTheMissingPageAndWidth() {
        #expect { try BridgeRequest.decode(kind: "pdfPage", params: ["path": "a.pdf", "width": 600]) } throws: { invalidField($0) == "page" }
        #expect { try BridgeRequest.decode(kind: "pdfPage", params: ["path": "a.pdf", "page": 1]) } throws: { invalidField($0) == "width" }
    }

    @Test func filePreviewDecodesAtACommitOrInTheWorkingTree() throws {
        #expect(try BridgeRequest.decode(kind: "filePreview", params: ["hash": hashA, "path": "art/a.psd"])
            == .filePreview(at: CommitHash(hashA), path: RepoPath("art/a.psd")))
        #expect(try BridgeRequest.decode(kind: "filePreview", params: ["path": "art/a.psd"]) == .filePreview(at: nil, path: RepoPath("art/a.psd")))
    }

    @Test(arguments: [
        (["path": JSONValue.string("a.psd"), "side": .number(600)], "side"), (["hash": .string("HEAD"), "path": .string("a.psd")], "hash"),
        ([:], "path"), (["path": .string("../a.psd")], "path"),
    ] as [([String: JSONValue], String)])
    func filePreviewRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "filePreview", params: params) } throws: { invalidField($0) == field }
    }

    @Test func openQuickLookDecodesBothSidesOrOne() throws {
        let old = JSONValue.object(["hash": .string(hashA), "path": .string("art/old.psd")])
        let new = JSONValue.object(["hash": .string(hashB), "path": .string("art/new.psd")])
        let oldSource = PreviewSource(commit: try CommitHash(hashA), path: try RepoPath("art/old.psd"))
        let newSource = PreviewSource(commit: try CommitHash(hashB), path: try RepoPath("art/new.psd"))

        #expect(try BridgeRequest.decode(kind: "openQuickLook", params: ["old": old, "new": new]) == .openQuickLook(old: oldSource, new: newSource))
        #expect(try BridgeRequest.decode(kind: "openQuickLook", params: ["old": old, "new": .null]) == .openQuickLook(old: oldSource, new: nil))
        #expect(try BridgeRequest.decode(kind: "openQuickLook", params: ["old": .null, "new": new]) == .openQuickLook(old: nil, new: newSource))
    }

    @Test func openQuickLookReadsANewSideWithoutAHashAsTheWorkingFile() throws {
        let working = PreviewSource(commit: nil, path: try RepoPath("a.mov"))

        for new in [["path": JSONValue.string("a.mov")], ["hash": .null, "path": .string("a.mov")]] {
            #expect(try BridgeRequest.decode(kind: "openQuickLook", params: ["old": .null, "new": .object(new)]) == .openQuickLook(old: nil, new: working))
        }
    }

    @Test(arguments: [
        ([:], "new"), (["old": .null, "new": .null], "new"), (["old": .object(["path": .string("a.mov")])], "old.hash"),
        (["old": .object(["hash": .null, "path": .string("a.mov")])], "old.hash"), (["old": .string("a.mov")], "old"),
        (["new": .object(["hash": .string("HEAD"), "path": .string("a.mov")])], "new.hash"), (["new": .object([:])], "new.path"),
        (["new": .object(["path": .string("../a.mov")])], "new.path"), (["new": .object(["path": .string("a.mov"), "size": .number(1)])], "new.size"),
        (["new": .object(["path": .string("a.mov")]), "path": .string("a.mov")], "path"),
    ] as [([String: JSONValue], String)])
    func openQuickLookRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "openQuickLook", params: params) } throws: { invalidField($0) == field }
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
            == .git(.uncommittedDiff(parent: .commit(CommitHash(hashA)), path: RepoPath("src/b.txt"), oldPath: RepoPath("src/a.txt"), context: .hunks)))
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": "empty", "path": "README.md"])
            == .git(.uncommittedDiff(parent: .emptyTree, path: RepoPath("README.md"), oldPath: nil, context: .hunks)))
    }

    @Test(arguments: [(true, DiffContext.wholeFile), (false, .hunks)])
    func uncommittedDiffDecodesFullAsTheContext(full: Bool, context: DiffContext) throws {
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": hashA, "path": "a.md", "full": full])
            == .git(.uncommittedDiff(parent: .commit(CommitHash(hashA)), path: RepoPath("a.md"), oldPath: nil, context: context)))
    }

    @Test func uncommittedDiffReadsANullOldPathAsAbsent() throws {
        #expect(try BridgeRequest.decode(kind: "uncommittedDiff", params: ["parent": hashA, "path": "a.txt", "oldPath": NSNull()])
            == .git(.uncommittedDiff(parent: .commit(CommitHash(hashA)), path: RepoPath("a.txt"), oldPath: nil, context: .hunks)))
    }

    @Test func untrackedDiffDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "untrackedDiff", params: ["path": "notes/todo.txt"]) == .git(.untrackedDiff(RepoPath("notes/todo.txt"))))
    }

    @Test func entriesDecodeAtACommit() throws {
        #expect(try BridgeRequest.decode(kind: "entries", params: ["hash": hashA, "paths": ["index.html", "docs/index.html"]])
            == .git(.entries(at: CommitHash(hashA), paths: [RepoPath("index.html"), RepoPath("docs/index.html")])))
    }

    @Test func entriesWithoutAHashDecodeForTheWorkingTree() throws {
        #expect(try BridgeRequest.decode(kind: "entries", params: ["hash": NSNull(), "paths": ["index.html"]])
            == .git(.entries(at: nil, paths: [RepoPath("index.html")])))
    }

    @Test func siteFilesDecodeWithOneToFourFolders() throws {
        let folders = ["app", "src/app", "pages", "src/pages"]

        #expect(try BridgeRequest.decode(kind: "siteFiles", params: ["hash": hashA, "folders": ["app"]])
            == .git(.siteFiles(at: CommitHash(hashA), folders: [RepoPath("app")])))
        #expect(try BridgeRequest.decode(kind: "siteFiles", params: ["hash": hashA, "folders": folders])
            == .git(.siteFiles(at: CommitHash(hashA), folders: try folders.map(RepoPath.init))))
    }

    @Test(arguments: [
        ([:], "hash"), (["hash": .string("HEAD"), "folders": strings(["app"])], "hash"), (["hash": .string(hashA)], "folders"),
        (["hash": .string(hashA), "folders": strings()], "folders"),
        (["hash": .string(hashA), "folders": strings((1...5).map { "p\($0)" })], "folders"),
        (["hash": .string(hashA), "folders": strings(["app", "../app"])], "folders[1]"),
        (["hash": .string(hashA), "folders": strings(["/etc"])], "folders[0]"),
        (["hash": .string(hashA), "folders": strings(["app"]), "paths": strings(["app"])], "paths"),
    ] as [([String: JSONValue], String)])
    func siteFilesRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "siteFiles", params: params) } throws: { invalidField($0) == field }
    }

    @Test func sitePicturesDecode() throws {
        #expect(try BridgeRequest.decode(kind: "sitePictures", params: ["hash": hashA]) == .sitePictures(CommitHash(hashA)))
    }

    @Test(arguments: [([:], "hash"), (["hash": .string("main")], "hash"), (["hash": .string(hashA), "address": .string("/")], "address")]
        as [([String: JSONValue], String)])
    func sitePicturesRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "sitePictures", params: params) } throws: { invalidField($0) == field }
    }

    @Test func takeSitePictureDecodesAVersionAnOriginAndAnAddress() throws {
        let params: [String: JSONValue] = ["hash": .string(hashA), "origin": .string("http://localhost:3000"), "address": .string("/plans?sort=price")]

        #expect(try BridgeRequest.decode(kind: "takeSitePicture", params: params)
            == .takeSitePicture(CommitHash(hashA), origin: ServerOrigin("http://localhost:3000"), address: "/plans?sort=price"))
    }

    @Test func takeSitePictureTakesAnAddressOf4096Characters() throws {
        let address = "/" + String(repeating: "a", count: 4_095)
        let params: [String: JSONValue] = ["hash": .string(hashA), "origin": .string("http://localhost:3000"), "address": .string(address)]

        #expect(try BridgeRequest.decode(kind: "takeSitePicture", params: params)
            == .takeSitePicture(CommitHash(hashA), origin: ServerOrigin("http://localhost:3000"), address: address))
    }

    @Test(arguments: [
        (["hash": .null], "hash"), (["hash": .string("main")], "hash"), (["hash": .string("abc1234")], "hash"), (["origin": .null], "origin"),
        (["origin": .string("https://staging.example.com")], "origin"), (["origin": .string("http://localhost:3000/plans")], "origin"),
        (["origin": .string("heres-site://w1.r")], "origin"), (["address": .null], "address"), (["address": .string("plans")], "address"),
        (["address": .string("/" + String(repeating: "a", count: 4_096))], "address"), (["width": .number(390)], "width"),
    ] as [([String: JSONValue], String)])
    func takeSitePictureRefusalsNameTheField(changes: [String: JSONValue], field: String) {
        let params: [String: JSONValue] = ["hash": .string(hashA), "origin": .string("http://localhost:3000"), "address": .string("/")]

        #expect { try BridgeRequest.decode(kind: "takeSitePicture", params: params.merging(changes) { $1 }) } throws: { invalidField($0) == field }
    }

    @Test func keepSitePictureDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "keepSitePicture", params: ["id": .string("A1")]) == .keepSitePicture(id: "A1"))
    }

    @Test(arguments: [([:], "id"), (["id": .number(1)], "id"), (["id": .string("A1"), "hash": .string(hashA)], "hash")] as [([String: JSONValue], String)])
    func keepSitePictureRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "keepSitePicture", params: params) } throws: { invalidField($0) == field }
    }

    @Test func mentionsDecodeAtACommitUnderAFolder() throws {
        #expect(try BridgeRequest.decode(kind: "mentions", params: ["hash": hashA, "root": "docs", "names": ["styles.css", "logo.png"]])
            == .git(.mentions(at: CommitHash(hashA), root: RepoPath("docs"), names: ["styles.css", "logo.png"])))
    }

    @Test func mentionsWithoutAHashOrAFolderDecodeForTheWorkingTreesTopLevel() throws {
        #expect(try BridgeRequest.decode(kind: "mentions", params: ["root": NSNull(), "names": ["styles.css"]])
            == .git(.mentions(at: nil, root: nil, names: ["styles.css"])))
    }

    @Test func entriesTakeEightPathsAndMentionsAHundredNamesOf255Bytes() throws {
        let paths = (1...8).map { "p\($0).html" }, names = (0..<100).map { "x\($0 / 10)\($0 % 10)" + String(repeating: "é", count: 126) }

        #expect(try BridgeRequest.decode(kind: "entries", params: ["paths": paths]) == .git(.entries(at: nil, paths: try paths.map(RepoPath.init))))
        #expect(try BridgeRequest.decode(kind: "mentions", params: ["names": names]) == .git(.mentions(at: nil, root: nil, names: names)))
    }

    @Test(arguments: [
        ([:], "paths"), (["paths": .string("index.html")], "paths"), (["paths": strings()], "paths"),
        (["paths": strings((1...9).map { "p\($0)" })], "paths"), (["paths": .array([.number(7)])], "paths[0]"),
        (["paths": strings(["index.html", "../x.html"])], "paths[1]"), (["paths": strings(["/etc/passwd"])], "paths[0]"),
        (["paths": strings(["a"]), "hash": .string("HEAD")], "hash"), (["paths": strings(["a"]), "root": .string("docs")], "root"),
    ] as [([String: JSONValue], String)])
    func entriesRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "entries", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        ([:], "names"), (["names": .string("a.css")], "names"), (["names": strings()], "names"),
        (["names": strings((1...101).map { "n\($0)" })], "names"), (["names": .array([.number(7)])], "names[0]"),
        (["names": strings(["a.css", ""])], "names[1]"), (["names": strings([String(repeating: "é", count: 128)])], "names[0]"),
        (["names": strings(["a\u{0}b"])], "names[0]"), (["names": strings(["a\nb"])], "names[0]"), (["names": strings(["css/a.css"])], "names[0]"),
        (["names": strings(["a"]), "root": .string("../docs")], "root"), (["names": strings(["a"]), "hash": .string("main")], "hash"),
        (["names": strings(["a"]), "paths": strings(["a"])], "paths"),
    ] as [([String: JSONValue], String)])
    func mentionsRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "mentions", params: params) } throws: { invalidField($0) == field }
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
            == .showWorktree(path: "/work/repo/.claude/worktrees/a", open: nil))
    }

    @Test(arguments: [("work", WorktreeOpen.work), ("uncommitted", .uncommitted)])
    func showWorktreeDecodesWhatToOpen(raw: String, open: WorktreeOpen) throws {
        #expect(try BridgeRequest.decode(kind: "showWorktree", params: ["path": "/work/a", "open": raw]) == .showWorktree(path: "/work/a", open: open))
    }

    @Test func showWorktreeTakesANullOpenAsNone() throws {
        #expect(try BridgeRequest.decode(kind: "showWorktree", params: ["path": .string("/work/a"), "open": .null]) == .showWorktree(path: "/work/a", open: nil))
    }

    @Test func worktreesDecodesFull() throws {
        #expect(try BridgeRequest.decode(kind: "worktrees", params: ["full": true]) == .worktrees(full: true))
        #expect(try BridgeRequest.decode(kind: "worktrees", params: ["full": false]) == .worktrees(full: false))
    }

    @Test func copyTextDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "copyText", params: ["text": hashA]) == .copyText(hashA))
    }

    @Test func contextMenuDecodesItsItemsAndPoint() throws {
        let items: [[String: Any]] = [
            ["id": "copy-hash", "title": "Copy Hash"], ["separator": true], ["id": "switch", "title": "Switch to Worktree", "enabled": false],
            ["id": "reveal", "title": "Reveal in Finder", "enabled": NSNull()],
        ]

        #expect(try BridgeRequest.decode(kind: "contextMenu", params: ["items": items, "x": 12.5, "y": 0]) == .contextMenu(
            items: [
                .item(id: "copy-hash", title: "Copy Hash", enabled: true), .separator, .item(id: "switch", title: "Switch to Worktree", enabled: false),
                .item(id: "reveal", title: "Reveal in Finder", enabled: true),
            ],
            x: 12.5, y: 0))
    }

    @Test func contextMenuTakes30ItemsWith100CharacterIdsAnd200CharacterTitles() throws {
        let items = (10..<40).map { ["id": String(repeating: "i", count: 98) + String($0), "title": String(repeating: "é", count: 200)] }

        let request = try BridgeRequest.decode(kind: "contextMenu", params: ["items": items, "x": 1, "y": 2])

        guard case .contextMenu(let decoded, _, _) = request else { Issue.record("expected contextMenu, got \(request)"); return }
        #expect(decoded.count == 30)
    }

    @Test func contextMenuDecodesShortcutsAndCopyItems() throws {
        let items: [[String: Any]] = [
            ["id": "send", "title": "Send Lines to Agent", "shortcut": "sendSelection"],
            ["id": "comment", "title": "Comment on Lines", "shortcut": "addComment"],
            ["id": "send-review", "title": "Send Review to Agent", "shortcut": "sendReview"], ["copy": true],
            ["id": "copy-path", "title": "Copy Path", "shortcut": NSNull()],
        ]

        #expect(try BridgeRequest.decode(kind: "contextMenu", params: ["items": items, "x": 1, "y": 2]) == .contextMenu(
            items: [
                .item(id: "send", title: "Send Lines to Agent", enabled: true, shortcut: .sendSelection),
                .item(id: "comment", title: "Comment on Lines", enabled: true, shortcut: .addComment),
                .item(id: "send-review", title: "Send Review to Agent", enabled: true, shortcut: .sendReview), .copy,
                .item(id: "copy-path", title: "Copy Path", enabled: true, shortcut: nil),
            ],
            x: 1, y: 2))
    }

    @Test func revealInFinderDecodesAnAbsolutePath() throws {
        #expect(try BridgeRequest.decode(kind: "revealInFinder", params: ["path": "/work/repo/.claude/worktrees/a"])
            == .revealInFinder(path: "/work/repo/.claude/worktrees/a"))
    }

    @Test func linkDecodesAFullHash() throws {
        #expect(try BridgeRequest.decode(kind: "link", params: ["commit": hashA]) == .link(commit: try CommitHash(hashA), base: nil, file: nil, lines: nil))
    }

    @Test func linkDecodesABaseAFileAndLines() throws {
        let params: [String: Any] = ["commit": hashA, "base": hashB, "file": "src/a.txt", "lines": ["side": "old", "start": 3, "end": 7]]

        #expect(try BridgeRequest.decode(kind: "link", params: params) == .link(
            commit: try CommitHash(hashA), base: try CommitHash(hashB), file: try RepoPath("src/a.txt"), lines: try LineRange(side: .old, start: 3, end: 7)))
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

        #expect(throws: GitError.invalidRequest(field: "review.comments[0].file", reason: "is required for a comment without a page")) {
            try BridgeRequest.decode(kind: kind, params: ["review": review, "sent": .array([.number(1)]), "drafts": .number(0)])
        }
    }

    @Test(arguments: ["setReview", "sendReview"])
    func aReviewOfRenderedCommentsDecodesTheirFields(kind: String) throws {
        let request = try BridgeRequest.decode(kind: kind, params: [
            "review": .object(["id": .string(reviewID), "comments": .array([renderedComment()])]), "sent": .array([.number(1)]), "drafts": .number(0),
        ])
        let anchor = try NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("index.html"), lines: nil)
        let comment = try ReviewComment(
            number: 1, anchor: anchor, diffLines: [], text: "Make this friendlier.", reply: nil, quote: "Care for every paw", side: .new, page: "/",
            element: ReviewElement(path: "main > h1", html: "<h1>"), screenshot: "/tmp/heres/screenshots/a.png"
        )
        let review = try Review(id: UUID(uuidString: reviewID)!, comments: [comment], sent: nil)

        #expect(request == (kind == "setReview" ? .setReview(review, unsent: 0) : .sendReview(review, sent: [1], unsent: 0)))
    }

    @Test(arguments: ["setReview", "sendReview"])
    func aBadElementPathNamesItsFieldUnderReview(kind: String) {
        let review = JSONValue.object(["id": .string(reviewID), "comments": .array([renderedComment(path: " ")])])

        #expect(throws: GitError.invalidRequest(field: "review.comments[0].element.path", reason: "is blank")) {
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

    @Test func claudeCommandDecodesWithoutParamsAndRejectsOne() throws {
        #expect(try BridgeRequest.decode(kind: "claudeCommand", params: [:]) == .claudeCommand)
        #expect { try BridgeRequest.decode(kind: "claudeCommand", params: ["path": .string("/a")]) } throws: { invalidField($0) == "path" }
    }

    @Test func sendToCloudDecodesItsSessionAndMessage() throws {
        let request = try BridgeRequest.decode(kind: "sendToCloud", params: ["session": .string(cloudSession), "message": .string("--fix\nthis ")])

        #expect(request == .sendToCloud(try CloudSession(cloudSession), message: "--fix\nthis "))
    }

    @Test func sendToCloudTakes256KiBOfUTF8() throws {
        let message = String(repeating: "é", count: 128 << 10)

        let request = try BridgeRequest.decode(kind: "sendToCloud", params: ["session": .string(cloudSession), "message": .string(message)])

        #expect(request == .sendToCloud(try CloudSession(cloudSession), message: message))
    }

    @Test(arguments: [
        (["message": .string("x")], "session"),
        (["session": .string("session_1"), "message": .string("x")], "session"),
        (["session": .string("--help"), "message": .string("x")], "session"),
        (["session": .string(cloudSession)], "message"),
        (["session": .string(cloudSession), "message": .number(1)], "message"),
        (["session": .string(cloudSession), "message": .string("")], "message"),
        (["session": .string(cloudSession), "message": .string(" \n\t")], "message"),
        (["session": .string(cloudSession), "message": .string(String(repeating: "é", count: 128 << 10) + "x")], "message"),
        (["session": .string(cloudSession), "message": .string("x"), "model": .string("opus")], "model"),
    ] as [([String: JSONValue], String)])
    func sendToCloudRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "sendToCloud", params: params) } throws: { invalidField($0) == field }
    }

    @Test func openCloudSessionDecodesItsSession() throws {
        let request = try BridgeRequest.decode(kind: "openCloudSession", params: ["session": .string(cloudSession)])

        #expect(request == .openCloudSession(try CloudSession(cloudSession)))
    }

    @Test(arguments: [
        ([:], "session"), (["session": .string("https://example.com")], "session"), (["session": .string(cloudSession), "url": .string("x")], "url"),
    ] as [([String: JSONValue], String)])
    func openCloudSessionRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "openCloudSession", params: params) } throws: { invalidField($0) == field }
    }

    @Test func takeRepliesDecodesIgnoringItsParams() throws {
        #expect(try BridgeRequest.decode(kind: "takeReplies", params: [:]) == .takeReplies)
        #expect(try BridgeRequest.decode(kind: "takeReplies", params: ["review": .string(reviewID)]) == .takeReplies)
    }

    @Test func agentStatusDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "agentStatus", params: [:]) == .agentStatus)
    }

    @Test func cleanupCandidatesDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "cleanupCandidates", params: [:]) == .cleanupCandidates)
    }

    @Test func cleanupCandidatesRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "cleanupCandidates", params: ["full": .bool(true)]) } throws: { invalidField($0) == "full" }
    }

    @Test func combinedDraftsDecodesOneOrTwoBasesAndUpToAHundredTips() throws {
        let tips = (0..<100).map { String(format: "%040x", $0) }

        #expect(try BridgeRequest.decode(kind: "combinedDrafts", params: ["bases": [hashA], "tips": [hashB]])
            == .combinedDrafts(bases: [CommitHash(hashA)], tips: [CommitHash(hashB)]))
        #expect(try BridgeRequest.decode(kind: "combinedDrafts", params: ["bases": [hashB, hashA], "tips": tips])
            == .combinedDrafts(bases: [CommitHash(hashB), CommitHash(hashA)], tips: tips.map(CommitHash.init)))
    }

    @Test(arguments: [
        ([:], "bases"), (["bases": strings(), "tips": strings([hashB])], "bases"),
        (["bases": strings([hashA, hashB, String(repeating: "c", count: 40)]), "tips": strings([hashB])], "bases"),
        (["bases": strings([hashA, hashA]), "tips": strings([hashB])], "bases[1]"), (["bases": strings(["aaaaaaa"]), "tips": strings([hashB])], "bases[0]"),
        (["bases": .string(hashA), "tips": strings([hashB])], "bases"), (["bases": strings([hashA])], "tips"),
        (["bases": strings([hashA]), "tips": strings()], "tips"),
        (["bases": strings([hashA]), "tips": strings((0...100).map { String(format: "%040x", $0) })], "tips"),
        (["bases": strings([hashA]), "tips": strings([hashB, hashA, hashB])], "tips[2]"),
        (["bases": strings([hashA]), "tips": strings([hashB, "refs/heads/main"])], "tips[1]"),
        (["bases": strings([hashA]), "tips": .array([.number(1)])], "tips[0]"),
        (["bases": strings([hashA]), "tips": strings([hashB]), "full": .bool(true)], "full"),
    ] as [([String: JSONValue], String)])
    func combinedDraftsRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "combinedDrafts", params: params) } throws: { invalidField($0) == field }
    }

    @Test func takeAutoFetchDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "takeAutoFetch", params: [:]) == .takeAutoFetch)
    }

    @Test func takeAutoFetchRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "takeAutoFetch", params: ["fetch": .bool(true)]) } throws: { invalidField($0) == "fetch" }
    }

    @Test func activityDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "activity", params: [:]) == .activity)
    }

    @Test func activityRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "activity", params: ["path": .string("/tmp")]) } throws: { invalidField($0) == "path" }
    }

    @Test func serversDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "servers", params: [:]) == .servers)
    }

    @Test func serversRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "servers", params: ["port": .number(3000)]) } throws: { invalidField($0) == "port" }
    }

    @Test(arguments: [("", 0), ("apps/web", 3)])
    func startServerDecodesTheEntryWithTheCommandAndFolderShown(folder: String, entry: Int) throws {
        let request = try BridgeRequest.decode(
            kind: "startServer", params: ["entry": .number(Double(entry)), "command": .string("npm run dev"), "folder": .string(folder)]
        )

        #expect(request == .startServer(entry: entry, command: "npm run dev", folder: folder))
    }

    @Test(arguments: [
        ("entry", nil), ("entry", .number(-1)), ("entry", .number(0.5)), ("entry", .string("0")), ("command", nil), ("command", .string("")),
        ("command", .string(String(repeating: "x", count: 1_001))), ("command", .array([.string("npm")])), ("folder", nil), ("folder", .string("/tmp")),
        ("folder", .string("../shop")), ("folder", .string("apps/")), ("port", .number(3000)),
    ] as [(String, JSONValue?)])
    func startServerRefusalsNameTheField(field: String, value: JSONValue?) {
        var params: [String: JSONValue] = ["entry": .number(0), "command": .string("npm run dev"), "folder": .string("")]
        params[field] = value

        #expect { try BridgeRequest.decode(kind: "startServer", params: params) } throws: { invalidField($0) == field }
    }

    @Test func startServerTakesACommandOf1000Characters() throws {
        let command = String(repeating: "x", count: 1_000)
        let params: [String: JSONValue] = ["entry": .number(0), "command": .string(command), "folder": .string("")]

        #expect(try BridgeRequest.decode(kind: "startServer", params: params) == .startServer(entry: 0, command: command, folder: ""))
    }

    @Test func stopServerDecodesItsRunsID() throws {
        let id = try #require(UUID(uuidString: noteSetID))

        #expect(try BridgeRequest.decode(kind: "stopServer", params: ["id": .string(noteSetID)]) == .stopServer(id))
    }

    @Test(arguments: [
        ([:], "id"), (["id": .string("web")], "id"), (["id": .number(7)], "id"), (["id": .string(noteSetID), "entry": .number(0)], "entry"),
    ] as [([String: JSONValue], String)])
    func stopServerRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "stopServer", params: params) } throws: { invalidField($0) == field }
    }

    @Test func modeDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "mode", params: [:]) == .mode)
    }

    @Test func modeRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "mode", params: ["mode": .string("product")]) } throws: { invalidField($0) == "mode" }
    }

    @Test func keptVersionsDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "keptVersions", params: [:]) == .keptVersions)
    }

    @Test func keptVersionsRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "keptVersions", params: ["on": .bool(true)]) } throws: { invalidField($0) == "on" }
    }

    @Test func versionNoteMarksDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "versionNoteMarks", params: [:]) == .versionNotes(.marks))
    }

    @Test func versionNoteMarksRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "versionNoteMarks", params: ["commit": .string(hashA)]) } throws: { invalidField($0) == "commit" }
    }

    @Test func versionNotesDecodesAFullHash() throws {
        #expect(try BridgeRequest.decode(kind: "versionNotes", params: ["commit": .string(hashA)]) == .versionNotes(.sets(CommitHash(hashA))))
    }

    @Test(arguments: [
        ([:], "commit"), (["commit": JSONValue.string("aaaaaaa")], "commit"), (["commit": .string("HEAD")], "commit"),
        (["commit": .string(hashA), "set": .string(noteSetID)], "set"),
    ] as [([String: JSONValue], String)])
    func versionNotesRefusalsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "versionNotes", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: ["png", "jpg"])
    func versionNoteImageDecodesAnImageOfTheSet(fileExtension: String) throws {
        let params = noteImageParams(name: "\(noteSetID)-1.\(fileExtension)")

        #expect(try BridgeRequest.decode(kind: "versionNoteImage", params: params)
            == .versionNotes(.image(commit: CommitHash(hashA), set: UUID(uuidString: noteSetID)!, name: "\(noteSetID)-1.\(fileExtension)")))
        #expect(try BridgeRequest.decode(kind: "versionNoteImage", params: noteImageParams(name: "\(noteSetID)-100.png"))
            == .versionNotes(.image(commit: CommitHash(hashA), set: UUID(uuidString: noteSetID)!, name: "\(noteSetID)-100.png")))
    }

    @Test(arguments: [
        (["commit": JSONValue.string("aaaaaaa")], "commit"), (["set": .string("not-a-uuid")], "set"), (["set": .number(1)], "set"),
        (["set": .string(noteSetID.lowercased())], "set"), (["name": .string("\(otherSetID)-1.png")], "name"),
        (["name": .string("\(noteSetID)-0.png")], "name"), (["name": .string("\(noteSetID)-101.png")], "name"),
        (["name": .string("\(noteSetID)-01.png")], "name"), (["name": .string("\(noteSetID)-1.gif")], "name"),
        (["name": .string("\(noteSetID)-1.jpeg")], "name"), (["name": .string("../\(noteSetID)-1.png")], "name"),
        (["width": .number(100)], "width"),
    ] as [([String: JSONValue], String)])
    func versionNoteImageRefusalsNameTheField(changes: [String: JSONValue], field: String) {
        let params = noteImageParams(name: "\(noteSetID)-1.png").merging(changes) { $1 }

        #expect { try BridgeRequest.decode(kind: "versionNoteImage", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: ["commit", "set", "name"])
    func versionNoteImageRefusalsNameAMissingField(field: String) {
        var params = noteImageParams(name: "\(noteSetID)-1.png")
        params[field] = nil

        #expect { try BridgeRequest.decode(kind: "versionNoteImage", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [true, false])
    func setKeptVersionsDecodesOnOrOff(on: Bool) throws {
        #expect(try BridgeRequest.decode(kind: "setKeptVersions", params: ["on": .bool(on)]) == .setKeptVersions(on: on))
    }

    @Test(arguments: [
        ([:], "on"),
        (["on": JSONValue.string("true")], "on"),
        (["on": .number(1)], "on"),
        (["on": .bool(true), "folder": .bool(false)], "folder"),
    ] as [([String: JSONValue], String)])
    func setKeptVersionsRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "setKeptVersions", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [("uncommitted", true), ("notes", false), ("selection", true), ("cleanUp", false), ("renderedMarkdown", true), ("svgCompare", false)])
    func setToolDecodesASwitchTurnedOnOrOff(tool: String, on: Bool) throws {
        #expect(try BridgeRequest.decode(kind: "setTool", params: ["tool": .string(tool), "on": .bool(on)]) == .setTool(tool, on: on))
    }

    @Test(arguments: [
        (["on": JSONValue.bool(true)], "tool"),
        (["tool": .bool(true), "on": .bool(true)], "tool"),
        (["tool": .string("laneGraph"), "on": .bool(true)], "tool"),
        (["tool": .string("whatChanged"), "on": .bool(true)], "tool"),
        (["tool": .string("fileViews"), "on": .bool(true)], "tool"),
        (["tool": .string("filmstrip"), "on": .bool(true)], "tool"),
        (["tool": .string("notes")], "on"),
        (["tool": .string("notes"), "on": .string("true")], "on"),
        (["tool": .string("notes"), "on": .number(1)], "on"),
        (["tool": .string("notes"), "on": .bool(true), "mode": .string("product")], "mode"),
    ] as [([String: JSONValue], String)])
    func setToolRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "setTool", params: params) } throws: { invalidField($0) == field }
    }

    @Test func previewDecodesItsFramesAndSiteWidth() throws {
        let before = previewFrame(side: "before", url: "heres-site://\(hashA).r/plans.html?x=1#top", x: 0, y: 40.5, visible: false)
        let after = previewFrame(side: "after", url: "heres-site://w3.r646f6373/a%20b/", x: 300, y: 40.5)

        let request = try BridgeRequest.decode(kind: "preview", params: ["frames": .array([before, after]), "siteWidth": .number(1280)])

        #expect(request == .preview(PreviewRequest(frames: [
            PreviewFrame(
                side: .before, site: .files(SiteLocation(version: .commit(try CommitHash(hashA)), root: nil)), address: "/plans.html?x=1#top",
                x: 0, y: 40.5, width: 300, height: 200, visible: false
            ),
            PreviewFrame(
                side: .after, site: .files(SiteLocation(version: .workingTree(generation: 3), root: try RepoPath("docs"))), address: "/a%20b/",
                x: 300, y: 40.5, width: 300, height: 200, visible: true
            ),
        ], siteWidth: 1280)))
    }

    @Test(arguments: [
        ("http://localhost:3000/quote?pet=cat#form", "http://localhost:3000", "/quote?pet=cat#form"),
        ("https://127.0.0.1:8443/", "https://127.0.0.1:8443", "/"),
        ("http://[::1]:5173/a%20b", "http://[::1]:5173", "/a%20b"),
        ("http://shop.localhost/cart", "http://shop.localhost:80", "/cart"),
        ("https://localhost/", "https://localhost:443", "/"),
    ])
    func previewDecodesAFrameOfAServerOnThisMac(url: String, origin: String, address: String) throws {
        let request = try BridgeRequest.decode(
            kind: "preview", params: ["frames": .array([previewFrame(side: "after", url: url)]), "siteWidth": .number(1280)]
        )

        guard case .preview(let decoded) = request, let frame = decoded.frames.first else { Issue.record("expected a frame"); return }
        #expect(frame.site == .server(try ServerOrigin(origin)))
        #expect(frame.address == address)
        #expect(frame.url.absoluteString == url)
    }

    @Test func previewDecodesAFrameOfAVersionsPictures() throws {
        let url = "heres-picture://\(hashA)/quotes?pet=cat"

        let request = try BridgeRequest.decode(
            kind: "preview", params: ["frames": .array([previewFrame(side: "before", url: url)]), "siteWidth": .number(1280)]
        )

        guard case .preview(let decoded) = request, let frame = decoded.frames.first else { Issue.record("expected a frame"); return }
        #expect(frame.site == .pictures(try CommitHash(hashA)))
        #expect(frame.address == "/quotes?pet=cat")
        #expect(frame.url.absoluteString == url)
    }

    @Test func previewWithoutFramesDecodes() throws {
        #expect(try BridgeRequest.decode(kind: "preview", params: ["frames": .array([]), "siteWidth": .number(390)])
            == .preview(PreviewRequest(frames: [], siteWidth: 390)))
    }

    @Test func previewDecodesItsPickCount() throws {
        #expect(try BridgeRequest.decode(kind: "preview", params: ["frames": .array([]), "siteWidth": .number(1280), "pick": .number(3)])
            == .preview(PreviewRequest(frames: [], siteWidth: 1280, pick: 3)))
    }

    @Test func previewTakesAnAddressOf4096Characters() throws {
        let address = "/" + String(repeating: "a", count: 4_095)
        let frame = previewFrame(side: "after", url: "heres-site://w0.r\(address)")

        let request = try BridgeRequest.decode(kind: "preview", params: ["frames": .array([frame]), "siteWidth": .number(200)])

        guard case .preview(let decoded) = request else { Issue.record("expected a preview request"); return }
        #expect(decoded.frames.map(\.address) == [address])
    }

    @Test(arguments: [
        (["siteWidth": .number(1280)], "frames"),
        (["frames": .string("x"), "siteWidth": .number(1280)], "frames"),
        (["frames": .array([previewFrame(side: "before"), previewFrame(side: "after"), previewFrame(side: "after")]), "siteWidth": .number(1280)], "frames"),
        (["frames": .array([previewFrame(side: "after"), previewFrame(side: "after")]), "siteWidth": .number(1280)], "frames[1].side"),
        (["frames": .array([previewFrame(side: "left")]), "siteWidth": .number(1280)], "frames[0].side"),
        (["frames": .array([previewFrame(url: "https://w0.r/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres://app/index.html")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://192.168.1.4:3000/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://localhost.example.com:3000/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://ada@localhost:3000/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://localhost:0/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "ftp://localhost:3000/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://localhost:3000")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "http://localhost:3000/" + String(repeating: "a", count: 4_096))]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-site://main.r/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-site://w0.r2e2e/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-site://w0.r")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-site://w0.r?a")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-site://w0.r/" + String(repeating: "a", count: 4_096))]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-picture://aaaaaaa/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-picture://\(hashA).r/")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(url: "heres-picture://\(hashA)")]), "siteWidth": .number(1280)], "frames[0].url"),
        (["frames": .array([previewFrame(x: -1)]), "siteWidth": .number(1280)], "frames[0].x"),
        (["frames": .array([previewFrame(y: .infinity)]), "siteWidth": .number(1280)], "frames[0].y"),
        (["frames": .array([previewFrame(width: 0)]), "siteWidth": .number(1280)], "frames[0].width"),
        (["frames": .array([previewFrame(height: -.infinity)]), "siteWidth": .number(1280)], "frames[0].height"),
        (["frames": .array([previewFrame(height: .nan)]), "siteWidth": .number(1280)], "frames[0].height"),
        (["frames": .array([previewFrame(extra: ["z": .number(1)])]), "siteWidth": .number(1280)], "frames[0].z"),
        (["frames": .array([previewFrame(extra: ["visible": .string("yes")])]), "siteWidth": .number(1280)], "frames[0].visible"),
        (["frames": .array([])], "siteWidth"),
        (["frames": .array([]), "siteWidth": .number(199)], "siteWidth"),
        (["frames": .array([]), "siteWidth": .number(4_001)], "siteWidth"),
        (["frames": .array([]), "siteWidth": .number(.nan)], "siteWidth"),
        (["frames": .array([]), "siteWidth": .number(1280), "layout": .string("single")], "layout"),
        (["frames": .array([]), "siteWidth": .number(1280), "pick": .number(-1)], "pick"),
        (["frames": .array([]), "siteWidth": .number(1280), "pick": .number(1.5)], "pick"),
        (["frames": .array([]), "siteWidth": .number(1280), "pick": .string("1")], "pick"),
    ] as [([String: JSONValue], String)])
    func previewRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "preview", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [("back", PreviewCommand.back), ("forward", .forward), ("reload", .reload)])
    func previewCommandDecodes(name: String, command: PreviewCommand) throws {
        #expect(try BridgeRequest.decode(kind: "previewCommand", params: ["command": .string(name)]) == .previewCommand(command))
    }

    @Test(arguments: [
        ([:], "command"), (["command": .string("stop")], "command"), (["command": .number(1)], "command"),
        (["command": .string("back"), "side": .string("after")], "side"),
    ] as [([String: JSONValue], String)])
    func previewCommandRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "previewCommand", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [("page", ScreenshotView.page), ("before", .before), ("after", .after)])
    func screenshotDecodesItsViewAndRectangle(name: String, view: ScreenshotView) throws {
        let rect = screenshotRect(x: -20.5, y: 300, width: 500, height: 0.5)

        #expect(try BridgeRequest.decode(kind: "screenshot", params: ["view": .string(name), "rect": rect])
            == .screenshot(ScreenshotRequest(view: view, x: -20.5, y: 300, width: 500, height: 0.5)))
    }

    @Test(arguments: [
        (["rect": screenshotRect()], "view"),
        (["view": .string("sides"), "rect": screenshotRect()], "view"),
        (["view": .string("page")], "rect"),
        (["view": .string("page"), "rect": .array([])], "rect"),
        (["view": .string("page"), "rect": .object(["y": .number(0), "width": .number(1), "height": .number(1)])], "rect.x"),
        (["view": .string("page"), "rect": screenshotRect(x: .infinity)], "rect.x"),
        (["view": .string("page"), "rect": screenshotRect(y: .nan)], "rect.y"),
        (["view": .string("page"), "rect": screenshotRect(width: 0)], "rect.width"),
        (["view": .string("page"), "rect": screenshotRect(width: .infinity)], "rect.width"),
        (["view": .string("page"), "rect": screenshotRect(height: -1)], "rect.height"),
        (["view": .string("page"), "rect": screenshotRect(extra: ["height": .string("1")])], "rect.height"),
        (["view": .string("page"), "rect": screenshotRect(extra: ["zoom": .number(2)])], "rect.zoom"),
        (["view": .string("page"), "rect": screenshotRect(), "side": .string("after")], "side"),
    ] as [([String: JSONValue], String)])
    func screenshotRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "screenshot", params: params) } throws: { invalidField($0) == field }
    }

    @Test func discardScreenshotsDecodesItsPaths() throws {
        #expect(try BridgeRequest.decode(kind: "discardScreenshots", params: ["paths": strings(["/s/a.png", "b"])]) == .discardScreenshots(["/s/a.png", "b"]))
    }

    @Test func discardScreenshotsTakes400Paths() throws {
        let paths = (1...400).map { "/s/\($0).png" }

        #expect(try BridgeRequest.decode(kind: "discardScreenshots", params: ["paths": strings(paths)]) == .discardScreenshots(paths))
    }

    @Test(arguments: [
        ([:], "paths"),
        (["paths": strings()], "paths"),
        (["paths": strings((0...400).map { "/s/\($0).png" })], "paths"),
        (["paths": .string("/s/a.png")], "paths"),
        (["paths": .array([.string("/s/a.png"), .number(1)])], "paths[1]"),
        (["paths": strings(["/s/a.png"]), "all": .bool(true)], "all"),
    ] as [([String: JSONValue], String)])
    func discardScreenshotsRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "discardScreenshots", params: params) } throws: { invalidField($0) == field }
    }

    @Test func copyScreenshotsDecodesItsPathsInOrder() throws {
        #expect(try BridgeRequest.decode(kind: "copyScreenshots", params: ["paths": strings(["/s/b.png", "/s/a.png"])])
            == .copyScreenshots(["/s/b.png", "/s/a.png"]))
    }

    @Test func copyScreenshotsTakes200PathsUpToTheLengthLimit() throws {
        let long = "/" + String(repeating: "s", count: ReviewComment.maxScreenshotPath - 5) + ".png"
        let paths = (1...199).map { "/s/\($0).png" } + [long]

        #expect(try BridgeRequest.decode(kind: "copyScreenshots", params: ["paths": strings(paths)]) == .copyScreenshots(paths))
    }

    @Test(arguments: [
        ([:], "paths"),
        (["paths": strings()], "paths"),
        (["paths": strings((0...200).map { "/s/\($0).png" })], "paths"),
        (["paths": .string("/s/a.png")], "paths"),
        (["paths": .array([.string("/s/a.png"), .number(1)])], "paths[1]"),
        (["paths": strings(["/s/a.png", "s/b.png"])], "paths[1]"),
        (["paths": strings(["/s/a.jpg"])], "paths[0]"),
        (["paths": strings(["/" + String(repeating: "s", count: ReviewComment.maxScreenshotPath - 4) + ".png"])], "paths[0]"),
        (["paths": strings(["/s/a.png"]), "all": .bool(true)], "all"),
    ] as [([String: JSONValue], String)])
    func copyScreenshotsRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "copyScreenshots", params: params) } throws: { invalidField($0) == field }
    }

    @Test func importPictureDecodesItsBytes() throws {
        #expect(try BridgeRequest.decode(kind: "importPicture", params: ["content": .string("aGVyZXM=")]) == .importPicture(Data("heres".utf8)))
    }

    @Test func importPictureTakes20MiB() throws {
        let content = Data(count: 20 << 20)

        #expect(try BridgeRequest.decode(kind: "importPicture", params: ["content": .string(content.base64EncodedString())]) == .importPicture(content))
    }

    @Test(arguments: [
        ([:], "content", "is missing"),
        (["content": .number(1)], "content", "expected a string"),
        (["content": .string("")], "content", "is empty"),
        (["content": .string("not base64!")], "content", "expected standard base64"),
        (["content": .string("aGVyZXM")], "content", "expected standard base64"),
        (["content": .string("aGVyZXM="), "name": .string("a.png")], "name", "isn't a field Heres knows"),
    ] as [([String: JSONValue], String, String)])
    func importPictureRefusesNamingItsField(params: [String: JSONValue], field: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try BridgeRequest.decode(kind: "importPicture", params: params) }
    }

    @Test func importPictureRefusesOver20MiB() {
        let content = Data(count: (20 << 20) + 1).base64EncodedString()

        #expect(throws: GitError.invalidRequest(field: "content", reason: "is larger than 20 MB")) {
            try BridgeRequest.decode(kind: "importPicture", params: ["content": .string(content)])
        }
    }

    // text that isn't base64 is refused for its length, so it wasn't decoded
    @Test func importPictureRefusesTextOverTheLimitBeforeDecodingIt() {
        let content = String(repeating: "!", count: 28 << 20)

        #expect(throws: GitError.invalidRequest(field: "content", reason: "is larger than 20 MB")) {
            try BridgeRequest.decode(kind: "importPicture", params: ["content": .string(content)])
        }
    }

    @Test func choosePictureDecodesWithoutParamsAndRejectsOne() throws {
        #expect(try BridgeRequest.decode(kind: "choosePicture", params: [:]) == .choosePicture)
        #expect { try BridgeRequest.decode(kind: "choosePicture", params: ["path": .string("a")]) } throws: { invalidField($0) == "path" }
    }

    @Test func markPictureDecodesItsPathAndMark() throws {
        let params: [String: JSONValue] = ["path": .string("/s/a.png"), "rect": screenshotRect(x: 10, y: 20, width: 30, height: 40)]

        #expect(try BridgeRequest.decode(kind: "markPicture", params: params)
            == .markPicture(path: "/s/a.png", rect: PictureRect(x: 10, y: 20, width: 30, height: 40)))
    }

    @Test(arguments: [
        (["rect": screenshotRect()], "path"),
        (["path": .string("s/a.png"), "rect": screenshotRect()], "path"),
        (["path": .string("/s/a.jpg"), "rect": screenshotRect()], "path"),
        (["path": .string("/" + String(repeating: "s", count: ReviewComment.maxScreenshotPath) + ".png"), "rect": screenshotRect()], "path"),
        (["path": .string("/s/a.png")], "rect"),
        (["path": .string("/s/a.png"), "rect": .array([])], "rect"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(x: -1)], "rect.x"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(y: 0.5)], "rect.y"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(width: 0)], "rect.width"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(y: 1_200)], "rect.height"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(extra: ["zoom": .number(2)])], "rect.zoom"),
        (["path": .string("/s/a.png"), "rect": screenshotRect(), "color": .string("red")], "color"),
    ] as [([String: JSONValue], String)])
    func markPictureRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "markPicture", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [true, false])
    func previewPinModeDecodes(on: Bool) throws {
        #expect(try BridgeRequest.decode(kind: "previewPinMode", params: ["on": .bool(on)]) == .previewPinMode(on))
    }

    @Test(arguments: [
        ([:], "on"), (["on": .string("true")], "on"), (["on": .bool(true), "side": .string("after")], "side"),
    ] as [([String: JSONValue], String)])
    func previewPinModeRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "previewPinMode", params: params) } throws: { invalidField($0) == field }
    }

    @Test func previewPinsDecodesItsSidePinsAndReveal() throws {
        let pins: JSONValue = .array([
            pin(key: .number(3), number: .number(2), extra: ["quote": .string("Care for every paw"), "element": pinElement(), "current": .bool(true)]),
            pin(key: .null, number: .null, extra: ["element": pinElement(path: "main > p:nth-of-type(2)", html: "<p>")]),
        ])

        let request = try BridgeRequest.decode(kind: "previewPins", params: ["side": .string("before"), "pins": pins, "reveal": .number(3)])

        #expect(request == .previewPins(PreviewPinsRequest(side: .before, pins: [
            PreviewPin(key: 3, number: 2, quote: "Care for every paw", element: try ReviewElement(path: "main > h1", html: "<h1>"), current: true),
            PreviewPin(key: nil, number: nil, quote: nil, element: try ReviewElement(path: "main > p:nth-of-type(2)", html: "<p>"), current: false),
        ], reveal: 3)))
    }

    @Test func previewPinsDecodesWithoutReveal() throws {
        let request = try BridgeRequest.decode(kind: "previewPins", params: ["side": .string("after"), "pins": .array([])])

        #expect(request == .previewPins(PreviewPinsRequest(side: .after, pins: [], reveal: nil)))
    }

    @Test func previewPinsTakes101PinsAtTheirLimits() throws {
        let element = pinElement(path: String(repeating: "p", count: 500), html: String(repeating: "h", count: 500))
        let one = pin(extra: ["quote": .string(String(repeating: "q", count: 1_000)), "element": element])

        let request = try BridgeRequest.decode(kind: "previewPins", params: ["side": .string("after"), "pins": .array(Array(repeating: one, count: 101))])

        guard case .previewPins(let decoded) = request else { Issue.record("expected a previewPins request"); return }
        #expect(decoded.pins.count == 101)
    }

    @Test(arguments: [
        (["pins": .array([])], "side"),
        (["side": .string("left"), "pins": .array([])], "side"),
        (["side": .string("after")], "pins"),
        (["side": .string("after"), "pins": .array(Array(repeating: pin(), count: 102))], "pins"),
        (["side": .string("after"), "pins": .array([pin(), .string("x")])], "pins[1]"),
        (["side": .string("after"), "pins": .array([pin(key: .number(0))])], "pins[0].key"),
        (["side": .string("after"), "pins": .array([pin(key: .number(1.5))])], "pins[0].key"),
        (["side": .string("after"), "pins": .array([pin(number: .number(0))])], "pins[0].number"),
        (["side": .string("after"), "pins": .array([pin(number: .string("1"))])], "pins[0].number"),
        (["side": .string("after"), "pins": .array([pin(extra: ["quote": .string(String(repeating: "q", count: 1_001))])])], "pins[0].quote"),
        (["side": .string("after"), "pins": .array([pin(extra: ["quote": .number(1)])])], "pins[0].quote"),
        (["side": .string("after"), "pins": .array([pin(extra: ["element": pinElement(path: String(repeating: "p", count: 501))])])], "pins[0].element.path"),
        (["side": .string("after"), "pins": .array([pin(extra: ["element": pinElement(html: String(repeating: "h", count: 501))])])], "pins[0].element.html"),
        (["side": .string("after"), "pins": .array([pin(extra: ["element": .object(["path": .string("a")])])])], "pins[0].element.html"),
        (["side": .string("after"), "pins": .array([pin(extra: ["element": .object(["path": .string("a"), "html": .string("<a>"), "tag": .string("a")])])])],
         "pins[0].element.tag"),
        (["side": .string("after"), "pins": .array([pin(extra: ["current": .string("yes")])])], "pins[0].current"),
        (["side": .string("after"), "pins": .array([pin(extra: ["top": .number(1)])])], "pins[0].top"),
        (["side": .string("after"), "pins": .array([]), "reveal": .number(0)], "reveal"),
        (["side": .string("after"), "pins": .array([]), "reveal": .string("1")], "reveal"),
        (["side": .string("after"), "pins": .array([]), "scroll": .bool(true)], "scroll"),
    ] as [([String: JSONValue], String)])
    func previewPinsRefusesNamingItsField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "previewPins", params: params) } throws: { invalidField($0) == field }
    }

    @Test func chooseSiteFolderDecodesWithoutParams() throws {
        #expect(try BridgeRequest.decode(kind: "chooseSiteFolder", params: [:]) == .chooseSiteFolder)
    }

    @Test func chooseSiteFolderRejectsAParamNamingIt() {
        #expect { try BridgeRequest.decode(kind: "chooseSiteFolder", params: ["path": .string("docs")]) } throws: { invalidField($0) == "path" }
    }

    @Test func removeWorktreeDecodesItsTargetAndWhetherASessionIsOpen() throws {
        #expect(try BridgeRequest.decode(kind: "removeWorktree", params: ["path": .string("/work/a"), "head": .string(hashA), "agentSession": .bool(true)])
            == .removeWorktree(WorktreeTarget(path: "/work/a", head: try CommitHash(hashA)), agentSession: true))
    }

    @Test func removeWorktreeTakesANullHeadAsUnborn() throws {
        #expect(try BridgeRequest.decode(kind: "removeWorktree", params: ["path": .string("/work/a"), "head": .null, "agentSession": .bool(false)])
            == .removeWorktree(WorktreeTarget(path: "/work/a", head: nil), agentSession: false))
    }

    @Test(arguments: [
        (["path": .string("work/a"), "head": .null, "agentSession": .bool(false)], "path"),
        (["path": .string("/work/a"), "head": .string("aaaaaaa"), "agentSession": .bool(false)], "head"),
        (["path": .string("/work/a"), "head": .null], "agentSession"),
        (["path": .string("/work/a"), "head": .null, "agentSession": .bool(false), "force": .bool(true)], "force"),
    ] as [([String: JSONValue], String)])
    func removeWorktreeRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "removeWorktree", params: params) } throws: { invalidField($0) == field }
    }

    @Test func cleanUpDecodesItsWorktreesAndBranchesInOrder() throws {
        let params: [String: JSONValue] = [
            "worktrees": .array([worktreeItem("/work/b", head: .string(hashB)), worktreeItem("/work/a")]),
            "branches": .array([branchItem("refs/heads/b", tip: hashB), branchItem("refs/heads/a")]),
        ]

        #expect(try BridgeRequest.decode(kind: "cleanUp", params: params) == .cleanUp(CleanupRequest(
            worktrees: [WorktreeTarget(path: "/work/b", head: try CommitHash(hashB)), WorktreeTarget(path: "/work/a", head: nil)],
            branches: [
                try BranchTarget(name: RefName("refs/heads/b"), tip: CommitHash(hashB)),
                try BranchTarget(name: RefName("refs/heads/a"), tip: CommitHash(hashA)),
            ]
        )))
    }

    @Test(arguments: [
        (["worktrees": .array([]), "branches": .array([branchItem("refs/tags/v1")])], "branches[0].name"),
        (["worktrees": .array([]), "branches": .array([branchItem("refs/heads/a", tip: "aaaaaaa")])], "branches[0].tip"),
        (["worktrees": .array([worktreeItem("/work/a"), worktreeItem("/work/a")]), "branches": .array([])], "worktrees[1].path"),
        (["worktrees": .array([]), "branches": .array([branchItem("refs/heads/a"), branchItem("refs/heads/a", tip: hashB)])], "branches[1].name"),
        (["worktrees": .array([]), "branches": .array([])], "params"),
        (["worktrees": .array([]), "branches": .array([branchItem("refs/heads/a")]), "force": .bool(true)], "force"),
        (["worktrees": .array([.object(["path": .string("/work/a"), "force": .bool(true)])]), "branches": .array([])], "worktrees[0].force"),
        (["branches": .array([branchItem("refs/heads/a")])], "worktrees"),
    ] as [([String: JSONValue], String)])
    func cleanUpRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "cleanUp", params: params) } throws: { invalidField($0) == field }
    }

    @Test func cleanUpTakesUpTo100WorktreesAnd1000Branches() throws {
        let worktrees = (0..<100).map { worktreeItem("/work/\($0)") }, branches = (0..<1_000).map { branchItem("refs/heads/b\($0)") }

        let request = try BridgeRequest.decode(kind: "cleanUp", params: ["worktrees": .array(worktrees), "branches": .array(branches)])

        guard case .cleanUp(let cleanup) = request else { Issue.record("expected cleanUp, got \(request)"); return }
        #expect(cleanup.worktrees.count == 100 && cleanup.branches.count == 1_000)
    }

    @Test func cleanUpRejectsMoreThan100Worktrees() {
        let worktrees = (0...100).map { worktreeItem("/work/\($0)") }

        #expect {
            try BridgeRequest.decode(kind: "cleanUp", params: ["worktrees": .array(worktrees), "branches": .array([])])
        } throws: { invalidField($0) == "worktrees" }
    }

    @Test func cleanUpRejectsMoreThan1000Branches() {
        let branches = (0...1_000).map { branchItem("refs/heads/b\($0)") }

        #expect {
            try BridgeRequest.decode(kind: "cleanUp", params: ["worktrees": .array([]), "branches": .array(branches)])
        } throws: { invalidField($0) == "branches" }
    }

    @Test func tracksDecodesWithoutABranchOrWithOne() throws {
        #expect(try BridgeRequest.decode(kind: "tracks", params: [:]) == .git(.tracks(nil)))
        #expect(try BridgeRequest.decode(kind: "tracks", params: ["branch": .null]) == .git(.tracks(nil)))
        #expect(try BridgeRequest.decode(kind: "tracks", params: ["branch": .string("refs/heads/main")]) == .git(.tracks(RefName("refs/heads/main"))))
    }

    @Test(arguments: ["refs/remotes/origin/main", "main", "--all"])
    func tracksRejectsABranchOutsideRefsHeads(branch: String) {
        #expect { try BridgeRequest.decode(kind: "tracks", params: ["branch": .string(branch)]) } throws: { invalidField($0) == "branch" }
    }

    @Test func switchBranchDecodesALocalBranchTargetWithPullAndAnAgentSession() throws {
        let request = try BridgeRequest.decode(kind: "switchBranch", params: switchParams(pull: true, extra: ["agentSession": .bool(true)]))

        #expect(request == .switchBranch(SwitchRequest(
            head: ShownHead(branch: try RefName("refs/heads/main"), commit: try CommitHash(hashA)),
            target: .branch(try RefName("refs/heads/feature"), tip: try CommitHash(hashB)), pull: true, agentSession: true
        )))
    }

    @Test func switchBranchDecodesARemoteTargetFromADetachedHEAD() throws {
        let params = switchParams(
            head: .object(["branch": .null, "commit": .string(hashA)]), target: .object(["remote": .string("refs/remotes/origin/x"), "tip": .string(hashB)])
        )

        #expect(try BridgeRequest.decode(kind: "switchBranch", params: params) == .switchBranch(SwitchRequest(
            head: ShownHead(branch: nil, commit: try CommitHash(hashA)), target: .remote(try RefName("refs/remotes/origin/x"), tip: try CommitHash(hashB)),
            pull: false, agentSession: false
        )))
    }

    @Test func switchBranchReadsANewBranchsShortNameUnderRefsHeads() throws {
        let params = switchParams(target: .object(["create": .string("feature/x"), "start": .string(hashB)]))

        #expect(try BridgeRequest.decode(kind: "switchBranch", params: params) == .switchBranch(SwitchRequest(
            head: ShownHead(branch: try RefName("refs/heads/main"), commit: try CommitHash(hashA)),
            target: .create(try RefName("refs/heads/feature/x"), start: try CommitHash(hashB)), pull: false, agentSession: false
        )))
    }

    @Test(arguments: [
        (switchParams(head: .object(["branch": .string("refs/heads/main"), "commit": .string("aaaaaaa")])), "head.commit"),
        (switchParams(head: .object(["branch": .string("refs/heads/main")])), "head.commit"),
        (switchParams(head: .object(["branch": .string("refs/tags/v1"), "commit": .string(hashA)])), "head.branch"),
        (switchParams(head: .object(["branch": .null, "commit": .string(hashA), "detached": .bool(true)])), "head.detached"),
        (switchParams(target: .object(["branch": .string("refs/heads/feature"), "tip": .string("bbbbbbb")])), "target.tip"),
        (switchParams(target: .object(["branch": .string("refs/remotes/origin/feature"), "tip": .string(hashB)])), "target.branch"),
        (switchParams(target: .object(["remote": .string("refs/heads/feature"), "tip": .string(hashB)])), "target.remote"),
        (switchParams(target: .object(["create": .string("-x"), "start": .string(hashB)])), "target.create"),
        (switchParams(target: .object(["create": .string("a b"), "start": .string(hashB)])), "target.create"),
        (switchParams(target: .object(["create": .string("a..b"), "start": .string(hashB)])), "target.create"),
        (switchParams(target: .object(["create": .string("HEAD"), "start": .string(hashB)])), "target.create"),
        (switchParams(target: .object(["create": .string(""), "start": .string(hashB)])), "target.create"),
        (switchParams(target: .object(["create": .string("x")])), "target.start"),
        (switchParams(target: .object(["branch": .string("refs/heads/a"), "tip": .string(hashB), "remote": .string("refs/remotes/o/a")])), "target.remote"),
        (switchParams(target: .object(["tip": .string(hashB)])), "target"),
        (switchParams(target: .object(["remote": .string("refs/remotes/origin/x"), "tip": .string(hashB)]), pull: true), "pull"),
        (switchParams(target: .object(["create": .string("x"), "start": .string(hashB)]), pull: true), "pull"),
        (switchParams(extra: ["force": .bool(true)]), "force"),
        (["head": .object(["branch": .null, "commit": .string(hashA)]), "target": branchTarget, "pull": .bool(false)], "agentSession"),
    ] as [([String: JSONValue], String)])
    func switchBranchRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "switchBranch", params: params) } throws: { invalidField($0) == field }
    }

    @Test func createBranchDecodesItsShortNameUnderRefsHeadsAndItsStart() throws {
        #expect(try BridgeRequest.decode(kind: "createBranch", params: ["name": .string("feature/x"), "start": .string(hashA)])
            == .createBranch(name: RefName("refs/heads/feature/x"), start: CommitHash(hashA)))
    }

    @Test(arguments: [
        (["name": .string("-x"), "start": .string(hashA)], "name"),
        (["name": .string("HEAD"), "start": .string(hashA)], "name"),
        (["name": .string("x"), "start": .string("aaaaaaa")], "start"),
        (["name": .string("x"), "start": .string(hashA), "track": .bool(true)], "track"),
    ] as [([String: JSONValue], String)])
    func createBranchRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "createBranch", params: params) } throws: { invalidField($0) == field }
    }

    @Test func getBackDecodesTheWholeVersionFromADetachedHEAD() throws {
        let params = getBackParams(extra: ["head": .object(["commit": .string(hashA)]), "agentSession": .bool(true)])

        #expect(try BridgeRequest.decode(kind: "getBack", params: params) == .getBack(GetBackRequest(
            head: ShownHead(branch: nil, commit: try CommitHash(hashA)), source: try CommitHash(hashB), scope: .all, agentSession: true
        ), label: "“Draft intro”"))
    }

    @Test func getBackDecodesANullHEADAsTheUnbornHEADThePageShowed() throws {
        let params = getBackParams(extra: ["head": .null])

        #expect(try BridgeRequest.decode(kind: "getBack", params: params) == .getBack(GetBackRequest(
            head: nil, source: try CommitHash(hashB), scope: .all, agentSession: false
        ), label: "“Draft intro”"))
    }

    @Test func getBackDecodesAFile() throws {
        let request = try BridgeRequest.decode(kind: "getBack", params: getBackParams(extra: ["file": .string("docs/a b.md")]))

        #expect(request == .getBack(GetBackRequest(
            head: ShownHead(branch: try RefName("refs/heads/main"), commit: try CommitHash(hashA)), source: try CommitHash(hashB),
            scope: .file(try RepoPath("docs/a b.md")), agentSession: false
        ), label: "“Draft intro”"))
    }

    @Test func getBackTakesALabelOf200Characters() throws {
        let label = String(repeating: "é", count: 200)

        #expect(try BridgeRequest.decode(kind: "getBack", params: getBackParams(extra: ["label": .string(label)]))
            == .getBack(GetBackRequest(
                head: ShownHead(branch: try RefName("refs/heads/main"), commit: try CommitHash(hashA)), source: try CommitHash(hashB), scope: .all,
                agentSession: false
            ), label: label))
    }

    @Test(arguments: [
        (getBackParams(extra: ["label": .string("")]), "label"),
        (getBackParams(extra: ["label": .string(String(repeating: "a", count: 201))]), "label"),
        (getBackParams(extra: ["label": .null]), "label"),
        (getBackParams(extra: ["source": .string("bbbbbbb")]), "source"),
        (getBackParams(extra: ["head": .object(["branch": .string("refs/heads/main"), "commit": .string("aaaaaaa")])]), "head.commit"),
        (getBackParams(extra: ["head": .object(["branch": .string("refs/tags/v1"), "commit": .string(hashA)])]), "head.branch"),
        (getBackParams(extra: ["head": .object(["commit": .string(hashA), "detached": .bool(true)])]), "head.detached"),
        (getBackParams(extra: ["file": .string("/a")]), "file"),
        (getBackParams(extra: ["file": .string("../a")]), "file"),
        (getBackParams(extra: ["agentSession": .null]), "agentSession"),
        (getBackParams(extra: ["stash": .string("stash@{0}")]), "stash"),
    ] as [([String: JSONValue], String)])
    func getBackRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "getBack", params: params) } throws: { invalidField($0) == field }
    }

    @Test func undoGetBackDecodesItsID() throws {
        #expect(try BridgeRequest.decode(kind: "undoGetBack", params: ["undo": .string(undoID)]) == .undoGetBack(id: undoID))
    }

    @Test(arguments: [
        ([:], "undo"),
        (["undo": .number(1)], "undo"),
        (["undo": .string(undoID), "stash": .string("stash@{0}")], "stash"),
    ] as [([String: JSONValue], String)])
    func undoGetBackRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "undoGetBack", params: params) } throws: { invalidField($0) == field }
    }

    @Test func saveCopyDecodesAVersion() throws {
        #expect(try BridgeRequest.decode(kind: "saveCopy", params: saveCopyParams())
            == .saveCopy(commit: CommitHash(hashB), file: nil, name: "site-bbbbbbb.zip"))
    }

    @Test func saveCopyDecodesAFileWithANameOf255Bytes() throws {
        let name = String(repeating: "é", count: 127) + "x"

        #expect(try BridgeRequest.decode(kind: "saveCopy", params: saveCopyParams(name: name, extra: ["file": .string("img/logo.png")]))
            == .saveCopy(commit: CommitHash(hashB), file: RepoPath("img/logo.png"), name: name))
    }

    @Test(arguments: [
        (saveCopyParams(name: "a/b.zip"), "name"),
        (saveCopyParams(name: "a\u{0}b.zip"), "name"),
        (saveCopyParams(name: ""), "name"),
        (saveCopyParams(name: ".."), "name"),
        (saveCopyParams(name: String(repeating: "é", count: 128)), "name"),
        (saveCopyParams(extra: ["name": .null]), "name"),
        (saveCopyParams(extra: ["commit": .string("bbbbbbb")]), "commit"),
        (saveCopyParams(extra: ["file": .string("/etc/passwd")]), "file"),
        (saveCopyParams(extra: ["to": .string("/tmp/a.zip")]), "to"),
    ] as [([String: JSONValue], String)])
    func saveCopyRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "saveCopy", params: params) } throws: { invalidField($0) == field }
    }

    @Test func revealSavedDecodesItsID() throws {
        #expect(try BridgeRequest.decode(kind: "revealSaved", params: ["saved": .string(undoID)]) == .revealSaved(id: undoID))
    }

    @Test(arguments: [
        ([:], "saved"),
        (["saved": .bool(true)], "saved"),
        (["saved": .string(undoID), "path": .string("/tmp/a.zip")], "path"),
    ] as [([String: JSONValue], String)])
    func revealSavedRejectionsNameTheField(params: [String: JSONValue], field: String) {
        #expect { try BridgeRequest.decode(kind: "revealSaved", params: params) } throws: { invalidField($0) == field }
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

    @Test(arguments: [JSONValue.string("range"), .string("Work"), .number(1)])
    func anUnknownWorktreeOpenNamesOpen(open: JSONValue) {
        #expect { try BridgeRequest.decode(kind: "showWorktree", params: ["path": .string("/work/a"), "open": open]) } throws: { invalidField($0) == "open" }
    }

    @Test(arguments: [nil, JSONValue.number(7), .string("relative/path"), .string("/work/a\u{0}b")])
    func anInvalidRevealPathNamesThePath(path: JSONValue?) {
        let params: [String: JSONValue] = path.map { ["path": $0] } ?? [:]

        #expect { try BridgeRequest.decode(kind: "revealInFinder", params: params) } throws: { invalidField($0) == "path" }
    }

    @Test(arguments: [nil, JSONValue.string(String(hashA.prefix(7))), .string("HEAD"), .number(1)])
    func aMissingShortOrNonHashLinkCommitNamesTheCommit(commit: JSONValue?) {
        let params: [String: JSONValue] = commit.map { ["commit": $0] } ?? [:]

        #expect { try BridgeRequest.decode(kind: "link", params: params) } throws: { invalidField($0) == "commit" }
    }

    @Test(arguments: [
        (["lines": .object(["side": .string("new"), "start": .number(1), "end": .number(2)])], "lines"),
        (["base": .string(String(hashB.prefix(7)))], "base"),
        (["file": .string("a.txt"), "lines": .object(["side": .string("both"), "start": .number(1), "end": .number(2)])], "lines.side"),
        (["uncommitted": .bool(true)], "uncommitted"),
    ] as [([String: JSONValue], String)])
    func anInvalidLinkPlaceNamesItsField(extra: [String: JSONValue], field: String) {
        let params = ["commit": JSONValue.string(hashA)].merging(extra) { $1 }

        #expect { try BridgeRequest.decode(kind: "link", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [0, 31])
    func aContextMenuWithoutItemsOrWithMoreThan30NamesTheItems(count: Int) {
        let items = (0..<count).map { menuItem(id: "item-\($0)") }

        #expect { try BridgeRequest.decode(kind: "contextMenu", params: menuParams(items: .array(items))) } throws: { invalidField($0) == "items" }
    }

    @Test(arguments: [nil, menuItem(id: "a")])
    func missingOrNonArrayItemsNameTheItems(items: JSONValue?) {
        var params = menuParams()
        params["items"] = items

        #expect { try BridgeRequest.decode(kind: "contextMenu", params: params) } throws: { invalidField($0) == "items" }
    }

    @Test func aNonObjectItemNamesTheItem() {
        #expect { try BridgeRequest.decode(kind: "contextMenu", params: menuParams(items: .array([.string("a")]))) } throws: { invalidField($0) == "items[0]" }
    }

    @Test func aContextMenuWithADuplicateIdNamesTheSecond() {
        let items: JSONValue = .array([menuItem(id: "copy"), .object(["separator": .bool(true)]), menuItem(id: "copy")])

        #expect { try BridgeRequest.decode(kind: "contextMenu", params: menuParams(items: items)) } throws: { invalidField($0) == "items[2].id" }
    }

    @Test(arguments: [
        (menuItem(title: ""), "items[0].title"), (menuItem(title: String(repeating: "t", count: 201)), "items[0].title"),
        (.object(["id": .string("a")]), "items[0].title"), (menuItem(id: ""), "items[0].id"), (menuItem(id: String(repeating: "i", count: 101)), "items[0].id"),
        (.object(["title": .string("A")]), "items[0].id"), (menuItem(extra: ["enabled": .string("yes")]), "items[0].enabled"),
        (menuItem(extra: ["action": .string("copy")]), "items[0].action"), (.object(["separator": .bool(true), "id": .string("a")]), "items[0].id"),
        (.object(["separator": .bool(false)]), "items[0].separator"), (menuItem(extra: ["shortcut": .string("copy")]), "items[0].shortcut"),
        (menuItem(extra: ["shortcut": .bool(true)]), "items[0].shortcut"), (.object(["copy": .bool(false)]), "items[0].copy"),
        (.object(["copy": .bool(true), "id": .string("a")]), "items[0].id"),
    ])
    func anInvalidMenuItemNamesItsField(item: JSONValue, field: String) {
        #expect { try BridgeRequest.decode(kind: "contextMenu", params: menuParams(items: .array([item]))) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [("x", nil), ("y", nil), ("x", JSONValue.number(-1)), ("y", .number(-0.5)), ("x", .string("10"))])
    func aMissingNegativeOrNonNumericCoordinateNamesIt(field: String, value: JSONValue?) {
        var params = menuParams()
        params[field] = value

        #expect { try BridgeRequest.decode(kind: "contextMenu", params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [nil, JSONValue.string("true"), .number(1)])
    func aMissingOrNonBooleanFullNamesFull(full: JSONValue?) {
        let params: [String: JSONValue] = full.map { ["full": $0] } ?? [:]

        #expect { try BridgeRequest.decode(kind: "worktrees", params: params) } throws: { invalidField($0) == "full" }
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
