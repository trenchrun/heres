import Foundation
import GitCore
import os
import RepoBuilder
import Testing
@testable import heres_cli

@Suite(ToolsRepo.Scope()) struct MCPToolsTests {
    @Test func openHandsOverACommitWithAFileAndLinesAndBringsHeresForward() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(MCPTool.open, ["commit": "HEAD", "file": "a.txt", "lines": "2-3"], repo.environment(handoffs))

        #expect(outcome == .result(text: "Opened in Heres.", isError: false))
        let expected = try OpenTarget(folder: repo.root, commit: repo.edit, file: RepoPath("a.txt"), lines: LineRange(side: .new, start: 2, end: 3))
        #expect(await handoffs.opened == [Handoff(url: expected.url, activates: true)])
    }

    @Test(arguments: [
        (JSONValue.object([:]), "repository"), (["uncommitted": true], "uncommitted"),
        (["base": "main", "commit": "feature", "mergeBase": true], "range"),
    ] as [(JSONValue, String)])
    func openHandsOverEachPlace(arguments: JSONValue, place: String) async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        _ = await call(MCPTool.open, arguments, repo.environment(handoffs))

        let expected = switch place {
        case "repository": try OpenTarget(folder: repo.root, commit: nil, file: nil)
        case "uncommitted": try OpenTarget(folder: repo.root, commit: nil, uncommitted: true, file: nil)
        default: try OpenTarget(folder: repo.root, commit: repo.feature, base: repo.initial, file: nil)
        }
        #expect(await handoffs.opened == [Handoff(url: expected.url, activates: true)])
    }

    @Test func openInTheBackgroundDoesntBringHeresForward() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        _ = await call(MCPTool.open, ["commit": "HEAD", "background": true], repo.environment(handoffs))

        let expected = try OpenTarget(folder: repo.root, commit: repo.edit, file: nil, background: true)
        #expect(await handoffs.opened == [Handoff(url: expected.url, activates: false)])
    }

    @Test func aRepoIsReadFromTheDefaultFolderWhichIsUsedWithoutOne() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        _ = await call(MCPTool.open, ["repo": "repo/src"], repo.environment(handoffs, defaultFolder: repo.directory))
        _ = await call(MCPTool.open, [:], repo.environment(handoffs, defaultFolder: repo.root.appendingPathComponent("src")))

        let expected = try OpenTarget(folder: repo.root, commit: nil, file: nil).url
        #expect(await handoffs.opened == [Handoff(url: expected, activates: true), Handoff(url: expected, activates: true)])
    }

    @Test func aFolderOutsideARepositoryFailsWithTheCLIsMessage() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(MCPTool.open, [:], repo.environment(handoffs, defaultFolder: repo.directory))

        #expect(outcome == .result(text: "\(repo.directory.path) isn't in a Git repository.", isError: true))
        #expect(await handoffs.opened.isEmpty)
    }

    @Test func aRevisionNamingNoCommitFailsWithTheCLIsMessage() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(MCPTool.open, ["commit": "nope"], repo.environment(handoffs))

        #expect(outcome == .result(text: "nope doesn't name a commit in repo.", isError: true))
        #expect(await handoffs.opened.isEmpty)
    }

    @Test(arguments: [
        (JSONValue.object(["file": "a.txt"]), "file: requires commit or uncommitted"),
        (["commit": "HEAD", "lines": "3"], "lines: requires file"),
        (["commit": "HEAD", "background": "yes"], "background: expected true or false"),
        (["repo": 5], "repo: expected a string"),
        (["colour": "red"],
         "colour: isn't a key of open's arguments, which takes repo, commit, uncommitted, base, mergeBase, file, lines, side and background"),
    ] as [(JSONValue, String)])
    func anArgumentMistakeIsNamed(arguments: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(MCPTool.open, arguments, repo.environment(handoffs))

        #expect(outcome == .result(text: message, isError: true))
        #expect(await handoffs.opened.isEmpty)
    }

    @Test func linkReturnsEachTargetsURLInOrderWithoutOpeningHeres() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()
        let targets: JSONValue = .array([
            ["commit": "HEAD"], ["base": "main", "commit": "feature", "mergeBase": true, "file": "b.txt", "lines": "1", "side": "old"], [:],
        ])

        let outcome = await call(MCPTool.link, ["targets": targets], repo.environment(handoffs))

        let expected = try [
            OpenTarget(folder: repo.root, commit: repo.edit, file: nil),
            OpenTarget(folder: repo.root, commit: repo.feature, base: repo.initial, file: RepoPath("b.txt"), lines: LineRange(side: .old, start: 1, end: 1)),
            OpenTarget(folder: repo.root, commit: nil, file: nil),
        ]
        #expect(outcome == .result(text: expected.map(\.url.absoluteString).joined(separator: "\n"), isError: false))
        #expect(await handoffs.opened.isEmpty)
    }

    @Test func aCancelledCallStillFinishesAsAtTheEndOfInput() async throws {
        let repo = try ToolsRepo.require()
        let task = Task { await call(MCPTool.link, ["targets": .array([["commit": "HEAD"]])], repo.environment(Handoffs())) }

        task.cancel()

        let expected = try OpenTarget(folder: repo.root, commit: repo.edit, file: nil)
        #expect(await task.value == .result(text: expected.url.absoluteString, isError: false))
    }

    @Test(arguments: [
        (JSONValue.array([["commit": "HEAD"], ["uncommitted": true]]), "targets[1]: uncommitted changes get no links, since their lines move"),
        (.array([]), "targets: expected 1 to 100 targets, not 0"),
        (.array(Array(repeating: ["commit": "HEAD"] as JSONValue, count: 101)), "targets: expected 1 to 100 targets, not 101"),
        (.array([["commit": "HEAD", "text": "t"]]), "targets[0].text: isn't a key of a target, which takes commit, base, mergeBase, file, lines and side"),
        (.object(["commit": "HEAD"]), "targets: expected an array of places"),
    ] as [(JSONValue, String)])
    func aLinkTargetMistakeIsNamed(targets: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.link, ["targets": targets], repo.environment(Handoffs()))

        #expect(outcome == .result(text: message, isError: true))
    }

    @Test func showNotesWritesTheSetBesideTheStateFileAndHandsOverItsURL() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()
        let notes: JSONValue = .array([["commit": "HEAD", "file": "a.txt", "lines": "2", "text": "Changed."], ["uncommitted": true, "text": "Pending."]])

        let environment = repo.environment(handoffs)

        let outcome = await call(MCPTool.showNotes, ["title": "Tour", "notes": notes], environment)

        #expect(outcome == .result(text: "Sent 2 notes to Heres.", isError: false))
        let opened = try #require(await handoffs.opened.first)
        let id = try #require(try OpenTarget(url: opened.url).notes)
        #expect(opened == Handoff(url: try OpenTarget(folder: repo.root, commit: nil, file: nil, notes: id).url, activates: true))
        #expect(try NoteSet.take(id, from: NoteSet.folder(besides: environment.stateFile)) == NoteSet(title: "Tour", notes: [
            Note(anchor: NoteAnchor(commit: repo.edit, uncommitted: false, base: nil, file: RepoPath("a.txt"), lines: LineRange(side: .new, start: 2, end: 2)),
                 text: "Changed."),
            Note(anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: nil, lines: nil), text: "Pending."),
        ]))
    }

    @Test func showNotesDiscardsTheSetWhenTheHandoffFails() async throws {
        let repo = try ToolsRepo.require()
        let environment = repo.environment { _, _ throws(CLIError) in throw CLIError("Heres couldn't be opened: test") }

        let outcome = await call(MCPTool.showNotes, ["notes": .array([["commit": "HEAD", "text": "t"]])], environment)

        #expect(outcome == .result(text: "Heres couldn't be opened: test", isError: true))
        #expect(try FileManager.default.contentsOfDirectory(atPath: NoteSet.folder(besides: environment.stateFile).path).isEmpty)
    }

    @Test(arguments: [
        (JSONValue.object(["notes": .array([["commit": "HEAD"]])]), "notes[0].text: is missing"),
        (["notes": .array([["commit": "HEAD", "text": "t"]]), "background": 1], "background: expected true or false"),
        (["title": "T"], "notes: is missing"),
        (["notes": .array([["commit": "HEAD", "text": "t"]]), "author": "me"],
         "author: isn't a key of show_notes' arguments, which takes repo, background, title and notes"),
    ] as [(JSONValue, String)])
    func aShowNotesMistakeIsNamed(arguments: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(MCPTool.showNotes, arguments, repo.environment(handoffs))

        #expect(outcome == .result(text: message, isError: true))
        #expect(await handoffs.opened.isEmpty)
    }
}

