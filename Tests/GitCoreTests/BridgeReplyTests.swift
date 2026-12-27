import Foundation
import Testing
@testable import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
private let repo = URL(fileURLWithPath: "/tmp/repo")

@Suite struct BridgeReplyTests {
    @Test func aGitResponseRepliesWithItsOutputsAndLimit() {
        let reply = BridgeReply.git(GitResponse(outputs: ["log": "abc\u{0}"], limit: 50_000))

        #expect(reply.json == .object(["ok": .bool(true), "data": .object(["log": .string("abc\u{0}"), "limit": .number(50_000)])]))
    }

    @Test func sitePicturesReplyWithEachAddressItsTimeInSecondsAndItsCutWidths() throws {
        let version = try CommitHash(hashA)
        let reply = BridgeReply.sitePictures([
            SitePicture(version: version, address: "/", takenAt: Date(timeIntervalSince1970: 1_766_160_000), cut: []),
            SitePicture(version: version, address: "/about", takenAt: Date(timeIntervalSince1970: 1_766_160_004), cut: [390]),
        ])

        #expect(reply == .success(["pictures": .array([
            .object(["address": .string("/"), "takenAt": .number(1_766_160_000), "cut": .array([])]),
            .object(["address": .string("/about"), "takenAt": .number(1_766_160_004), "cut": .array([.number(390)])]),
        ])]))
    }

    @Test func aServerThatCantStartAndThatHeresDidntStartRepliesWithANullLaunchAndRun() {
        let server = SiteServer(name: nil, origin: ServerOrigin(localPort: 3000), state: .notRunning, place: nil, instance: nil, attaches: false)

        #expect(BridgeReply.servers([(server, nil, nil)], problem: "A problem.") == .success([
            "servers": .array([.object([
                "name": .null, "origin": .string("http://localhost:3000"), "state": .string("notRunning"), "place": .null, "html": .null,
                "instance": .null, "launch": .null, "run": .null,
            ])]),
            "problem": .string("A problem."),
        ]))
    }

    @Test(arguments: [(nil, .running, .null), ("It ended with exit code 1", .failed, .string("It ended with exit code 1"))]
        as [(String?, SiteServerRun.Phase, JSONValue)])
    func aServerHeresStartedRepliesWithItsCommandAndItsRun(reason: String?, phase: SiteServerRun.Phase, coded: JSONValue) throws {
        let id = try #require(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        let command = LaunchCommand(program: "npm", arguments: ["run", "my dev"], folder: "apps/web", environment: ["A": "1"], fixedPort: false)
        let launch = LaunchServer(name: "web", origin: ServerOrigin(localPort: 3000), attaches: false, entry: 2, command: command)
        let server = SiteServer(
            name: "web", origin: ServerOrigin(localPort: 5173), state: .running, place: "apps/web", instance: "7:70", attaches: false, launch: launch, run: id
        )

        let reply = BridgeReply.servers([(server, true, SiteServerRun(id: id, phase: phase, output: "ready", reason: reason))], problem: nil)

        #expect(reply == .success([
            "servers": .array([.object([
                "name": .string("web"), "origin": .string("http://localhost:5173"), "state": .string("running"), "place": .string("apps/web"),
                "html": .bool(true), "instance": .string("7:70"),
                "launch": .object(["entry": .number(2), "command": .string("A=1 npm run 'my dev'"), "folder": .string("apps/web")]),
                "run": .object([
                    "id": .string("6F9619FF-8B86-D011-B42D-00C04FC964FF"), "phase": .string(phase.rawValue), "output": .string("ready"), "reason": coded,
                ]),
            ])]),
            "problem": .null,
        ]))
    }

    @Test func aResponseWithoutALimitHasNoLimit() {
        let reply = BridgeReply.git(GitResponse(outputs: ["show": "x"]))

        #expect(reply.json == .object(["ok": .bool(true), "data": .object(["show": .string("x")])]))
    }

    @Test(arguments: [
        (GitError.invalidRequest(field: "hash", reason: "is missing"), "invalidRequest"),
        (GitError.gitNotFound(searched: ["/usr/bin/git"]), "gitNotFound"),
        (GitError.developerToolsMissing, "developerToolsMissing"),
        (GitError.notARepository(path: "/tmp"), "notARepository"),
        (GitError.bareRepository(path: "/tmp/a.git"), "bareRepository"),
        (GitError.timeout, "timeout"),
        (GitError.outputTooLarge, "outputTooLarge"),
        (GitError.failed(exitCode: 128, stderr: "fatal: bad revision"), "gitFailed"),
        (GitError.contentsNotDownloaded, "contentsNotDownloaded"),
        (GitError.folderTooBig(path: "/Users/me/Book"), "folderTooBig"),
        (GitError.folderHistoryMissing(path: "/Users/me/Versions/a.git"), "folderHistoryMissing"),
        (GitError.imageGone(path: "/Users/me/notes/a-1.png"), "imageGone"),
    ])
    func anErrorRepliesWithItsCode(error: GitError, code: String) {
        guard case .object(let reply) = BridgeReply(error).json, case .object(let detail) = reply["error"] else {
            Issue.record("expected an error object")
            return
        }

        #expect(reply["ok"] == .bool(false))
        #expect(detail["code"] == .string(code))
    }

    @Test func aFailedCommandsMessageIsItsStderr() {
        #expect(BridgeReply(.failed(exitCode: 128, stderr: "fatal: bad revision")) == .failure(code: "gitFailed", message: "fatal: bad revision"))
    }

    @Test func contentsNotDownloadedSaysTheyNeedDownloadingFromTheRemote() {
        #expect(BridgeReply(.contentsNotDownloaded) == .failure(
            code: "contentsNotDownloaded", message: "This partial clone doesn't have these files' contents yet; they need downloading from its remote."
        ))
    }

    @Test func aFolderTooBigNamesTheFolderAndTheLimits() {
        #expect(BridgeReply(.folderTooBig(path: "/Users/me/My Book")) == .failure(
            code: "folderTooBig", message: "“My Book” has too many files for Heres to keep versions of: over 20,000 files or 2 GB."
        ))
    }

    @Test func aMissingHistoryNamesItsPath() {
        #expect(BridgeReply(.folderHistoryMissing(path: "/Users/me/Versions/a.git")) == .failure(
            code: "folderHistoryMissing", message: "The history Heres kept of this folder is gone: /Users/me/Versions/a.git was deleted."
        ))
    }

    @Test func aGoneImageNamesItsPath() {
        #expect(BridgeReply(.imageGone(path: "/Users/me/notes/a-1.png")) == .failure(
            code: "imageGone", message: "The picture is gone: /Users/me/notes/a-1.png was deleted."
        ))
    }

    @Test func theRepoInfoHasWhetherItIsARepositoryOrAFoldersHistoryWithoutTheGitDirs() {
        let info = RepoInfo(
            root: "/Users/me/Book", name: "Book", gitDir: "/v/a.git", commonDir: "/v/a.git", objectFormat: "sha1", isShallow: false, hasCommits: false,
            history: "heres"
        )

        #expect(BridgeReply.repoInfo(info) == .success([
            "root": .string("/Users/me/Book"), "name": .string("Book"), "objectFormat": .string("sha1"), "isShallow": .bool(false),
            "hasCommits": .bool(false), "history": .string("heres"),
        ]))
    }

    @Test func aNavigationToACommitHasOnlyTheCommit() throws {
        let reply = BridgeReply.navigation(try OpenTarget(folder: repo, commit: CommitHash(hashA), file: nil))

        #expect(reply == .success(["commit": .string(hashA)]))
    }

    @Test func aNavigationToLinesHasTheirSideStartAndEnd() throws {
        let reply = BridgeReply.navigation(
            try OpenTarget(folder: repo, commit: CommitHash(hashA), file: RepoPath("src/a.txt"), lines: LineRange(side: .old, start: 40, end: 58)))

        #expect(reply.json == .object(["ok": .bool(true), "data": .object([
            "commit": .string(hashA), "file": .string("src/a.txt"),
            "lines": .object(["side": .string("old"), "start": .number(40), "end": .number(58)]),
        ])]))
    }

    @Test func aNavigationToTheUncommittedChangesHasUncommittedInPlaceOfACommit() throws {
        let reply = BridgeReply.navigation(try OpenTarget(folder: repo, commit: nil, uncommitted: true, file: nil))

        #expect(reply == .success(["uncommitted": .bool(true)]))
    }

    @Test func aNavigationToUncommittedLinesHasTheFileAndLines() throws {
        let reply = BridgeReply.navigation(
            try OpenTarget(folder: repo, commit: nil, uncommitted: true, file: RepoPath("src/a.txt"), lines: LineRange(side: .new, start: 2, end: 3)))

        #expect(reply == .success([
            "uncommitted": .bool(true), "file": .string("src/a.txt"),
            "lines": .object(["side": .string("new"), "start": .number(2), "end": .number(3)]),
        ]))
    }

    @Test func aNavigationToACommitRangeHasTheCommitAndBase() throws {
        let reply = BridgeReply.navigation(try OpenTarget(folder: repo, commit: CommitHash(hashA), base: CommitHash(hashB), file: RepoPath("a.txt")))

        #expect(reply == .success(["commit": .string(hashA), "base": .string(hashB), "file": .string("a.txt")]))
    }

    @Test func aNoteSetsReplyHoldsItsCodedFormUnderNotes() throws {
        let set = try NoteSet(title: "Tour", notes: [
            Note(anchor: NoteAnchor(commit: CommitHash(hashA), uncommitted: false, base: nil, file: nil, lines: nil), text: "First."),
            Note(anchor: NoteAnchor(commit: nil, uncommitted: true, base: CommitHash(hashB), file: RepoPath("a.txt"), lines: nil), text: "Second."),
        ])

        let coded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(set))
        #expect(BridgeReply.notes(set).json == .object(["ok": .bool(true), "data": .object(["notes": coded])]))
    }

    @Test func noRepliesReplyWithAnEmptyList() {
        #expect(BridgeReply.replies([]).json == .object(["ok": .bool(true), "data": .object(["replies": .array([])])]))
    }

    @Test func repliesReplyWithEachBatchInOrderWithoutAVersion() throws {
        let first = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!, second = UUID(uuidString: "1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5")!
        let batches = try [
            ReviewReplies(review: first, replies: [
                ReviewReplies.Reply(comment: 2, reply: ReviewReply(text: "Renamed it.", addressed: true)),
                ReviewReplies.Reply(comment: 1, reply: ReviewReply(text: "It's needed.", addressed: false)),
            ]),
            ReviewReplies(review: second, replies: [ReviewReplies.Reply(comment: 1, reply: ReviewReply(text: "Done.", addressed: true))]),
        ]

        #expect(BridgeReply.replies(batches) == .success(["replies": .array([
            .object([
                "review": .string("8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F"),
                "replies": .array([
                    .object(["comment": .number(2), "text": .string("Renamed it."), "addressed": .bool(true)]),
                    .object(["comment": .number(1), "text": .string("It's needed."), "addressed": .bool(false)]),
                ]),
            ]),
            .object([
                "review": .string("1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5"),
                "replies": .array([.object(["comment": .number(1), "text": .string("Done."), "addressed": .bool(true)])]),
            ]),
        ])]))
    }

    @Test func aNavigationToAWorkingTreeRangeHasUncommittedAndTheBase() throws {
        let reply = BridgeReply.navigation(try OpenTarget(folder: repo, commit: nil, uncommitted: true, base: CommitHash(hashB), file: nil))

        #expect(reply == .success(["uncommitted": .bool(true), "base": .string(hashB)]))
    }

    @Test func aCancelledSwitchRepliesThatItDidntSwitch() {
        #expect(BridgeReply.switchBranch(nil) == .success(["switched": .bool(false)]))
    }

    @Test func aPlainSwitchRepliesWithTheBranchOnly() throws {
        #expect(BridgeReply.switchBranch(SwitchResult(branch: try RefName("refs/heads/feature")))
            == .success(["switched": .bool(true), "branch": .string("refs/heads/feature")]))
    }

    @Test func aSwitchThatRestoredItsStashRepliesWithRestored() throws {
        #expect(BridgeReply.switchBranch(SwitchResult(branch: try RefName("refs/heads/feature"), stash: .restored))
            == .success(["switched": .bool(true), "branch": .string("refs/heads/feature"), "stash": .object(["restored": .bool(true)])]))
    }

    @Test func aSwitchThatKeptItsStashRepliesWithItsNameAndGitsMessage() throws {
        let result = SwitchResult(branch: try RefName("refs/heads/feature"), stash: .kept(name: "stash@{0}", gitMessage: "Index was not unstashed."))

        #expect(BridgeReply.switchBranch(result) == .success([
            "switched": .bool(true), "branch": .string("refs/heads/feature"),
            "stash": .object(["restored": .bool(false), "name": .string("stash@{0}"), "message": .string("Index was not unstashed.")]),
        ]))
    }

    @Test func aSwitchWithAPullErrorAndAHookErrorRepliesWithBoth() throws {
        let result = SwitchResult(branch: try RefName("refs/heads/main"), pullError: "Not possible to fast-forward.", hookError: "hook failed")

        #expect(BridgeReply.switchBranch(result) == .success([
            "switched": .bool(true), "branch": .string("refs/heads/main"),
            "pullError": .string("Not possible to fast-forward."), "hookError": .string("hook failed"),
        ]))
    }

    @Test func aCancelledGetBackRepliesNotGotBack() {
        #expect(BridgeReply.getBack(nil) == .success(["gotBack": .bool(false)]))
    }

    @Test func aGetBackWithoutChangesRepliesWithANullStashAndItsUndo() {
        #expect(BridgeReply.getBack((stash: nil, undo: "U1")) == .success(["gotBack": .bool(true), "stash": .null, "undo": .string("U1")]))
    }

    @Test func aGetBackThatSetChangesAsideRepliesWithTheStashsName() {
        #expect(BridgeReply.getBack((stash: "stash@{0}", undo: "U1"))
            == .success(["gotBack": .bool(true), "stash": .string("stash@{0}"), "undo": .string("U1")]))
    }

    @Test func aGetBackKeepingTheFilesAsVersionsRepliesWithTheTimeOfTheVersionBefore() {
        #expect(BridgeReply.getBack((stash: nil, undo: "U1"), before: Date(timeIntervalSince1970: 1_800_000_600))
            == .success(["gotBack": .bool(true), "stash": .null, "undo": .string("U1"), "before": .number(1_800_000_600)]))
    }

    @Test func aGetBackThatLeftTheFilesAsTheyWereRepliesWithANullUndo() {
        #expect(BridgeReply.getBack((stash: nil, undo: nil), before: Date(timeIntervalSince1970: 1_800_000_060))
            == .success(["gotBack": .bool(true), "stash": .null, "undo": .null, "before": .number(1_800_000_060)]))
    }

    @Test func anUndoWithoutAStashRepliesWithANullStash() {
        #expect(BridgeReply.undoGetBack(nil) == .success(["stash": .null]))
    }

    @Test func anUndoThatRestoredItsStashRepliesWithRestored() {
        #expect(BridgeReply.undoGetBack(.restored) == .success(["stash": .object(["restored": .bool(true)])]))
    }

    @Test func anUndoThatKeptItsStashRepliesWithItsNameAndGitsMessage() {
        #expect(BridgeReply.undoGetBack(.kept(name: "stash@{0}", gitMessage: "CONFLICT (content): a.txt")) == .success([
            "stash": .object(["restored": .bool(false), "name": .string("stash@{0}"), "message": .string("CONFLICT (content): a.txt")]),
        ]))
    }

    @Test func aCancelledSaveCopyRepliesWithANullSaved() {
        #expect(BridgeReply.saveCopy(nil) == .success(["saved": .null]))
    }

    @Test func aSaveCopyRepliesWithItsIDAndTheNameWritten() {
        #expect(BridgeReply.saveCopy((id: "S1", name: "site 2.zip")) == .success(["saved": .string("S1"), "name": .string("site 2.zip")]))
    }

    @Test func aCleanUpRepliesWithEachItemAndItsErrorInTheRequestsOrder() throws {
        let request = CleanupRequest(
            worktrees: [WorktreeTarget(path: "/work/b", head: nil), WorktreeTarget(path: "/work/a", head: try CommitHash(hashA))],
            branches: [try BranchTarget(name: RefName("refs/heads/x"), tip: CommitHash(hashB))]
        )

        let reply = BridgeReply.cleanUp(request, CleanupResult(worktrees: [nil, "a is locked."], branches: [nil]))

        #expect(reply == .success([
            "worktrees": .array([
                .object(["path": .string("/work/b"), "error": .null]), .object(["path": .string("/work/a"), "error": .string("a is locked.")]),
            ]),
            "branches": .array([.object(["name": .string("refs/heads/x"), "tip": .string(hashB), "error": .null])]),
        ]))
    }
}

