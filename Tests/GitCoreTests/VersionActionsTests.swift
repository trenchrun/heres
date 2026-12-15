import Foundation
import Testing
import GitCore
import RepoBuilder

private let binary = Data((0...255).map { UInt8($0) } + (0...255).reversed().map { UInt8($0) })

@Suite struct VersionActionsTests {
    @Test func theWholeVersionWithNothingToSetAsideMatchesItAndAsksOnce() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let head = try repo.revParse("HEAD")
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one))

        #expect(asked == [GetBackQuestion(scope: .all, setsAside: false, agentSession: false)])
        #expect(result?.stashName == nil)
        if case .stash(_, _, _, let stash)? = result?.undo { #expect(stash == nil) } else { Issue.record("expected the stash form of Undo") }
        #expect(try read(repo, "a.txt") == "a1\n")
        #expect(try read(repo, "gone.txt") == "gone\n")
        #expect(try read(repo, "build/out.txt") == "out\n")
        #expect(try read(repo, "f.up") == "HELLO\n")
        #expect(try link(repo, "link") == "a.txt")
        #expect(!exists(repo, "new.txt"))
        for path in ["a.txt", "b.txt", "gone.txt", "build/out.txt", "f.up", "link", "image.bin"] {
            #expect(try repo.revParse(":" + path) == repo.revParse("\(one):\(path)"))
        }
        #expect(throws: RepoBuilderError.self) { try repo.revParse(":new.txt") }
        #expect(try repo.revParse("HEAD") == head)
        #expect(try repo.checkedOutBranch() == "refs/heads/main")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func theWholeVersionSetsAsideStagedUnstagedAndUntrackedChangesAndUndoBringsThemBack() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a staged\n")
        try repo.stage("a.txt")
        let staged = try repo.revParse(":a.txt")
        try repo.write("a.txt", "a unstaged\n")
        try repo.write("b.txt", "b local\n")
        try repo.write("notes.txt", "notes\n")
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one))
        let undo = try #require(result?.undo)

        #expect(asked == [GetBackQuestion(scope: .all, setsAside: true, agentSession: false)])
        #expect(result?.stashName == "stash@{0}")
        #expect(try repo.stashList() == ["On main: Heres: before getting back \(one.prefix(7))"])
        #expect(try read(repo, "a.txt") == "a1\n")
        #expect(try read(repo, "b.txt") == "b\n")
        #expect(!exists(repo, "notes.txt"))

        #expect(try await client.undoGetBack(undo) == .restored)
        #expect(try repo.revParse(":a.txt") == staged)
        #expect(try read(repo, "a.txt") == "a unstaged\n")
        #expect(try read(repo, "b.txt") == "b local\n")
        #expect(try read(repo, "notes.txt") == "notes\n")
        #expect(throws: RepoBuilderError.self) { try repo.revParse(":notes.txt") }
        #expect(try read(repo, "new.txt") == "new\n")
        #expect(!exists(repo, "gone.txt"))
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aChangeMadeWhileTheQuestionShowsIsSetAsideToo() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let file = repo.root.appendingPathComponent("b.txt")
        let client = try await open(repo)

        let result = try await client.getBack(try request(repo, source: one)) { _ in
            (try? Data("agent\n".utf8).write(to: file)) != nil
        }
        let undo = try #require(result?.undo)

        #expect(result?.stashName == "stash@{0}")
        #expect(try read(repo, "b.txt") == "b\n")
        #expect(try await client.undoGetBack(undo) == .restored)
        #expect(try read(repo, "b.txt") == "agent\n")
    }

    @Test func aHEADMovedWhileTheQuestionShowsIsRefused() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let other = try repo.revParse("HEAD~1")
        let head = repo.root.appendingPathComponent(".git/refs/heads/main")
        let client = try await open(repo)

        await #expect(throws: failure("HEAD moved since the page read it.")) {
            try await client.getBack(try request(repo, source: one)) { _ in (try? Data("\(other)\n".utf8).write(to: head)) != nil }
        }
        #expect(try read(repo, "new.txt") == "new\n")
    }

    @Test func aFileWithoutChangesOrASessionIsntAskedAbout() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one, scope: .file(RepoPath("a.txt"))))

        #expect(asked.isEmpty)
        #expect(result?.stashName == nil)
        #expect(try read(repo, "a.txt") == "a1\n")
        #expect(try repo.revParse(":a.txt") == repo.revParse("\(one):a.txt"))
        #expect(try read(repo, "new.txt") == "new\n")
        #expect(!exists(repo, "gone.txt"))
    }

    @Test func aChangedFileIsAskedAboutAndOnlyItsChangesAreSetAside() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write("a.txt", "a local\n")
        try repo.write("b.txt", "b local\n")
        let scope = GetBackScope.file(try RepoPath("a.txt"))
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one, scope: scope))
        let undo = try #require(result?.undo)

        #expect(asked == [GetBackQuestion(scope: scope, setsAside: true, agentSession: false)])
        #expect(try repo.stashList() == ["On main: Heres: before getting back \(one.prefix(7))"])
        #expect(try read(repo, "a.txt") == "a1\n")
        #expect(try read(repo, "b.txt") == "b local\n")

        #expect(try await client.undoGetBack(undo) == .restored)
        #expect(try read(repo, "a.txt") == "a local\n")
        #expect(try read(repo, "b.txt") == "b local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aSessionInTheFolderIsAskedAboutForAFileAndDecliningChangesNothing() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let scope = GetBackScope.file(try RepoPath("a.txt"))
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one, scope: scope, agentSession: true), answering: false)

        #expect(result == nil)
        #expect(asked == [GetBackQuestion(scope: scope, setsAside: false, agentSession: true)])
        #expect(try read(repo, "a.txt") == "a2\n")
    }

    @Test func aDeclinedQuestionChangesNothing() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write("b.txt", "b local\n")
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one), answering: false)

        #expect(result == nil)
        #expect(asked.count == 1)
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try read(repo, "b.txt") == "b local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func aFileTheVersionLacksButHEADTracksIsRemoved() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        let (result, asked) = try await getBack(client, try request(repo, source: one, scope: .file(RepoPath("new.txt"))))

        #expect(result != nil)
        #expect(asked.isEmpty)
        #expect(!exists(repo, "new.txt"))
        #expect(throws: RepoBuilderError.self) { try repo.revParse(":new.txt") }
        #expect(try read(repo, "a.txt") == "a2\n")
    }

    @Test func aPathInNeitherTheVersionNorHEADIsRefused() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        await #expect(throws: failure("missing.txt isn't in this version.")) {
            try await getBack(client, try request(repo, source: one, scope: .file(RepoPath("missing.txt"))))
        }
    }

    @Test func aSymbolicLinkIsRestored() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        _ = try await getBack(client, try request(repo, source: one, scope: .file(RepoPath("link"))))

        #expect(try link(repo, "link") == "a.txt")
        #expect(try read(repo, "a.txt") == "a2\n")
    }

    @Test func aSubmoduleIsRefused() async throws {
        let (repo, commit) = try foldersRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        await #expect(throws: failure("vendor is a submodule, which Heres doesn't get back.")) {
            try await getBack(client, try request(repo, source: commit, scope: .file(RepoPath("vendor"))))
        }
    }

    @Test func anIgnoredFileWhereTheVersionWritesIsRefusedAndNamed() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write(".git/info/exclude", "gone.txt\n")
        try repo.write("gone.txt", "mine\n")
        try repo.write("b.txt", "b local\n")
        let client = try await open(repo)

        await #expect(throws: failure("Ignored files are where this version writes: gone.txt.")) {
            try await getBack(client, try request(repo, source: one))
        }
        #expect(try read(repo, "gone.txt") == "mine\n")
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try read(repo, "b.txt") == "b local\n")
        #expect(try repo.stashList().isEmpty)
    }

    @Test func anIgnoredFolderWhereTheVersionWritesIsRefusedNamingTheVersionsPaths() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write(".git/info/exclude", "build/\n")
        try repo.write("build/cache.bin", "cache\n")
        let client = try await open(repo)

        await #expect(throws: failure("Ignored files are where this version writes: build/out.txt.")) {
            try await getBack(client, try request(repo, source: one))
        }
        await #expect(throws: failure("Ignored files are where this version writes: build/out.txt.")) {
            try await getBack(client, try request(repo, source: one, scope: .file(RepoPath("build/out.txt"))))
        }
        #expect(try read(repo, "build/cache.bin") == "cache\n")
        #expect(!exists(repo, "build/out.txt"))
    }

    @Test func sixCollisionsListFiveAndHowManyMore() async throws {
        let repo = try RepoBuilder()
        defer { try? repo.remove() }
        for number in 1...6 { try repo.write("out/\(number).txt", "\(number)\n") }
        let one = try repo.commit("Outputs")
        try repo.write("a.txt", "a\n")
        for number in 1...6 { try repo.delete("out/\(number).txt") }
        try repo.commit("No outputs")
        try repo.write(".git/info/exclude", "out/\n")
        try repo.write("out/cache", "cache\n")
        let client = try await open(repo)

        await #expect(throws: failure("Ignored files are where this version writes: out/1.txt, out/2.txt, out/3.txt, out/4.txt, out/5.txt and 1 more.")) {
            try await getBack(client, try request(repo, source: one))
        }
    }

    @Test func aMovedHEADIsRefused() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let shown = try request(repo, source: one)
        try repo.write("b.txt", "b2\n")
        try repo.commit("Three")
        let client = try await open(repo)

        await #expect(throws: failure("HEAD moved since the page read it.")) { try await getBack(client, shown) }
        #expect(try read(repo, "a.txt") == "a2\n")
    }

    @Test func anUnbornHEADIsRefused() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.checkoutOrphan("fresh")
        let shown = GetBackRequest(
            head: ShownHead(branch: try RefName("refs/heads/fresh"), commit: try CommitHash(one)), source: try CommitHash(one), scope: .all,
            agentSession: false
        )
        let client = try await open(repo)

        await #expect(throws: failure("Nothing is saved here yet.")) { try await getBack(client, shown) }
    }

    @Test func aStashAnotherWorktreeMakesInBetweenIsRefusedBeforeRestoring() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let other = repo.builder(forWorktree: try repo.addWorktree(branch: "other"))
        try other.write("other.txt", "other\n")
        let marker = repo.directory.appendingPathComponent("foreign-stashed")
        try repo.write(".git/hooks/reference-transaction", """
            #!/bin/sh
            [ "$1" = committed ] && [ ! -e '\(marker.path)' ] || exit 0
            touch '\(marker.path)'
            unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
            cd '\(other.root.path)' && git stash push --include-untracked --quiet --message=foreign

            """)
        try repo.chmod(".git/hooks/reference-transaction", 0o755)
        try repo.write("b.txt", "b local\n")
        let client = try await open(repo)

        let message = "Heres: before getting back \(one.prefix(7))"
        await #expect(throws: failure("Your changes are stashed as “\(message)”; find them with git stash list.")) {
            try await getBack(client, try request(repo, source: one))
        }
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try repo.stashList() == ["On other: foreign", "On main: \(message)"])
    }

    @Test func aFailingRestoreThrowsGitsMessageAndChangesNothing() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write(".git/index.lock", "")
        let client = try await open(repo)

        await #expect { try await getBack(client, try request(repo, source: one)) } throws: { gitFailure($0, contains: "index.lock") }
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try read(repo, "new.txt") == "new\n")
    }

    @Test(arguments: [Since.edited, .untracked, .movedHEAD])
    fileprivate func undoIsRefusedNamingTheStashWhenAnythingChangedSince(_ change: Since) async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write("b.txt", "b local\n")
        let client = try await open(repo)
        let (result, _) = try await getBack(client, try request(repo, source: one))
        let undo = try #require(result?.undo)
        switch change {
        case .edited: try repo.write("a.txt", "agent\n")
        case .untracked: try repo.write("agent.txt", "agent\n")
        case .movedHEAD: try repo.commit("Agent saves the version")
        }
        let before = try read(repo, "a.txt"), head = try repo.revParse("HEAD")

        await #expect(throws: failure("Files changed since Heres got the version back. Your earlier changes are in stash@{0}.")) {
            try await client.undoGetBack(undo)
        }
        #expect(try read(repo, "a.txt") == before)
        #expect(try repo.revParse("HEAD") == head)
        #expect(try repo.stashList().count == 1)
    }

    @Test func undoWhoseStashCantApplyKeepsItAndNamesIt() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        try repo.write("notes.txt", "notes\n")
        let client = try await open(repo)
        let (result, _) = try await getBack(client, try request(repo, source: one))
        let undo = try #require(result?.undo)
        try repo.write(".git/info/exclude", "notes.txt\n")
        try repo.write("notes.txt", "agent\n")

        let outcome = try await client.undoGetBack(undo)

        guard case .kept(let name, let gitMessage) = try #require(outcome) else {
            Issue.record("expected a kept stash, got \(String(describing: outcome))")
            return
        }
        #expect(name == "stash@{0}")
        #expect(gitMessage.contains("notes.txt"))
        #expect(try read(repo, "notes.txt") == "agent\n")
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try repo.stashList().count == 1)
    }

    @Test func undoWithoutAStashPutsTheScopeBackAtHEAD() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)
        let (result, _) = try await getBack(client, try request(repo, source: one))
        let undo = try #require(result?.undo)

        #expect(try await client.undoGetBack(undo) == nil)
        #expect(try read(repo, "a.txt") == "a2\n")
        #expect(try read(repo, "new.txt") == "new\n")
        #expect(!exists(repo, "gone.txt"))
        #expect(try repo.revParse(":a.txt") == repo.revParse("HEAD:a.txt"))
        #expect(throws: RepoBuilderError.self) { try repo.revParse(":gone.txt") }
        #expect(try repo.stashList().isEmpty)
    }

    @Test(arguments: Kept.allCases)
    fileprivate func theWholeFolderComesBackKeepingTheFilesBeforeAndAfterAsVersions(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")
        let index = try scene.indexBytes()

        let (result, asked) = try await getBack(scene.client, scene.request(source: scene.first), keeping: scene.keeping)

        #expect(asked == [GetBackQuestion(scope: .all, setsAside: true, agentSession: false, keeps: true)])
        #expect(try scene.read("a.txt") == "a1\n")
        #expect(try scene.read("gone.txt") == "gone\n")
        #expect(try scene.read("docs/b.txt") == "b\n")
        #expect(!scene.exists("new.txt"))
        let versions = try await scene.versions()
        #expect(versions.map(\.trigger) == ["gotBack", "beforeGetBack", "settled", "opened"])
        #expect(versions.prefix(2).map(\.from) == [scene.firstTime, scene.firstTime] as [Int?])
        #expect(try await scene.content(versions[1].hash, "a.txt") == "a3\n")
        #expect(result == GetBackResult(
            stashName: nil, undo: .kept(scope: .all, before: try CommitHash(versions[1].hash), after: try CommitHash(versions[0].hash)),
            before: keptAt + 600
        ))
        #expect(try scene.indexBytes() == index)
        #expect(try await scene.headIsAsBefore())
    }

    @Test(arguments: Kept.allCases)
    fileprivate func aFileChangedSinceTheNewestVersionIsAskedAboutAndComesBackAlone(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")
        let scope = GetBackScope.file(try RepoPath("a.txt"))
        let index = try scene.indexBytes()

        let (result, asked) = try await getBack(scene.client, scene.request(source: scene.first, scope: scope), keeping: scene.keeping)

        #expect(asked == [GetBackQuestion(scope: scope, setsAside: true, agentSession: false, keeps: true)])
        #expect(try scene.read("a.txt") == "a1\n")
        #expect(try scene.read("new.txt") == "new\n")
        #expect(!scene.exists("gone.txt"))
        #expect(try await scene.versions().map(\.trigger) == ["gotBack", "beforeGetBack", "settled", "opened"])
        guard case .kept(scope, _, _) = try #require(result?.undo) else {
            Issue.record("expected the kept form of Undo for the file, got \(String(describing: result?.undo))")
            return
        }
        #expect(try scene.indexBytes() == index)
    }

    @Test(arguments: Kept.allCases)
    fileprivate func aFileUnchangedSinceTheNewestVersionIsntAskedAboutAndKeepsNoVersionBefore(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }

        let (result, asked) = try await getBack(scene.client, scene.request(source: scene.first, scope: .file(RepoPath("a.txt"))), keeping: scene.keeping)

        #expect(asked.isEmpty)
        #expect(try scene.read("a.txt") == "a1\n")
        let versions = try await scene.versions()
        #expect(versions.map(\.trigger) == ["gotBack", "settled", "opened"])
        #expect(result?.undo == .kept(scope: .file(try RepoPath("a.txt")), before: scene.second, after: try CommitHash(versions[0].hash)))
        #expect(result?.before == keptAt + 60)
    }

    @Test(arguments: Kept.allCases)
    fileprivate func gettingBackTheFilesAsTheyAreOffersNoUndoAndKeepsNoVersion(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }

        let (result, _) = try await getBack(scene.client, scene.request(source: scene.second), keeping: scene.keeping)

        #expect(result == GetBackResult(stashName: nil, undo: nil, before: keptAt + 60))
        #expect(try await scene.versions().map(\.trigger) == ["settled", "opened"])
    }

    @Test(arguments: Kept.allCases)
    fileprivate func undoBringsBackTheFilesFromBeforeAndKeepsThemAsAVersion(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")
        let index = try scene.indexBytes()
        let (result, _) = try await getBack(scene.client, scene.request(source: scene.first), keeping: scene.keeping)
        let undo = try #require(result?.undo)

        #expect(try await scene.client.undoGetBack(undo, keeping: scene.keeping) == nil)
        #expect(try scene.read("a.txt") == "a3\n")
        #expect(try scene.read("new.txt") == "new\n")
        #expect(!scene.exists("gone.txt"))
        let versions = try await scene.versions()
        #expect(versions.map(\.trigger) == ["undoneGetBack", "gotBack", "beforeGetBack", "settled", "opened"])
        #expect(versions[0].from == nil)
        #expect(try scene.indexBytes() == index)
        #expect(try await scene.headIsAsBefore())
    }

    @Test(arguments: Kept.allCases)
    fileprivate func undoOfAFileBringsBackOnlyThatFile(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")
        let (result, _) = try await getBack(scene.client, scene.request(source: scene.first, scope: .file(RepoPath("a.txt"))), keeping: scene.keeping)
        let undo = try #require(result?.undo)
        try scene.write("new.txt", "edited\n")

        #expect(try await scene.client.undoGetBack(undo, keeping: scene.keeping) == nil)
        #expect(try scene.read("a.txt") == "a3\n")
        #expect(try scene.read("new.txt") == "edited\n")
    }

    @Test(arguments: Kept.allCases)
    fileprivate func undoAfterAnEditIsRefusedChangingNothing(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")
        let (result, _) = try await getBack(scene.client, scene.request(source: scene.first), keeping: scene.keeping)
        let undo = try #require(result?.undo)
        try scene.write("gone.txt", "agent\n")

        await #expect(throws: failure("Files changed since Heres got the version back.")) {
            try await scene.client.undoGetBack(undo, keeping: scene.keeping)
        }
        #expect(try scene.read("gone.txt") == "agent\n")
        #expect(try scene.read("a.txt") == "a1\n")
        #expect(try await scene.versions().count == 4)
    }

    @Test(arguments: Kept.allCases)
    fileprivate func anIgnoredFileWhereTheVersionWritesIsRefusedKeepingNoVersion(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write(".gitignore", "gone.txt\n")
        try scene.write("gone.txt", "mine\n")
        try await scene.record()

        await #expect(throws: failure("Ignored files are where this version writes: gone.txt.")) {
            try await getBack(scene.client, scene.request(source: scene.first), keeping: scene.keeping)
        }
        #expect(try scene.read("gone.txt") == "mine\n")
        #expect(try scene.read("a.txt") == "a2\n")
        #expect(try await scene.versions().count == 3)
    }

    @Test(arguments: Kept.allCases)
    fileprivate func aDeclinedQuestionChangesNothingAndKeepsNoVersion(_ kind: Kept) async throws {
        let scene = try await KeptFolder.make(kind)
        defer { scene.remove() }
        try scene.write("a.txt", "a3\n")

        let (result, asked) = try await getBack(scene.client, scene.request(source: scene.first), keeping: scene.keeping, answering: false)

        #expect(result == nil)
        #expect(asked.count == 1)
        #expect(try scene.read("a.txt") == "a3\n")
        #expect(try await scene.versions().count == 2)
    }

    @Test func anUnbornRepositoryWhosePageShowedACommitIsRefused() async throws {
        let scene = try await KeptFolder.make(.unborn)
        defer { scene.remove() }
        let shown = GetBackRequest(head: ShownHead(branch: nil, commit: scene.second), source: scene.first, scope: .all, agentSession: false)

        await #expect(throws: failure("HEAD moved since the page read it.")) { try await getBack(scene.client, shown, keeping: scene.keeping) }
        #expect(try scene.read("a.txt") == "a2\n")
    }

    @Test func saveArchiveWritesTheVersionsFilesUnderOneFolderAsACheckoutWritesThem() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let zip = repo.directory.appendingPathComponent("site-\(one.prefix(7)).zip")
        let client = try await open(repo)

        try await client.saveArchive(try CommitHash(one), prefix: "site-\(one.prefix(7))", to: zip)

        let entries = try unzip(["-Z1", zip.path]).split(separator: "\n").map(String.init)
        let folder = "site-\(one.prefix(7))/"
        #expect(entries.allSatisfy { $0.hasPrefix(folder) })
        #expect(Set(entries).isSuperset(of: ["a.txt", "gone.txt", "build/out.txt", "f.up", "image.bin"].map { folder + $0 }))
        #expect(!entries.contains(folder + "new.txt"))
        #expect(try unzip(["-p", zip.path, folder + "f.up"]) == "HELLO\n")
        #expect(try unzip(["-p", zip.path, folder + "a.txt"]) == "a1\n")
    }

    @Test(arguments: ["", ".", "..", "a/b", "a\u{0}b"])
    func saveArchiveRefusesAPrefixThatIsntOnePathComponent(prefix: String) async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let client = try await open(repo)

        await #expect(throws: GitError.invalidRequest(field: "prefix", reason: "expected one path component, without / or NUL")) {
            try await client.saveArchive(try CommitHash(one), prefix: prefix, to: repo.directory.appendingPathComponent("a.zip"))
        }
    }

    @Test(arguments: [
        ("site-abc1234.zip", "site-abc1234"), ("Site.ZIP", "Site"), ("a.zip.zip", "a.zip"), ("site.tar", "site.tar"), ("site", "site"),
        (".zip", ".zip"), ("..zip", "..zip"),
    ])
    func theArchivePrefixIsTheFileNameWithoutAFinalZip(fileName: String, prefix: String) {
        #expect(GitClient.archivePrefix(fileName: fileName) == prefix)
    }

    @Test func aFailingArchiveLeavesAnExistingDestinationUnchanged() async throws {
        let (repo, _) = try versionsRepo()
        defer { try? repo.remove() }
        let folder = repo.directory.appendingPathComponent("saved", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let zip = folder.appendingPathComponent("site.zip")
        try Data("old\n".utf8).write(to: zip)
        let client = try await open(repo)

        await #expect(throws: GitError.self) {
            try await client.saveArchive(try CommitHash(String(repeating: "d", count: 40)), prefix: "site", to: zip)
        }
        #expect(try String(contentsOf: zip, encoding: .utf8) == "old\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["site.zip"])
    }

    @Test func saveFileWritesTheFilteredBytesOverAnExistingFile() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let file = repo.directory.appendingPathComponent("f.up")
        try Data("an older and longer file\n".utf8).write(to: file)
        let client = try await open(repo)

        try await client.saveFile(try CommitHash(one), path: try RepoPath("f.up"), to: file)

        #expect(try String(contentsOf: file, encoding: .utf8) == "HELLO\n")
    }

    @Test func saveFileKeepsABinaryFileIntact() async throws {
        let (repo, one) = try versionsRepo()
        defer { try? repo.remove() }
        let file = repo.directory.appendingPathComponent("image.bin")
        let client = try await open(repo)

        try await client.saveFile(try CommitHash(one), path: try RepoPath("image.bin"), to: file)

        #expect(try Data(contentsOf: file) == binary)
    }

    @Test(arguments: ["docs", "vendor", "link"])
    func saveFileRefusesAnythingButARegularFile(path: String) async throws {
        let (repo, commit) = try foldersRepo()
        defer { try? repo.remove() }
        let file = repo.directory.appendingPathComponent("saved")
        let client = try await open(repo)

        await #expect(throws: failure("\(path) isn't a file in this version.")) {
            try await client.saveFile(try CommitHash(commit), path: try RepoPath(path), to: file)
        }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