@Suite(ToolsRepo.Scope()) struct MCPKeepNotesTests {
    @Test func keepNotesKeepsTheSetWithItsImageBesideTheStateFileAndNamesTheShortHash() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()
        let image = repo.directory.appendingPathComponent("screen-\(UUID().uuidString).png")
        try pngBytes.write(to: image)
        defer { try? FileManager.default.removeItem(at: image) }
        let environment = repo.environment(handoffs)
        let notes: JSONValue = .array([
            ["commit": "HEAD", "text": "The reminder.", "image": .string(image.path)], ["commit": "main", "file": "a.txt", "lines": "2", "text": "Checked."],
        ])

        let outcome = await call(MCPTool.keepNotes, ["title": "Reminder", "notes": notes], environment)

        #expect(outcome == .result(text: "Kept 2 notes with \(repo.edit.value.prefix(7)).", isError: false))
        let store = VersionNotes.folder(besides: environment.stateFile)
        let reads = VersionNotes.sets(commit: repo.edit, commonDir: repo.commonDir, in: store)
        guard case .set(let set)? = reads.first, reads.count == 1 else { Issue.record("expected one set, not \(reads)"); return }
        #expect(set.title == "Reminder")
        #expect(set.notes.map(\.text) == ["The reminder.", "Checked."])
        #expect(set.notes.map(\.image) == [.png, nil])
        let kept = try VersionNotes.image(
            commit: repo.edit, set: set.id, name: try #require(set.imageName(at: 0)), commonDir: repo.commonDir, in: store)
        #expect(kept.data == pngBytes)
        #expect(await handoffs.opened.isEmpty)
    }

    @Test func aRepoNamesTheRepositoryAndALinkedWorktreesSetIsTheMainRepositorys() async throws {
        let repo = try ToolsRepo.require()
        let environment = repo.environment(Handoffs(), defaultFolder: repo.directory)

        let outcome = await call(MCPTool.keepNotes, ["repo": .string(repo.linked.path), "notes": .array([["commit": "HEAD", "text": "t"]])], environment)

        #expect(outcome == .result(text: "Kept 1 note with \(repo.feature.value.prefix(7)).", isError: false))
        #expect(VersionNotes.marks(commonDir: repo.commonDir, in: VersionNotes.folder(besides: environment.stateFile)) == [
            VersionNoteMark(commit: repo.feature, notes: 1, images: 0, unreadable: 0),
        ])
    }

    @Test(arguments: [
        (JSONValue.object(["notes": .array([["commit": "HEAD", "text": "t"]]), "background": true]),
         "background: isn't a key of keep_notes' arguments, which takes repo, title and notes"),
        (["notes": .array([["commit": "HEAD", "text": "t", "image": "screen.png"]])], "notes[0].image: expected an absolute path"),
        (["notes": .array([["uncommitted": true, "text": "t"]])], "notes[0].uncommitted: kept notes are on a commit"),
        (["notes": .array([["commit": "HEAD", "base": "main", "text": "t"]])], "notes[0].base: kept notes are on a commit"),
        (["notes": .array([["text": "t"]])], "notes[0]: expected commit; kept notes are on a commit"),
        (["notes": .array([["commit": "HEAD", "text": "t", "image": "/nonexistent/screen.png"]])],
         "notes[0].image: /nonexistent/screen.png couldn't be read: No such file or directory"),
        (["title": "T"], "notes: is missing"),
    ] as [(JSONValue, String)])
    func aKeepNotesMistakeIsNamedAndKeepsNothing(arguments: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require()
        let environment = repo.environment(Handoffs())

        let outcome = await call(MCPTool.keepNotes, arguments, environment)

        #expect(outcome == .result(text: message, isError: true))
        #expect(!FileManager.default.fileExists(atPath: VersionNotes.folder(besides: environment.stateFile).path))
    }

    @Test func notesOnTwoCommitsAreAMistakeNamingBoth() async throws {
        let repo = try ToolsRepo.require()
        let environment = repo.environment(Handoffs())

        let outcome = await call(MCPTool.keepNotes, ["notes": .array([["commit": "HEAD", "text": "t"], ["commit": "feature", "text": "u"]])], environment)

        let names = "names \(repo.feature.value.prefix(7)), not \(repo.edit.value.prefix(7)) as notes[0] does"
        #expect(outcome == .result(text: "notes[1].commit: \(names); kept notes are on one commit", isError: true))
        #expect(VersionNotes.marks(commonDir: repo.commonDir, in: VersionNotes.folder(besides: environment.stateFile)).isEmpty)
    }

    @Test func aRevisionNamingNoCommitFailsWithTheCLIsMessage() async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.keepNotes, ["notes": .array([["commit": "nope", "text": "t"]])], repo.environment(Handoffs()))

        #expect(outcome == .result(text: "nope doesn't name a commit in repo.", isError: true))
    }

    @Test func aFolderWithAHeresHistoryIsAnError() async throws {
        let repo = try ToolsRepo.require()
        let directory = repo.directory.appendingPathComponent("history-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let folder = directory.appendingPathComponent("Book", isDirectory: true), histories = directory.appendingPathComponent("histories")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("one\n".utf8).write(to: folder.appendingPathComponent("one.md"))
        let variables = ProcessInfo.processInfo.environment.merging(["HOME": directory.path, "XDG_CONFIG_HOME": directory.path]) { $1 }
        let runner = GitRunner(git: try GitLocator.find(), environment: variables)
        _ = try await FolderHistory.create(for: folder, in: histories, runner: runner, at: Date(timeIntervalSince1970: 0))
        var environment = repo.environment(Handoffs(), defaultFolder: folder)
        environment.histories = histories

        let outcome = await call(MCPTool.keepNotes, ["notes": .array([["commit": "HEAD", "text": "t"]])], environment)

        #expect(outcome == .result(text: "Kept notes need a commit, and this folder has no git repository.", isError: true))
        #expect(!FileManager.default.fileExists(atPath: VersionNotes.folder(besides: environment.stateFile).path))
    }
}