private let noteCommonDir = "/tmp/heres-bridge-reply-tests/PetCover/.git"
private let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 8)
private let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 2, count: 4)
private let firstSet = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
private let secondSet = UUID(uuidString: "66666666-7777-8888-9999-AAAAAAAAAAAA")!

private struct NoteStore {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-reply-notes-\(UUID().uuidString)", isDirectory: true)

    var folder: URL { VersionNotes.folder(besides: directory.appendingPathComponent("selection.json")) }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    func commitFolder(_ commit: String) -> URL {
        VersionNotes.repositoryFolder(commonDir: noteCommonDir, in: folder).appendingPathComponent(commit, isDirectory: true)
    }

    func keep(id: UUID, commit: String = hashA, time: TimeInterval, title: String?, notes: [VersionNote], images: [Int: Data] = [:]) throws {
        let set = try VersionNoteSet(
            id: id, repository: noteCommonDir, commit: CommitHash(commit), time: Date(timeIntervalSince1970: time), title: title, notes: notes)
        try VersionNotes.keep(set, images: images, in: folder)
    }

    func keepBoth() throws {
        try keep(id: firstSet, time: 200, title: "Renewal reminder", notes: [
            VersionNote(file: nil, lines: nil, text: "The reminder screen.", image: .png),
            VersionNote(file: RepoPath("server/reminders.py"), lines: LineRange(side: .new, start: 40, end: 52), text: "An email.", image: nil),
        ], images: [0: pngBytes])
        try keep(id: secondSet, time: 100, title: nil, notes: [
            VersionNote(file: RepoPath("app/de.json"), lines: nil, text: "German.", image: .jpeg),
        ], images: [0: jpegBytes])
    }
}