fileprivate enum Since: Sendable, CaseIterable {
    case edited, untracked, movedHEAD
}

private actor Answers {
    private let answer: Bool
    private(set) var asked: [GetBackQuestion] = []

    init(_ answer: Bool) {
        self.answer = answer
    }

    func ask(_ question: GetBackQuestion) -> Bool {
        asked.append(question)
        return answer
    }
}

@discardableResult
private func getBack(
    _ client: GitClient, _ request: GetBackRequest, keeping: VersionKeeping? = nil, answering answer: Bool = true
) async throws -> (result: GetBackResult?, asked: [GetBackQuestion]) {
    let answers = Answers(answer)
    let result = try await client.getBack(request, keeping: keeping) { await answers.ask($0) }
    return (result, await answers.asked)
}

private let keptAt = Date(timeIntervalSince1970: 1_800_000_000)

fileprivate enum Kept: Sendable, CaseIterable {
    case history, unborn
}

private struct KeptFolder {
    let kind: Kept, directory: URL, folder: URL, client: GitClient, first: CommitHash, second: CommitHash, keeping: VersionKeeping
    let firstTime = Int(keptAt.timeIntervalSince1970)

    static func make(_ kind: Kept) async throws -> KeptFolder {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-kept-\(UUID().uuidString)", isDirectory: true)
        do {
            return try await make(kind, in: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private static func make(_ kind: Kept, in directory: URL) async throws -> KeptFolder {
        let temporary = directory.appendingPathComponent("temporary", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let runner = try makeRunner(home: directory)
        let folder: URL, client: GitClient
        switch kind {
        case .history:
            folder = directory.appendingPathComponent("Book", isDirectory: true)
            try files(in: folder)
            client = try await FolderHistory.create(
                for: folder, in: directory.appendingPathComponent("histories", isDirectory: true), runner: runner, at: keptAt
            )
        case .unborn:
            folder = directory.appendingPathComponent("repo", isDirectory: true)
            try files(in: folder)
            try git(["init", "-q", "-b", "main"], in: folder, home: directory)
            try git(["add", "docs/b.txt"], in: folder, home: directory)
            client = try await GitClient.open(folder, runner: runner)
            _ = try await client.recordVersion(VersionRequest(trigger: .opened, agent: nil, at: keptAt, temporaryFolder: temporary))
        }
        let first = try #require(try await newest(client))
        try write("a.txt", "a2\n", in: folder)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("gone.txt"))
        try write("new.txt", "new\n", in: folder)
        let second = try #require(try await client.recordVersion(VersionRequest(trigger: .settled, agent: nil, at: keptAt + 60, temporaryFolder: temporary)))
        let keeping = VersionKeeping(temporaryFolder: temporary) { keptAt + 600 }
        return KeptFolder(kind: kind, directory: directory, folder: folder, client: client, first: first, second: second.hash, keeping: keeping)
    }

    private static func files(in folder: URL) throws {
        for (path, text) in [("a.txt", "a1\n"), ("gone.txt", "gone\n"), ("docs/b.txt", "b\n")] { try write(path, text, in: folder) }
    }

    private static func newest(_ client: GitClient) async throws -> CommitHash? {
        let output = try await client.run(.versions).outputs["versions"] ?? ""
        return try output.split(separator: "\u{0}").dropFirst().first.map { try CommitHash(String($0)) }
    }

    private static func write(_ path: String, _ text: String, in folder: URL) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func request(source: CommitHash, scope: GetBackScope = .all) async throws -> GetBackRequest {
        let head = kind == .history ? try await client.resolveCommit(Revision("HEAD")).map { ShownHead(branch: nil, commit: $0) } : nil
        return GetBackRequest(head: head, source: source, scope: scope, agentSession: false)
    }

    func write(_ path: String, _ text: String) throws {
        try Self.write(path, text, in: folder)
    }

    func read(_ path: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path)
    }

    func record() async throws {
        _ = try await client.recordVersion(VersionRequest(trigger: .settled, agent: nil, at: keptAt + 120, temporaryFolder: keeping.temporaryFolder))
    }

    func versions() async throws -> [(hash: String, trigger: String, from: Int?)] {
        let output = try await client.run(.versions).outputs["versions"] ?? ""
        return try output.components(separatedBy: "\u{0}\n").filter { !$0.isEmpty }.map { record in
            let fields = record.components(separatedBy: "\u{0}"), lines = fields[4].split(separator: "\n")
            let json = try #require(try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
            return (fields[1], try #require(json["trigger"] as? String), json["from"] as? Int)
        }
    }

    func content(_ version: String, _ path: String) async throws -> String? {
        let outputs = try await client.run(.content(at: try CommitHash(version), path: try RepoPath(path))).outputs
        return outputs["entry"] == "" ? nil : String(decoding: try #require(Data(base64Encoded: outputs["content"] ?? "")), as: UTF8.self)
    }

    func indexBytes() throws -> Data? {
        kind == .unborn ? try Data(contentsOf: folder.appendingPathComponent(".git/index")) : nil
    }

    func headIsAsBefore() async throws -> Bool {
        let head = try await client.resolveCommit(Revision("HEAD"))
        guard kind == .unborn else { return try await head?.value == versions().first?.hash }
        return try head == nil && git(["symbolic-ref", "HEAD"], in: folder, home: directory) == "refs/heads/main\n"
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@discardableResult
private func git(_ arguments: [String], in folder: URL, home: URL) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = try GitLocator.find()
    process.arguments = arguments
    process.currentDirectoryURL = folder
    process.environment = ["HOME": home.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw GitError.failed(exitCode: process.terminationStatus, stderr: output) }
    return output
}

private func request(_ repo: RepoBuilder, source: String, scope: GetBackScope = .all, agentSession: Bool = false) throws -> GetBackRequest {
    let head = ShownHead(branch: try repo.checkedOutBranch().map { try RefName($0) }, commit: try CommitHash(repo.revParse("HEAD")))
    return GetBackRequest(head: head, source: try CommitHash(source), scope: scope, agentSession: agentSession)
}

private func versionsRepo() throws -> (RepoBuilder, one: String) {
    let repo = try RepoBuilder()
    do {
        try identify(repo)
        try repo.config("filter.up.smudge", "tr a-z A-Z")
        try repo.config("filter.up.clean", "tr A-Z a-z")
        try repo.write(".gitattributes", "*.up filter=up\n")
        try repo.write("a.txt", "a1\n")
        try repo.write("b.txt", "b\n")
        try repo.write("gone.txt", "gone\n")
        try repo.write("build/out.txt", "out\n")
        try repo.write("f.up", "hello\n")
        try repo.write("image.bin", bytes: binary)
        try repo.symlink("link", to: "a.txt")
        let one = try repo.commit("One")
        try repo.write("a.txt", "a2\n")
        try repo.delete("gone.txt")
        try repo.delete("build/out.txt")
        try repo.write("f.up", "world\n")
        try repo.write("new.txt", "new\n")
        try repo.delete("link")
        try repo.symlink("link", to: "b.txt")
        try repo.commit("Two")
        return (repo, one)
    } catch {
        try? repo.remove()
        throw error
    }
}

private func foldersRepo() throws -> (RepoBuilder, commit: String) {
    let repo = try RepoBuilder()
    do {
        try identify(repo)
        try repo.write("docs/readme.txt", "readme\n")
        try repo.symlink("link", to: "docs/readme.txt")
        let vendor = repo.builder(forWorktree: repo.root.appendingPathComponent("vendor"))
        try repo.initRepository(in: "vendor")
        try vendor.write("lib.txt", "lib\n")
        try vendor.commit("Start the library")
        return (repo, try repo.commit("Add the folders"))
    } catch {
        try? repo.remove()
        throw error
    }
}

private func identify(_ repo: RepoBuilder) throws {
    try repo.config("user.name", "Test Stasher")
    try repo.config("user.email", "stasher@example.com")
}

private func read(_ repo: RepoBuilder, _ path: String) throws -> String {
    try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
}

private func link(_ repo: RepoBuilder, _ path: String) throws -> String {
    try FileManager.default.destinationOfSymbolicLink(atPath: repo.root.appendingPathComponent(path).path)
}

private func exists(_ repo: RepoBuilder, _ path: String) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: repo.root.appendingPathComponent(path).path)) != nil
}

private func unzip(_ arguments: [String]) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    return output
}

private func failure(_ message: String) -> GitError {
    .failed(exitCode: 0, stderr: message)
}

private func gitFailure(_ error: any Error, contains text: String) -> Bool {
    guard case GitError.failed(exitCode: let code, stderr: let stderr) = error else { return false }
    return code != 0 && stderr.contains(text)
}

private func open(_ repo: RepoBuilder) async throws -> GitClient {
    try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