@Suite(ToolsRepo.Scope()) struct MCPSelectionToolsTests {
    @Test func readSelectionPrintsTheDefaultFoldersRepositorysWindowAsTheCLIDoesWithoutTheNewline() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([otherWindow, repo.window()])

            let outcome = await call(MCPTool.readSelection, [:], repo.environment(Handoffs(), state: state))

            var printed = ""
            try await CLI.printSelection(fileURL: state.file, isAppRunning: true, commonDir: { repo.commonDir }, to: &printed)
            #expect(outcome == .result(text: String(printed.dropLast()), isError: false))
            #expect(try windows(outcome) == SelectionSnapshot(windows: [repo.window()]).printed)
        }
    }

    @Test func readSelectionWithAllPrintsEveryWindow() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([otherWindow, repo.window()])

            let outcome = await call(MCPTool.readSelection, ["all": true], repo.environment(Handoffs(), state: state))

            #expect(try windows(outcome) == SelectionSnapshot(windows: [otherWindow, repo.window()]).printed)
        }
    }

    @Test func readSelectionPrintsTheWindowOfTheRepositoryRepoNames() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([otherWindow, repo.window()])

            let outcome = await call(MCPTool.readSelection, ["repo": "repo/src"], repo.environment(Handoffs(), defaultFolder: repo.directory, state: state))

            #expect(try windows(outcome) == SelectionSnapshot(windows: [repo.window()]).printed)
        }
    }

    @Test func aSizeLimitFromTheSettingsFileTrimsTheSelectionsLines() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window(longReport)])
            try Data(#"{"version":1,"sizeLimit":6000}"#.utf8).write(to: AgentSettings.fileURL(besides: state.file))

            let outcome = await call(MCPTool.readSelection, [:], repo.environment(Handoffs(), state: state))

            guard case .result(let content, false) = outcome, case .text(let text)? = content.first else {
                Issue.record("expected a result, got \(outcome)")
                return
            }
            #expect(text.utf16.count <= 6_000)
            let kept = try windows(outcome).windows.first?.report.lines.count ?? 0
            #expect(kept > 0 && kept < 400)
        }
    }

    @Test func aBrokenSettingsFileIsAnErrorNamingTheKey() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window()])
            let settings = AgentSettings.fileURL(besides: state.file)
            try Data(#"{"version":1,"sizeLimit":7}"#.utf8).write(to: settings)

            let outcome = await call(MCPTool.readSelection, [:], repo.environment(Handoffs(), state: state))

            #expect(outcome == .result(text: "Invalid sizeLimit in \(settings.path): expected 25000, 12000 or 6000.", isError: true))
        }
    }

    @Test(arguments: ["read_selection", "wait_for_selection"])
    func aStoppedAppIsAnError(tool: String) async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window()])

            let outcome = await call(try #require(selectionTools[tool]), [:], repo.environment(Handoffs(), state: state, isAppRunning: { false }))

            #expect(outcome == .result(text: "Heres isn't running.", isError: true))
        }
    }

    @Test func waitForSelectionReturnsASendMadeAfterTheCallStartsAsTheWaitPrintsItAndTakesIt() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window()])
            let isAppRunning = appRunning { call in
                if call == 2 { try? state.write([WindowSelection(repo: repo.root.path, commonDir: repo.commonDir, report: .empty, sent: sentSelection)]) }
                return true
            }

            let outcome = await call(MCPTool.waitForSelection, [:], repo.environment(Handoffs(), state: state, isAppRunning: isAppRunning))

            let sent = try SelectionSnapshot(windows: [WindowSelection(repo: repo.root.path, report: sentSelection.report)]).printed.json(within: 25_000)
            #expect(outcome == .result(text: sent, isError: false))
            #expect(try CLI.takeSend(sentSelection.id, folder: state.delivered) == false)
        }
    }

    @Test func waitForSelectionGivesUpAfterItsTimeoutWithTheCLIsMessage() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window()])

            let outcome = await call(MCPTool.waitForSelection, ["timeout": 1], repo.environment(Handoffs(), state: state))

            #expect(outcome == .result(text: "No selection was sent within 1 seconds.", isError: true))
        }
    }

    @Test(arguments: [JSONValue.number(0), .number(3601), .number(1.5), .string("600"), .bool(true)])
    func aTimeoutOutsideOneTo3600WholeSecondsIsNamed(timeout: JSONValue) async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.waitForSelection, ["timeout": timeout], repo.environment(Handoffs()))

        #expect(outcome == .result(text: "timeout: expected whole seconds from 1 to 3600", isError: true))
    }
}

