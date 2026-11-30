import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

private func invalidField(_ error: any Error) -> String? {
    guard case GitError.invalidRequest(field: let field, reason: _) = error else { return nil }
    return field
}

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

    @Test func blobsDecode() throws {
        #expect(try BridgeRequest.decode(kind: "blobs", params: ["ids": [hashA, hashB]]) == .git(.blobs([CommitHash(hashA), CommitHash(hashB)])))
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

    @Test func anUnknownKindNamesTheKind() {
        #expect { try BridgeRequest.decode(kind: "push", params: [:]) } throws: { invalidField($0) == "kind" }
    }

    @Test(arguments: [("commit", "hash"), ("log", "scope"), ("changes", "parent"), ("fileDiff", "path"), ("blobs", "ids"), ("copyText", "text")])
    func aMissingParamNamesTheField(kind: String, field: String) {
        var params: [String: Any] = ["hash": hashA, "scope": "all", "parent": hashB, "path": "README.md", "ids": [hashA], "text": "x"]
        params[field] = nil

        #expect { try BridgeRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test func aWrongTypeNamesTheField() {
        #expect { try BridgeRequest.decode(kind: "commit", params: ["hash": 42]) } throws: { invalidField($0) == "hash" }
    }

    @Test func aWrongTypedIdNamesTheIds() {
        #expect { try BridgeRequest.decode(kind: "blobs", params: ["ids": [hashA, 7]]) } throws: { invalidField($0) == "ids" }
    }

    @Test func aWrongTypedPrefsObjectNamesTheField() {
        #expect { try BridgeRequest.decode(kind: "setPrefs", params: ["global": "split"]) } throws: { invalidField($0) == "global" }
    }

    @Test(arguments: [("commit", "hash"), ("changes", "parent"), ("blobs", "ids")])
    func anInvalidHashNamesTheField(kind: String, field: String) {
        var params: [String: Any] = ["hash": hashA, "parent": hashB, "ids": [hashA]]
        params[field] = field == "ids" ? ["HEAD"] : "HEAD"

        #expect { try BridgeRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: ["main", "refs/notes/commits", "--all"])
    func aScopeOutsideTheAllowedRefsNamesTheScope(scope: String) {
        #expect { try BridgeRequest.decode(kind: "log", params: ["scope": scope]) } throws: { invalidField($0) == "scope" }
    }

    @Test func anAbsoluteOldPathNamesTheOldPath() {
        #expect {
            try BridgeRequest.decode(kind: "fileDiff", params: ["hash": hashA, "parent": hashB, "path": "a.txt", "oldPath": "/etc/passwd"])
        } throws: { invalidField($0) == "oldPath" }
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