@Suite struct VersionNotesReplyTests {
    @Test func marksCountEachCommitsNotesImagesAndUnreadableSets() throws {
        let store = NoteStore()
        defer { store.remove() }
        try store.keepBoth()
        try store.keep(id: UUID(), commit: hashB, time: 1, title: nil, notes: [VersionNote(file: nil, lines: nil, text: "x", image: nil)])
        try Data("{".utf8).write(to: store.commitFolder(hashB).appendingPathComponent("\(firstSet.uuidString).json"))

        #expect(BridgeReply.versionNotes(.marks, commonDir: noteCommonDir, in: store.folder) == .success(["marks": .array([
            .object(["commit": .string(hashA), "notes": .number(3), "images": .number(2), "unreadable": .number(0)]),
            .object(["commit": .string(hashB), "notes": .number(1), "images": .number(0), "unreadable": .number(1)]),
        ])]))
    }

    @Test func aRepositoryWithoutAFolderHasNoMarksOrSets() throws {
        let store = NoteStore()

        #expect(BridgeReply.versionNotes(.marks, commonDir: noteCommonDir, in: store.folder) == .success(["marks": .array([])]))
        #expect(BridgeReply.versionNotes(.sets(try CommitHash(hashA)), commonDir: noteCommonDir, in: store.folder) == .success(["sets": .array([])]))
    }

    @Test func setsAreOldestFirstWithTitlesFilesLinesAndImagesOnlyWhenPresent() throws {
        let store = NoteStore()
        defer { store.remove() }
        try store.keepBoth()

        #expect(BridgeReply.versionNotes(.sets(try CommitHash(hashA)), commonDir: noteCommonDir, in: store.folder) == .success(["sets": .array([
            .object(["id": .string(secondSet.uuidString), "time": .number(100), "notes": .array([
                .object(["file": .string("app/de.json"), "text": .string("German."), "image": .object([
                    "name": .string("\(secondSet.uuidString)-1.jpg"), "type": .string("image/jpeg"), "size": .number(Double(jpegBytes.count)),
                ])]),
            ])]),
            .object(["id": .string(firstSet.uuidString), "time": .number(200), "title": .string("Renewal reminder"), "notes": .array([
                .object(["text": .string("The reminder screen."), "image": .object([
                    "name": .string("\(firstSet.uuidString)-1.png"), "type": .string("image/png"), "size": .number(Double(pngBytes.count)),
                ])]),
                .object([
                    "file": .string("server/reminders.py"), "lines": .object(["side": .string("new"), "start": .number(40), "end": .number(52)]),
                    "text": .string("An email."),
                ]),
            ])]),
        ])]))
    }

    @Test func anUnreadableSetGivesItsIDAndMessage() throws {
        let store = NoteStore()
        defer { store.remove() }
        let file = store.commitFolder(hashA).appendingPathComponent("\(firstSet.uuidString).json")
        try FileManager.default.createDirectory(at: store.commitFolder(hashA), withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: file)

        #expect(BridgeReply.versionNotes(.sets(try CommitHash(hashA)), commonDir: noteCommonDir, in: store.folder) == .success(["sets": .array([
            .object(["id": .string(firstSet.uuidString), "error": .string("\(file.path) isn't a JSON object")]),
        ])]))
    }

    @Test func anImageRepliesWithItsTypeAndBase64Content() throws {
        let store = NoteStore()
        defer { store.remove() }
        try store.keepBoth()

        let request = VersionNotesRequest.image(commit: try CommitHash(hashA), set: secondSet, name: "\(secondSet.uuidString)-1.jpg")
        #expect(BridgeReply.versionNotes(request, commonDir: noteCommonDir, in: store.folder) == .success([
            "type": .string("image/jpeg"), "content": .string(jpegBytes.base64EncodedString()),
        ]))
    }

    @Test func aDeletedImageFailsWithImageGone() throws {
        let store = NoteStore()
        defer { store.remove() }
        try store.keepBoth()
        let file = store.commitFolder(hashA).appendingPathComponent("\(firstSet.uuidString)-1.png")
        try FileManager.default.removeItem(at: file)

        let request = VersionNotesRequest.image(commit: try CommitHash(hashA), set: firstSet, name: "\(firstSet.uuidString)-1.png")
        #expect(BridgeReply.versionNotes(request, commonDir: noteCommonDir, in: store.folder) == BridgeReply(.imageGone(path: file.path)))
    }

    @Test func anImageNoSetNamesFailsAsAnInvalidRequest() throws {
        let store = NoteStore()
        defer { store.remove() }
        try store.keepBoth()

        let request = VersionNotesRequest.image(commit: try CommitHash(hashA), set: firstSet, name: "\(firstSet.uuidString)-2.png")
        guard case .failure(let code, _) = BridgeReply.versionNotes(request, commonDir: noteCommonDir, in: store.folder) else {
            Issue.record("expected a failure")
            return
        }
        #expect(code == "invalidRequest")
    }
}