@Suite(ToolsRepo.Scope()) struct MCPReviewToolsTests {
    @Test func readReviewsPrintsTheRepositorysReviewsWithTheirUnrepliedCommentsAndTakesTheirSends() async throws {
        let repo = try ToolsRepo.require(), review = try repliedReview()
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state))

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: [review.comments[0]])
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
            #expect(try CLI.takeSend(#require(review.sent?.id), folder: state.delivered) == false)
        }
    }

    @Test func readReviewsWithAllAddsTheRepliedComments() async throws {
        let repo = try ToolsRepo.require(), review = try repliedReview()
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])

            let outcome = await call(MCPTool.readReviews, ["all": true], repo.environment(Handoffs(), state: state))

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
        }
    }

    @Test func withQuotedLinesOffInTheSettingsFileDiffLinesAreLeftOut() async throws {
        let repo = try ToolsRepo.require(), review = try sentReview([reviewComment(1, quoting: 2)], carrying: [1])
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])
            try Data(#"{"version":1,"quotedLines":false}"#.utf8).write(to: AgentSettings.fileURL(besides: state.file))

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state))

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], quotingLines: false), isError: false))
        }
    }

    @Test func readReviewsLeavesOutACommentSentToACloudSessionUnlessAllAreAsked() async throws {
        let repo = try ToolsRepo.require()
        let review = try sentReview([reviewComment(1), reviewComment(2, session: cloudSession)], carrying: [1])
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])

            let unreplied = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state))
            let all = await call(MCPTool.readReviews, ["all": true], repo.environment(Handoffs(), state: state))

            let expected = try [[review.comments[0]], review.comments].map { comments in
                try CLI.reviewsJSON([ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: comments)])
            }
            #expect([unreplied, all] == expected.map { .result(text: $0, isError: false) })
        }
    }

    @Test func outsideARepositoryAWindowWithOnlyCommentsSentToACloudSessionIsPassedOver() async throws {
        let repo = try ToolsRepo.require(), open = try sentReview([reviewComment(1)], carrying: [1])
        let cloud = try Review(id: UUID(), comments: [reviewComment(1, session: cloudSession)], sent: nil)
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: cloud), repo.window(review: open),
            ])

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), defaultFolder: repo.directory, state: state))

            let entry = ReviewEntry(repo: repo.root.path, review: open.id, sentID: open.sent?.id, comments: open.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
        }
    }

    @Test func anotherRepositorysReviewsAreLeftUnprintedAndUntaken() async throws {
        let repo = try ToolsRepo.require(), other = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: other), repo.window()])

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state))

            #expect(outcome == .result(text: #"{"reviews":[],"version":1}"#, isError: false))
            #expect(try CLI.takeSend(#require(other.sent?.id), folder: state.delivered) == true)
        }
    }

    @Test(arguments: ["read_reviews", "wait_for_review"])
    func aRepoOutsideARepositoryFailsWithTheCLIsMessage(tool: String) async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            let outcome = await call(try #require(reviewTools[tool]), ["repo": .string(repo.directory.path)], repo.environment(Handoffs(), state: state))

            #expect(outcome == .result(text: "\(repo.directory.path) isn't in a Git repository.", isError: true))
        }
    }

    @Test(arguments: [false, true])
    func outsideARepositoryReadReviewsReadsTheMostRecentWindowsRepositoryWithTheCommentsAsked(all: Bool) async throws {
        let repo = try ToolsRepo.require(), replied = try sentReview([reviewComment(1, reply: ReviewReply(text: "Done.", addressed: true))], carrying: [1])
        let open = try sentReview([reviewComment(1)], carrying: [1]), older = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([
                WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: replied), repo.window(review: open),
                WindowSelection(repo: "/tmp/three", commonDir: "/tmp/three/.git", report: .empty, review: older),
            ])

            let outcome = await call(MCPTool.readReviews, ["all": .bool(all)], repo.environment(Handoffs(), defaultFolder: repo.directory, state: state))

            let entry = all
                ? ReviewEntry(repo: "/tmp/two", review: replied.id, sentID: replied.sent?.id, comments: replied.comments)
                : ReviewEntry(repo: repo.root.path, review: open.id, sentID: open.sent?.id, comments: open.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
            #expect(try CLI.takeSend(#require(older.sent?.id), folder: state.delivered) == true)
        }
    }

    @Test func claudesDesktopAppIgnoresADefaultFolderInARepository() async throws {
        let repo = try ToolsRepo.require(), other = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: other), repo.window()])
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state), client: .claudeDesktop)

            let entry = ReviewEntry(repo: "/tmp/two", review: other.id, sentID: other.sent?.id, comments: other.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], instructions: modeInstructions), isError: false))
        }
    }

    @Test(arguments: [MCPClient.other, .claudeDesktop])
    func withoutAWindowWithCommentsReadReviewsReturnsNoReviews(client: MCPClient) async throws {
        let repo = try ToolsRepo.require(), replied = try sentReview([reviewComment(1, reply: ReviewReply(text: "Done.", addressed: true))], carrying: [1])
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: replied), repo.window()])

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), defaultFolder: repo.directory, state: state), client: client)

            #expect(outcome == .result(text: #"{"reviews":[],"version":1}"#, isError: false))
        }
    }

    @Test(arguments: [("read_reviews", MCPClient.other), ("read_reviews", .claudeDesktop), ("wait_for_review", .other)])
    func withoutARepositoryHeresNotRunningIsStillAnError(tool: String, client: MCPClient) async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            try state.write([repo.window(review: try sentReview([reviewComment(1)], carrying: [1]))])
            let environment = repo.environment(Handoffs(), defaultFolder: repo.directory, state: state, isAppRunning: { false })

            let outcome = await call(try #require(reviewTools[tool]), [:], environment, client: client)

            #expect(outcome == .result(text: "Heres isn't running.", isError: true))
        }
    }

    @Test func outsideARepositoryWaitForReviewTakesASendReviewFromAnyRepositoryWithItsInstructions() async throws {
        let repo = try ToolsRepo.require(), review = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([repo.window()])
            try state.writeModes(#"{"version":1,"defaultMode":"engineering","repositories":{"\#(RepoKey(root: "/tmp/two/.git").path)":"product"}}"#)
            let isAppRunning = appRunning { call in
                if call == 3 { try? state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: review), repo.window()]) }
                return true
            }

            let outcome = await call(
                MCPTool.waitForReview, ["timeout": 5], repo.environment(Handoffs(), defaultFolder: repo.directory, state: state, isAppRunning: isAppRunning))

            let entry = ReviewEntry(repo: "/tmp/two", review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], instructions: modeInstructions), isError: false))
        }
    }

    @Test(arguments: [
        (JSONValue.object(["comment": 1]), "review: is missing"), (["review": "abc", "comment": 1], "review: expected a UUID"),
        (["review": .string(UUID().uuidString)], "comment: is missing"),
        (["review": .string(UUID().uuidString), "comment": 0], "comment: expected a whole number from 1"),
        (["review": .string(UUID().uuidString), "comment": 1, "all": true], "all: isn't a key of read_screenshot's arguments, which takes review, comment and picture"),
        (["review": .string(UUID().uuidString), "comment": 1, "picture": "yes"], "picture: expected true or false"),
    ] as [(JSONValue, String)])
    func aReadScreenshotMistakeIsNamed(arguments: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require()

        #expect(await call(MCPTool.readScreenshot, arguments, repo.environment(Handoffs())) == .result(text: message, isError: true))
    }

    @Test func readScreenshotReturnsItsTextAndTheJPEG() async throws {
        let repo = try ToolsRepo.require()
        try await withScreenshot(png(noise: 0)) { shot in
            let arguments: JSONValue = ["review": .string(shot.review.uuidString), "comment": 1]

            let outcome = await call(MCPTool.readScreenshot, arguments, repo.environment(Handoffs(), state: shot.state))

            let jpeg = try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)
            #expect(outcome == .result(content: [.text("Comment 1's screenshot:"), .image(jpeg, mimeType: "image/jpeg")], isError: false))
        }
    }

    @Test func readScreenshotWithPictureReturnsThePictureNamedInItsText() async throws {
        let repo = try ToolsRepo.require()
        try await withScreenshot(png(noise: 0), picture: png(noise: 0, width: 554, height: 1_200)) { shot in
            let arguments: JSONValue = ["review": .string(shot.review.uuidString), "comment": 1, "picture": true]

            let outcome = await call(MCPTool.readScreenshot, arguments, repo.environment(Handoffs(), state: shot.state))

            let jpeg = try CLI.screenshotJPEG(review: shot.review, comment: 1, picture: true, stateFile: shot.state.file, isAppRunning: true)
            #expect(outcome == .result(content: [.text("Comment 1's picture:"), .image(jpeg, mimeType: "image/jpeg")], isError: false))
        }
    }

    @Test func waitForReviewReturnsASendReviewMadeAfterTheCallStartsWithTheCommentsItCarried() async throws {
        let repo = try ToolsRepo.require(), first = try sentReview([reviewComment(1)], carrying: [1])
        let second = try sentReview([reviewComment(1), reviewComment(2)], carrying: [2], id: first.id)
        try await withStateFolder { state in
            try state.write([repo.window(review: first)])
            let isAppRunning = appRunning { call in
                if call == 3 { try? state.write([repo.window(review: second)]) }
                return true
            }

            let outcome = await call(MCPTool.waitForReview, ["timeout": 5], repo.environment(Handoffs(), state: state, isAppRunning: isAppRunning))

            let entry = ReviewEntry(repo: repo.root.path, review: second.id, sentID: second.sent?.id, comments: [second.comments[1]])
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
        }
    }

    @Test(arguments: [("product", modeInstructions), ("engineering", nil)] as [(String, String?)])
    func readReviewsCarriesTheInstructionsOfTheRepositorysMode(mode: String, instructions: String?) async throws {
        let repo = try ToolsRepo.require(), review = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])
            try state.writeModes(#"{"version":1,"defaultMode":"\#(mode)"}"#)

            let outcome = await call(MCPTool.readReviews, [:], repo.environment(Handoffs(), state: state))

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], instructions: instructions), isError: false))
        }
    }

    @Test(arguments: [("product", modeInstructions), ("engineering", nil)] as [(String, String?)])
    func waitForReviewCarriesTheInstructionsOfTheRepositorysMode(mode: String, instructions: String?) async throws {
        let repo = try ToolsRepo.require(), review = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([repo.window()])
            try state.writeModes(#"{"version":1,"defaultMode":"\#(mode)"}"#)
            let isAppRunning = appRunning { call in
                if call == 3 { try? state.write([repo.window(review: review)]) }
                return true
            }

            let outcome = await call(MCPTool.waitForReview, ["timeout": 5], repo.environment(Handoffs(), state: state, isAppRunning: isAppRunning))

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], instructions: instructions), isError: false))
        }
    }

    @Test func anUnreadableModesFileReturnsTheReviewsWithoutInstructionsAndLogsTheFailure() async throws {
        let repo = try ToolsRepo.require(), review = try sentReview([reviewComment(1)], carrying: [1]), log = LogLines()
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)
            var environment = repo.environment(Handoffs(), state: state)
            environment.log = log.append

            let outcome = await call(MCPTool.readReviews, [:], environment)

            let entry = ReviewEntry(repo: repo.root.path, review: review.id, sentID: review.sent?.id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
            #expect(log.lines.count == 1)
            #expect(log.lines.first?.hasPrefix("Invalid version in \(ModeSettings.fileURL(besides: state.file).path): ") == true)
        }
    }

    @Test func replyToReviewWritesTheRepliesAndHandsOverTheirURLWithoutActivating() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs(), review = try sentReview([reviewComment(1), reviewComment(2)], carrying: [1, 2])
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])
            let replies: JSONValue = .array([["comment": 2, "text": "Renamed it.", "addressed": true]])

            let outcome = await call(
                MCPTool.replyToReview, ["review": .string(review.id.uuidString), "replies": replies], repo.environment(handoffs, state: state))

            #expect(outcome == .result(text: "Sent 1 reply to Heres.", isError: false))
            let opened = try #require(await handoffs.opened.first)
            let id = try #require(try OpenTarget(url: opened.url).replies)
            #expect(opened == Handoff(url: try OpenTarget(folder: repo.root, commit: nil, file: nil, replies: id, background: true).url, activates: false))
            #expect(try ReviewReplies.take(id, from: ReviewReplies.folder(besides: state.file)) == ReviewReplies(review: review.id, replies: [
                ReviewReplies.Reply(comment: 2, reply: ReviewReply(text: "Renamed it.", addressed: true)),
            ]))
        }
    }

    @Test func aCommentSentToACloudSessionStillTakesAReply() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()
        let review = try Review(id: UUID(), comments: [reviewComment(1, session: cloudSession)], sent: nil)
        try await withStateFolder { state in
            try state.write([repo.window(review: review)])
            let replies: JSONValue = .array([["comment": 1, "text": "Renamed it.", "addressed": true]])

            let outcome = await call(
                MCPTool.replyToReview, ["review": .string(review.id.uuidString), "replies": replies], repo.environment(handoffs, state: state))

            #expect(outcome == .result(text: "Sent 1 reply to Heres.", isError: false))
        }
    }

    @Test func aReplyToAReviewNoWindowHoldsIsReportedAsClosed() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs(), review = UUID()
        try await withStateFolder { state in
            try state.write([repo.window()])
            let replies: JSONValue = .array([["comment": 1, "text": "Done.", "addressed": true]])

            let outcome = await call(
                MCPTool.replyToReview, ["review": .string(review.uuidString), "replies": replies], repo.environment(handoffs, state: state))

            #expect(outcome == .result(text: "The review \(review.uuidString) isn't open in Heres; the user may have closed it.", isError: true))
            #expect(await handoffs.opened.isEmpty)
        }
    }

    @Test func aReplyMistakeIsNamed() async throws {
        let repo = try ToolsRepo.require(), handoffs = Handoffs()

        let outcome = await call(
            MCPTool.replyToReview, ["review": .string(UUID().uuidString), "replies": .array([["comment": 1, "addressed": true]])], repo.environment(handoffs))

        #expect(outcome == .result(text: "replies[0].text: is missing", isError: true))
        #expect(await handoffs.opened.isEmpty)
    }
}

@Suite(ToolsRepo.Scope()) struct MCPWorktreeToolsTests {
    @Test func readWorktreesReturnsTheCompactOverviewAsHeresWorktreesPrintsIt() async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.readWorktrees, [:], repo.environment(Handoffs()))

        #expect(outcome == .result(text: #"{"base":"main","version":1,"worktrees":["#
            + #"{"ahead":0,"behind":0,"branch":"main","files":0,"lastActivity":"2023-11-14T22:16:20Z","merged":true,"path":"\#(repo.root.path)","#
            + #""uncommitted":0},{"ahead":1,"behind":1,"branch":"feature","files":1,"lastActivity":"2023-11-14T22:15:20Z","merged":false,"#
            + #""path":"\#(repo.linked.path)","uncommitted":0}]}"#, isError: false))
    }

    @Test func readWorktreesWithAllReturnsTheFullForm() async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.readWorktrees, ["all": true], repo.environment(Handoffs()))

        guard case .result(let content, false) = outcome, case .text(let text)? = content.first,
              case .object(let printed) = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)),
              case .array(let worktrees)? = printed["worktrees"], worktrees.count == 2, case .object(let linked) = worktrees[1],
              case .object(let comparison)? = linked["comparison"]
        else { Issue.record("expected the full overview, got \(outcome)"); return }
        #expect(printed["commonDir"] == .string(repo.commonDir))
        #expect(linked["head"] == .string(repo.feature.value))
        #expect(comparison["mergeBase"] == .string(repo.initial.value) && comparison["paths"] == .array(["b.txt"]))
    }

    @Test func aRepoOutsideARepositoryIsAnErrorWithTheCLIsMessage() async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.readWorktrees, ["repo": .string(repo.directory.path)], repo.environment(Handoffs()))

        #expect(outcome == .result(text: "\(repo.directory.path) isn't in a Git repository.", isError: true))
    }

    @Test func aBrokenSettingsFileIsAnErrorNamingTheKey() async throws {
        let repo = try ToolsRepo.require()
        try await withStateFolder { state in
            let settings = AgentSettings.fileURL(besides: state.file)
            try Data(#"{"version":1,"sizeLimit":7}"#.utf8).write(to: settings)

            let outcome = await call(MCPTool.readWorktrees, [:], repo.environment(Handoffs(), state: state))

            #expect(outcome == .result(text: "Invalid sizeLimit in \(settings.path): expected 25000, 12000 or 6000.", isError: true))
        }
    }

    @Test(arguments: [
        (JSONValue.object(["all": "yes"]), "all: expected true or false"),
        (["colour": "red"], "colour: isn't a key of read_worktrees' arguments, which takes repo and all"),
    ] as [(JSONValue, String)])
    func anArgumentMistakeIsNamed(arguments: JSONValue, message: String) async throws {
        let repo = try ToolsRepo.require()

        let outcome = await call(MCPTool.readWorktrees, arguments, repo.environment(Handoffs()))

        #expect(outcome == .result(text: message, isError: true))
    }
}

@Suite struct MCPTakeSendTests {
    @Test func aSelectionIsTakenAndPrintedAsTheWaitPrintsIt() async throws {
        try await withStateFolder { state in
            try state.write([otherWindow, WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, sent: sentSelection)])

            let outcome = await call(MCPTool.takeSend, ["id": .string(sentSelection.id.uuidString.lowercased())], takeEnvironment(state))

            var printed = ""
            try CLI.printSnapshot(SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: sentSelection.report)]), within: 25_000, to: &printed)
            #expect(outcome == .result(text: String(printed.dropLast()), isError: false))
            #expect(try CLI.takeSend(sentSelection.id, folder: state.delivered) == false)
        }
    }

    @Test func aSendReviewIsTakenWithOnlyTheCommentsItCarried() async throws {
        let review = try sentReview([reviewComment(1), reviewComment(2)], carrying: [2])
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: review)])
            let id = try #require(review.sent?.id)

            let outcome = await call(MCPTool.takeSend, ["id": .string(id.uuidString)], takeEnvironment(state))

            let entry = ReviewEntry(repo: "/tmp/two", review: review.id, sentID: id, comments: [review.comments[1]])
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
            #expect(try CLI.takeSend(id, folder: state.delivered) == false)
        }
    }

    @Test(arguments: [("/tmp/two/.git", modeInstructions), (nil, nil)] as [(String?, String?)])
    func aSendReviewCarriesTheInstructionsOfItsWindowsRepositoryWhenItHasACommonDir(commonDir: String?, instructions: String?) async throws {
        let review = try sentReview([reviewComment(1)], carrying: [1])
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: commonDir, report: .empty, review: review)])
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)
            let id = try #require(review.sent?.id)

            let outcome = await call(MCPTool.takeSend, ["id": .string(id.uuidString)], takeEnvironment(state))

            let entry = ReviewEntry(repo: "/tmp/two", review: review.id, sentID: id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry], instructions: instructions), isError: false))
        }
    }

    @Test func anUnreadableModesFileReturnsTheSendReviewWithoutInstructionsAndLogsTheFailure() async throws {
        let review = try sentReview([reviewComment(1)], carrying: [1]), log = LogLines()
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty, review: review)])
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)
            let id = try #require(review.sent?.id)
            var environment = takeEnvironment(state)
            environment.log = log.append

            let outcome = await call(MCPTool.takeSend, ["id": .string(id.uuidString)], environment)

            let entry = ReviewEntry(repo: "/tmp/two", review: review.id, sentID: id, comments: review.comments)
            #expect(outcome == .result(text: try CLI.reviewsJSON([entry]), isError: false))
            #expect(log.lines.count == 1)
            #expect(log.lines.first?.hasPrefix("Invalid version in \(ModeSettings.fileURL(besides: state.file).path): ") == true)
        }
    }

    @Test func aSecondCallIsToldTheSendWasTakenWithoutAnError() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", report: .empty, sent: sentSelection)])

            _ = await call(MCPTool.takeSend, ["id": .string(sentSelection.id.uuidString)], takeEnvironment(state))
            let outcome = await call(MCPTool.takeSend, ["id": .string(sentSelection.id.uuidString)], takeEnvironment(state))

            #expect(outcome == .result(text: "Another session, a wait or a prompt already took this Send; there is nothing to do.", isError: false))
        }
    }

    @Test func anIDNoWindowHoldsIsAnError() async throws {
        let id = UUID()
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", report: .empty, sent: sentSelection)])

            let outcome = await call(MCPTool.takeSend, ["id": .string(id.uuidString)], takeEnvironment(state))

            #expect(outcome == .result(
                text: "The Send \(id.uuidString) isn't in Heres any more: its window sent again or closed, or Heres quit.", isError: true))
        }
    }

    @Test func aStoppedAppIsAnErrorAndTakesNothing() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", report: .empty, sent: sentSelection)])

            let outcome = await call(MCPTool.takeSend, ["id": .string(sentSelection.id.uuidString)], takeEnvironment(state, isAppRunning: { false }))

            #expect(outcome == .result(text: "Heres isn't running.", isError: true))
            #expect(try CLI.takeSend(sentSelection.id, folder: state.delivered) == true)
        }
    }

    @Test(arguments: [
        (JSONValue.object([:]), "id: is missing"), (["id": 5], "id: expected a string"), (["id": "abc"], "id: expected a UUID"),
        (["id": .string(UUID().uuidString), "kind": "review"], "kind: isn't a key of take_send's arguments, which takes id"),
    ] as [(JSONValue, String)])
    func anArgumentMistakeIsNamed(arguments: JSONValue, message: String) async throws {
        try await withStateFolder { state in
            try state.write([])

            #expect(await call(MCPTool.takeSend, arguments, takeEnvironment(state)) == .result(text: message, isError: true))
        }
    }
}

@Suite struct MCPInstructionsTests {
    @Test func theInstructionsTellWhatAChannelNoticeAsks() {
        let instructions = CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)

        #expect(instructions.contains("<channel>") && instructions.contains("`take_send`"))
    }

    @Test(arguments: MCPToolGroup.allCases)
    func aGroupOffLeavesOutItsPartAndKeepsTheOthers(group: MCPToolGroup) {
        let instructions = CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases).subtracting([group]), links: true)

        #expect(instructionMarkers[group]?.filter(instructions.contains) == [])
        #expect(instructionMarkers.filter { $0.key != group }.values.joined().allSatisfy(instructions.contains))
    }

    @Test func withEveryGroupOffOnlyTheOpeningSentenceIsLeft() {
        #expect(CLI.mcpInstructions(groups: [], links: true)
            == "Heres is a Git client for macOS: a commit graph, each commit's changed files and their diffs.")
    }

    @Test func theSessionInstructionsAreEachALineAfterTheOpeningSentenceInOrderAndTheRestIsUnchanged() {
        let session = ["Commit after each task.", "Keep notes with the commit."]
        var lines = CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true, sessionInstructions: session).components(separatedBy: "\n")

        #expect(Array(lines[1...2]) == session)
        lines.removeSubrange(1...2)
        #expect(lines.joined(separator: "\n") == CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true))
    }

    @Test func withoutSessionInstructionsTheInstructionsLeaveBothOut() {
        let instructions = CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)

        #expect(!instructions.contains("a commit after each task") && !instructions.contains("keep_notes"))
    }

    @Test func withoutWaitsTheInstructionsLeaveOutTheWaitToolsAndKeepTheRest() {
        let instructions = CLI.mcpInstructions(groups: [.selection, .reviews], links: true, waits: false)

        #expect(!instructions.contains("wait_for") && !instructions.contains("⌘↩"))
        #expect(["`read_selection`", "`read_reviews`", "`reply_to_review`", "`read_screenshot`", "`quote`"].allSatisfy(instructions.contains))
    }

    @Test func theReviewsPartTellsToReadReviewsWhenTheUserAsksToCheckTheirHeresComments() {
        #expect(CLI.mcpInstructions(groups: [.reviews], links: true).contains("When the user asks you to check their Heres comments, call `read_reviews`."))
    }

    @Test func readReviewsDescriptionTellsToCallItToCheckTheUsersHeresComments() {
        #expect(MCPTool.readReviews.description.contains("Call it when the user asks you to check their Heres comments"))
    }

    @Test(arguments: ["sheet", "range", "values", "setting", "cell", "cellId", "paragraph", "pdfPage", "slide", "picture"])
    func readReviewsDescriptionNamesEachFieldOfACommentInAFileView(field: String) throws {
        #expect(MCPTool.readReviews.description.contains(try Regex("\\b\(field)\\b")))
    }

    @Test func theReviewsPartTellsToFindCommentsInFileViewsByTheirPlaces() {
        let instructions = CLI.mcpInstructions(groups: [.reviews], links: true)

        #expect(["`sheet`", "`range`", "`setting`", "`cell`", "`paragraph`", "`pdfPage`", "`slide`"].allSatisfy(instructions.contains))
    }

    @Test func withLinksOnLinksAreCitedWheneverPointingAtHistoryAndOffOnlyWhenTheUserAsksForHeres() {
        let on = CLI.mcpInstructions(groups: [.places], links: true), off = CLI.mcpInstructions(groups: [.places], links: false)

        #expect(on.contains("Whenever you point the user at") && !on.contains("asks for Heres"))
        #expect(off.contains("When the user asks for Heres and you point them at") && !off.contains("Whenever"))
    }
}

@Suite struct MCPToolGroupTests {
    @Test func eachToolIsInItsGroupInTheServersOrder() {
        #expect(Dictionary(grouping: MCPTool.all, by: \.group).mapValues { $0.map(\.name) } == [
            .places: ["open", "link", "show_notes", "keep_notes"], .selection: ["read_selection", "wait_for_selection"],
            .reviews: ["read_reviews", "read_screenshot", "wait_for_review", "reply_to_review"], .worktrees: ["read_worktrees"], .push: ["take_send"],
        ])
    }

    @Test(arguments: [
        (AgentSettings.defaults, Set(MCPToolGroup.allCases)),
        (switches(places: false, push: false), Set([MCPToolGroup.selection, .reviews, .worktrees])),
        (switches(selection: false, reviews: false), Set([MCPToolGroup.places, .worktrees, .push])),
        (switches(worktrees: false), Set([MCPToolGroup.places, .selection, .reviews, .push])),
    ] as [(AgentSettings, Set<MCPToolGroup>)])
    func theGroupsListedAreThoseWhoseSwitchesAreOn(settings: AgentSettings, groups: Set<MCPToolGroup>) {
        #expect(MCPToolGroup.listed(by: settings) == groups)
    }
}

@Suite struct MCPCapsTests {
    @Test(arguments: [(true, true), (false, true), (true, false), (false, false)])
    func theInstructionsWithEveryGroupOnStayWithinTheirCap(links: Bool, waits: Bool) {
        #expect(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: links, waits: waits).utf16.count <= AgentCosts.mcpInstructions)
    }

    @Test(arguments: [true, false])
    func theInstructionsWithEveryGroupOnAndBothSessionInstructionsStayWithinTheirCaps(links: Bool) {
        let session = [CLI.taskCommitsSessionInstruction, CLI.versionNotesSessionInstruction]
        let instructions = CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: links, sessionInstructions: session)

        #expect(instructions.utf16.count <= AgentCosts.mcpInstructions + AgentCosts.sessionInstruction + AgentCosts.versionNotesInstruction)
    }

    @Test(arguments: MCPToolGroup.allCases)
    func eachGroupsToolDefinitionsStayWithinTheirCapAsToolsListEncodesThem(group: MCPToolGroup) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        let encoded = try encoder.encode(JSONValue.array(MCPTool.all.filter { $0.group == group && $0.name != "keep_notes" }.map(\.listing)))

        #expect(String(decoding: encoded, as: UTF8.self).utf16.count <= AgentCosts.mcpToolGroup)
    }

    @Test func keepNotesDefinitionStaysWithinItsCapAsToolsListEncodesIt() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        let encoded = try encoder.encode(MCPTool.keepNotes.listing)

        #expect(String(decoding: encoded, as: UTF8.self).utf16.count <= AgentCosts.keepNotesTool)
    }

    @Test func keepNotesIsNeitherReadOnlyNorDestructiveNorIdempotentAndClosedWorld() {
        #expect(MCPTool.keepNotes.annotations == [
            "readOnlyHint": .bool(false), "destructiveHint": .bool(false), "idempotentHint": .bool(false), "openWorldHint": .bool(false),
        ])
    }

    @Test(arguments: [(ChannelNotice.Kind.selection, nil), (.review, 100)] as [(ChannelNotice.Kind, Int?)])
    func aNoticeForA100CharacterRepoPathStaysWithinItsCap(kind: ChannelNotice.Kind, comments: Int?) {
        let notice = ChannelNotice(kind: kind, id: UUID(), repo: "/" + String(repeating: "r", count: 99), comments: comments)

        guard case .string(let content) = notice.params["content"] else { Issue.record("content isn't a string"); return }
        #expect(content.utf16.count <= AgentCosts.mcpNotice)
    }
}

private let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 16)

private let instructionMarkers: [MCPToolGroup: [String]] = [
    .places: ["`link`", "`open`", "`show_notes`"], .selection: ["`read_selection`", "`wait_for_selection`"],
    .reviews: ["`read_reviews`", "`wait_for_review`", "`reply_to_review`", "`quote`", "`screenshot`", "`picture`", "`read_screenshot`"], .worktrees: ["`read_worktrees`"], .push: ["<channel>", "`take_send`"],
]

private func switches(places: Bool = true, selection: Bool = true, reviews: Bool = true, worktrees: Bool = true, push: Bool = true) -> AgentSettings {
    var settings = AgentSettings.defaults
    (settings.mcpPlaceTools, settings.mcpSelectionTools, settings.mcpReviewTools, settings.mcpWorktreeTools, settings.mcpPush) =
        (places, selection, reviews, worktrees, push)
    return settings
}

private func takeEnvironment(_ state: StateFolder, isAppRunning: @escaping @Sendable () -> Bool = { true }) -> MCPEnvironment {
    MCPEnvironment(
        defaultFolder: state.folder, stateFile: state.file, isAppRunning: isAppRunning, openInApp: { _, _ in }, progressInterval: .milliseconds(50),
        version: "test")
}

private let modeInstructions = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit once every comment has its reply."

private final class LogLines: Sendable {
    private let stored = OSAllocatedUnfairLock<[String]>(initialState: [])

    var lines: [String] { stored.withLock { $0 } }

    func append(_ line: String) {
        stored.withLock { $0.append(line) }
    }
}

private let selectionTools = [MCPTool.readSelection, MCPTool.waitForSelection].reduce(into: [:]) { $0[$1.name] = $1 }
private let reviewTools = [MCPTool.readReviews, MCPTool.waitForReview].reduce(into: [:]) { $0[$1.name] = $1 }
private let otherWindow = WindowSelection(repo: "/tmp/two", commonDir: "/tmp/two/.git", report: .empty)
private let sentSelection = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_802), report: longReport.prefix(lines: 1))

private let longReport: SelectionReport = {
    let lines = (1...400).map { number in
        JSONValue.object(["kind": "+", "old": .null, "new": .number(Double(number)), "text": .string("\(number) " + String(repeating: "x", count: 60))])
    }
    return try! SelectionReport(params: ["commit": .string(String(repeating: "a", count: 40)), "parent": "empty", "lines": .array(lines), "truncated": false])
}()

private func repliedReview() throws -> Review {
    try sentReview([reviewComment(1), reviewComment(2, reply: ReviewReply(text: "Done.", addressed: true))], carrying: [1, 2])
}

private func windows(_ outcome: MCPCallOutcome) throws -> SelectionSnapshot {
    guard case .result(let content, false) = outcome, case .text(let text)? = content.first else {
        throw CLIError("expected a result, got \(outcome)")
    }
    return try JSONDecoder().decode(SelectionSnapshot.self, from: Data(text.utf8))
}

@Suite struct MCPEnvironmentTests {
    private let cwd = URL(fileURLWithPath: "/tmp/cwd", isDirectory: true)

    @Test func theProjectFolderIsTheDefaultFolder() {
        let environment = MCPEnvironment.live(environment: ["CLAUDE_PROJECT_DIR": "/tmp/project"], currentDirectory: cwd)

        #expect(environment.defaultFolder.path == "/tmp/project")
    }

    @Test(arguments: [["CLAUDE_PROJECT_DIR": ""], [:]])
    func withoutAProjectFolderTheWorkingDirectoryIs(variables: [String: String]) {
        #expect(MCPEnvironment.live(environment: variables, currentDirectory: cwd).defaultFolder.path == "/tmp/cwd")
    }

    @Test func outsideAnAppBundleTheVersionIsDev() {
        #expect(MCPEnvironment.live(environment: [:], currentDirectory: cwd).version == "dev")
    }
}

private func call(_ tool: MCPTool, _ arguments: JSONValue, _ environment: MCPEnvironment, client: MCPClient = .other) async -> MCPCallOutcome {
    guard case .object(let object) = arguments else { return .result(text: "arguments aren't an object", isError: true) }
    return await tool.call(object, MCPCallContext(environment: environment, client: client, progress: { _, _, _ in }))
}

private struct Handoff: Equatable {
    let url: URL
    let activates: Bool
}

private actor Handoffs {
    private(set) var opened: [Handoff] = []

    func record(_ url: URL, _ activates: Bool) {
        opened.append(Handoff(url: url, activates: activates))
    }
}

private struct ToolsRepo: Sendable {
    @TaskLocal static var current: ToolsRepo?

    let directory: URL, root: URL, linked: URL
    let initial: CommitHash, feature: CommitHash, edit: CommitHash

    static func require() throws -> ToolsRepo {
        try #require(current, "MCPToolsTests needs the ToolsRepo.Scope trait")
    }

    var commonDir: String { root.appendingPathComponent(".git").path }

    func window(_ report: SelectionReport = .empty, review: Review? = nil) -> WindowSelection {
        WindowSelection(repo: root.path, commonDir: commonDir, report: report, review: review)
    }

    func environment(
        _ handoffs: Handoffs, defaultFolder: URL? = nil, state: StateFolder? = nil, isAppRunning: @escaping @Sendable () -> Bool = { true }
    ) -> MCPEnvironment {
        environment(defaultFolder: defaultFolder, state: state, isAppRunning: isAppRunning) { url, activates in await handoffs.record(url, activates) }
    }

    func environment(
        defaultFolder: URL? = nil, state: StateFolder? = nil, isAppRunning: @escaping @Sendable () -> Bool = { true },
        openInApp: @escaping @Sendable (URL, Bool) async throws(CLIError) -> Void
    ) -> MCPEnvironment {
        MCPEnvironment(
            defaultFolder: defaultFolder ?? root, stateFile: state?.file ?? directory.appendingPathComponent("state-\(UUID().uuidString)/selection.json"),
            isAppRunning: isAppRunning, openInApp: openInApp, progressInterval: .milliseconds(50), version: "test")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let builder = try RepoBuilder()
            defer { try? builder.remove() }
            try builder.write("a.txt", "one\ntwo\nthree\n")
            try builder.write("src/main.txt", "main\n")
            let initial = try builder.commit("Initial commit")
            try builder.branch("feature")
            try builder.checkout("feature")
            try builder.write("b.txt", "feature\n")
            let feature = try builder.commit("Add feature")
            try builder.checkout("main")
            try builder.write("a.txt", "one\n2\n3\n")
            let edit = try builder.commit("Edit a")
            let linked = try builder.addWorktree(checkingOut: "feature", folder: "feature")
            let resolved = try #require(realpath(builder.root.path, nil)), resolvedLinked = try #require(realpath(linked.path, nil))
            defer { free(resolved); free(resolvedLinked) }
            let directory = URL(fileURLWithPath: builder.directory.path, isDirectory: true)
            let repo = ToolsRepo(
                directory: directory, root: URL(fileURLWithPath: String(cString: resolved), isDirectory: true),
                linked: URL(fileURLWithPath: String(cString: resolvedLinked), isDirectory: true),
                initial: try CommitHash(initial), feature: try CommitHash(feature), edit: try CommitHash(edit))
            try await ToolsRepo.$current.withValue(repo) { try await function() }
        }
    }
}
