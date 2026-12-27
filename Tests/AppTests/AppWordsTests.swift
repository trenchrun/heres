import Foundation
import GitCore
import Testing
@testable import Heres

private var placeholder: Regex<(Substring, Substring)> { /\{(\w+)\}/ }

private func placeholders(_ text: String) -> Set<String> {
    Set(text.matches(of: placeholder).map { String($0.output.1) })
}

private func gitTerms() throws -> [String] {
    let words = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web/js/words.js").standardized
    let source = try String(contentsOf: words, encoding: .utf8)
    let list = try #require(source.firstMatch(of: /export const GIT_TERMS = \[([^\]]*)\];/)).output.1
    return list.matches(of: /'([^']+)'/).map { String($0.output.1) }
}

private func tools(words: String?) -> ResolvedTools {
    var tools = ToolCatalog.defaults(.engineering)
    tools.choices[.words] = words
    return tools
}

@Suite struct AppWordsTests {
    @Test func bothTablesHoldEveryText() {
        #expect(AppText.allCases.filter { AppWords.gitTerms[$0] == nil } == [])
        #expect(AppText.allCases.filter { AppWords.plainWords[$0] == nil } == [])
    }

    @Test func eachPairHasTheSamePlaceholders() {
        for text in AppText.allCases {
            #expect(placeholders(AppWords.plainWords[text] ?? "") == placeholders(AppWords.gitTerms[text] ?? ""), "\(text)")
        }
    }

    @Test func noPlainTextContainsAGitTerm() throws {
        let terms = try gitTerms()
        #expect(terms.contains("commits?") && terms.contains("worktrees?"))
        let pattern = try Regex("\\b(\(terms.joined(separator: "|")))\\b").ignoresCase()
        for (text, words) in AppWords.plainWords {
            #expect(words.replacing(placeholder, with: "").firstMatch(of: pattern) == nil, "\(text): \(words)")
        }
    }

    @Test func theGitTermsTableHoldsTodaysMenuTitles() {
        #expect(AppWords.gitTerms[.repositoryMenu] == "Repository")
        #expect(AppWords.gitTerms[.fetch] == "Fetch")
        #expect(AppWords.gitTerms[.switchBranch] == "Switch Branch…")
        #expect(AppWords.gitTerms[.toggleUncommitted] == "Toggle Uncommitted Changes")
    }

    @Test func getLatestReadsTheSameInBothTables() {
        #expect(AppWords.gitTerms[.getLatest] == "Get Latest")
        #expect(AppWords.plainWords[.getLatest] == "Get Latest")
    }

    @Test func fillPutsEachValueInItsPlaceholderAsItIs() {
        let filled = AppWords.fill("Remove the worktree “{name}” in {folder}?", ["name": "{folder}", "folder": "~/a"])
        #expect(filled == "Remove the worktree “{folder}” in ~/a?")
    }

    @Test func fillLeavesATemplateWithoutPlaceholdersAsItIs() {
        #expect(AppWords.fill("Fetch", [:]) == "Fetch")
    }

    @Test func tablePicksPlainWordsWhilePlainWordsIsChosen() {
        #expect(AppWords.table(tools(words: "plainWords")) == AppWords.plainWords)
        #expect(AppWords.table(tools(words: "gitTerms")) == AppWords.gitTerms)
        #expect(AppWords.table(tools(words: nil)) == AppWords.gitTerms)
        #expect(AppWords.table(nil) == AppWords.gitTerms)
    }

    @Test func textFillsItsTableEntry() {
        #expect(AppWords.text(.leaveCommits, tools(words: "plainWords"), ["count": "3"]) == "Leave 3 versions behind?")
        #expect(AppWords.text(.leaveCommits, nil, ["count": "3"]) == "Leave 3 commits behind?")
    }

    @Test func theWholeVersionsQuestionAlwaysSaysChangesAreSetAside() throws {
        let question = GetBackQuestion(scope: .all, setsAside: false, agentSession: false)

        let text = AppWords.getBackQuestion(question, label: "“Intro”", folder: "site", tools(words: "plainWords"))

        #expect(text.message == "Get back the version “Intro”?")
        #expect(text.detail == "The files in “site” change to how they were in this version. "
            + "Changes not saved as a version yet are set aside first, and Undo puts them back.")
    }

    @Test func aFilesQuestionSaysChangesAreSetAsideOnlyWhenItHasSome() throws {
        let file = GetBackScope.file(try RepoPath("docs/a.md"))

        let clean = AppWords.getBackQuestion(GetBackQuestion(scope: file, setsAside: false, agentSession: true), label: "abc1234", folder: "site", nil)
        let changed = AppWords.getBackQuestion(GetBackQuestion(scope: file, setsAside: true, agentSession: false), label: "abc1234", folder: "site", nil)

        #expect(clean.message == "Restore docs/a.md from abc1234?")
        #expect(clean.detail == "docs/a.md changes to match this commit, staged. A Claude Code session is working in “site”.")
        #expect(changed.detail == "docs/a.md changes to match this commit, staged. Uncommitted changes are stashed first, and Undo brings them back.")
    }

    @Test func aQuestionWhereVersionsKeepTheFilesSaysTheyAreKeptInsteadOfSetAside() throws {
        let all = GetBackQuestion(scope: .all, setsAside: false, agentSession: false, keeps: true)
        let file = GetBackQuestion(scope: .file(try RepoPath("docs/a.md")), setsAside: true, agentSession: false, keeps: true)

        let plain = AppWords.getBackQuestion(all, label: "“Intro”", folder: "site", tools(words: "plainWords")).detail
        let git = AppWords.getBackQuestion(file, label: "abc1234", folder: "site", nil).detail

        #expect(plain == "The files in “site” change to how they were in this version. "
            + "Your files as they are now are kept as a version first, and Undo puts them back.")
        #expect(git == "docs/a.md changes to match this commit, staged. "
            + "The files as they are now are kept as a Heres version first, and Undo brings them back.")
    }

    @Test func anAgentSessionAddsItsLineAfterTheSetAsideLine() {
        let question = GetBackQuestion(scope: .all, setsAside: true, agentSession: true)

        let detail = AppWords.getBackQuestion(question, label: "abc1234", folder: "site", nil).detail

        #expect(detail == "Tracked files in “site” change to match this commit, staged. "
            + "Uncommitted changes are stashed first, and Undo brings them back. A Claude Code session is working in “site”.")
    }

    @Test func connectingWithoutAMarketplaceAddsItAndInstalls() {
        let plan = ConnectPlan(addsMarketplace: true, installed: false, enables: false)

        let text = AppWords.connectQuestion(plan, command: "heres plugin path", nil)

        #expect(text.message == "Connect Claude Code to Heres?")
        #expect(text.detail == "Claude Code adds the heres marketplace from GitHub (trenchrun/heres). It installs the plugin heres@heres for all projects. "
            + "It runs the plugin's command, which links the plugin to this copy of Heres:\n\nheres plugin path\n\n"
            + "Each new Claude Code session then gets Heres' skill, commands, hooks and MCP tools. Heres changes nothing else.")
        #expect(text.button == "Connect")
    }

    @Test func reconnectingADisabledPluginUpdatesAndEnablesIt() {
        let plan = ConnectPlan(addsMarketplace: false, installed: true, enables: true)

        let text = AppWords.connectQuestion(plan, command: "heres plugin path", tools(words: "plainWords"))

        #expect(text.detail.hasPrefix("It updates Heres' plugin for all your projects. It turns Heres' plugin on. It runs the plugin's command"))
        #expect(text.button == "Reconnect")
    }

    @Test func theKeepVersionsItemReadsTheSameInBothTables() {
        #expect(AppWords.gitTerms[.keepVersionsItem] == "Keep Versions of This Folder")
        #expect(AppWords.plainWords[.keepVersionsItem] == "Keep Versions of This Folder")
    }

    @Test func turningVersionsOnSaysWhereTheyGoAndWhatStaysUnchanged() {
        let git = AppWords.keepVersionsQuestion(folder: "site", nil)
        let plain = AppWords.keepVersionsQuestion(folder: "site", tools(words: "plainWords"))

        #expect(git.message == "Keep versions of “site”?")
        #expect(git.detail == "Heres saves a version in the repository's .git whenever its files settle and after each Claude turn, "
            + "without changing the files, the index or the branch. Git tools that show every ref, such as git log --all, list these versions.")
        #expect(git.button == "Keep Versions")
        #expect(plain.message == "Keep versions of “site”?")
        #expect(plain.detail == "Heres saves a version in the folder's hidden .git folder whenever its files settle and after each Claude turn, "
            + "without changing your files or drafts. Other apps that show all of Git's history list these versions too.")
        #expect(plain.button == "Keep Versions")
    }

    @Test(arguments: [(1, "1 version"), (3, "3 versions"), (0, "0 versions")])
    func turningVersionsOffCountsTheVersionsItDeletes(count: Int, phrase: String) {
        let git = AppWords.stopVersionsQuestion(folder: "site", count: count, nil)
        let plain = AppWords.stopVersionsQuestion(folder: "site", count: count, tools(words: "plainWords"))

        #expect(git.message == "Stop keeping versions of “site”?")
        #expect(git.detail == "Heres stops, and deletes the \(phrase) it kept under refs/heres/. Commits made by you or an agent stay.")
        #expect(git.button == "Stop and Delete")
        #expect(plain.message == "Stop keeping versions of “site”?")
        #expect(plain.detail == "Heres stops, and deletes the \(phrase) it kept. Versions saved by you or an agent stay.")
        #expect(plain.button == "Stop and Delete")
    }

    @Test func startingAServerNamesItsCommandWithItsVariablesAndItsFolder() {
        let command = LaunchCommand(program: "npm", arguments: ["run", "dev"], folder: "apps/web", environment: ["DEBUG": "{name}"], fixedPort: false)
        let atTop = LaunchCommand(program: "node", arguments: ["server.js"], folder: "", environment: [:], fixedPort: false)

        let named = AppWords.startServerQuestion(name: "web", command: command, worktree: "Website", nil)
        let unnamed = AppWords.startServerQuestion(name: nil, command: atTop, worktree: "Website", tools(words: "plainWords"))

        #expect(named.message == "Start “web”?")
        #expect(named.detail == "Heres runs this in “Website/apps/web”:\n\nDEBUG='{name}' npm run dev\n\n"
            + "It runs this project's own code on your Mac, which may write files in the folder. "
            + "Heres stops it when this window closes, and asks again only if .claude/launch.json changes the command.")
        #expect(named.button == "Start")
        #expect(unnamed.message == "Start this site's server?")
        #expect(unnamed.detail.hasPrefix("Heres runs this in “Website”:\n\nnode server.js\n\nIt runs"))
    }

    @Test func openingAFolderWithoutGitOffersVersionsOrTracking() {
        let git = AppWords.folderQuestion(folder: "Book", nil)
        let plain = AppWords.folderQuestion(folder: "Book", tools(words: "plainWords"))

        #expect(git.message == "Keep versions of “Book”?")
        #expect(git.detail == "Heres can keep a version of this folder each time its files settle, in its own folder, without changing anything in yours. "
            + "Start Tracking creates a Git repository in a hidden .git folder in it instead, which agents and GitHub can use.")
        #expect([git.keep, git.startTracking] == ["Keep Versions", "Start Tracking with Git…"])
        #expect(plain.message == "Keep versions of “Book”?")
        #expect(plain.detail == "Heres can keep a version of this folder each time its files settle, in its own folder, without changing anything in yours. "
            + "Start Tracking creates a hidden .git folder in it instead, which agents and GitHub can use.")
        #expect([plain.keep, plain.startTracking] == ["Keep Versions", "Start Tracking with Git…"])
    }

    @Test func theRefusalNamesTheFolder() {
        #expect(AppWords.text(.keepFolderFailed, nil, ["name": "Book"]) == "Heres can't keep versions of “Book”.")
        #expect(AppWords.text(.keepFolderFailed, tools(words: "plainWords"), ["name": "Book"]) == "Heres can't keep versions of “Book”.")
    }

    @Test func startingToTrackAHistorySaysItsVersionsComeAlong() {
        let git = AppWords.startTrackingQuestion(folder: "Book", versions: 3, nil)
        let plain = AppWords.startTrackingQuestion(folder: "Book", versions: 1, tools(words: "plainWords"))

        #expect(git.message == "Start tracking “Book” with Git?")
        #expect(git.detail == "Heres runs git init, which creates a repository without commits in a hidden .git folder in “Book”, "
            + "which agents and GitHub can use. The 3 versions Heres kept come along, under refs/heres/, and Heres goes on keeping versions of it.")
        #expect(git.button == "Start Tracking")
        #expect(plain.message == "Start tracking “Book” with Git?")
        #expect(plain.detail == "Heres creates a hidden .git folder in “Book”, which agents and GitHub can use. "
            + "The 1 version Heres kept comes along, and Heres goes on keeping versions of it.")
        #expect(plain.button == "Start Tracking")
    }

    @Test func startingToTrackAFolderWithoutVersionsSaysOnlyWhatItCreates() {
        let git = AppWords.startTrackingQuestion(folder: "Book", versions: nil, nil)
        let plain = AppWords.startTrackingQuestion(folder: "Book", versions: nil, tools(words: "plainWords"))

        #expect(git.detail == "Heres runs git init, which creates a repository without commits in a hidden .git folder in “Book”, "
            + "which agents and GitHub can use.")
        #expect(plain.detail == "Heres creates a hidden .git folder in “Book”, which agents and GitHub can use.")
    }

    @Test(arguments: [(1, "1 version"), (4, "4 versions")])
    func stoppingAHistorySaysItsVersionsGoAndTheFolderStays(count: Int, phrase: String) {
        for words in ["gitTerms", "plainWords"] {
            let text = AppWords.stopHistoryQuestion(folder: "Book", count: count, tools(words: words))

            #expect(text.message == "Stop keeping versions of “Book”?")
            #expect(text.detail == "Heres deletes the \(phrase) it kept of this folder. The folder and its files don't change.")
            #expect(text.button == "Stop and Delete")
        }
    }

    @Test func plainWordsNameGitOnlyToStartTrackingWithIt() {
        let texts: [AppText] = [
            .keepFolderFailed, .folderQuestionDetail, .startTrackingWithGit, .startTracking, .startTrackingDetail, .startTrackingVersion,
            .startTrackingVersions, .startTrackingButton, .stopHistoryDetail,
        ]
        for text in texts {
            let words = AppWords.plainWords[text] ?? ""
            let rest = words.replacing(/(?i)tracking(\s“\{name\}”)? with Git/, with: "").replacing(".git", with: "")
            #expect(rest.firstMatch(of: /(?i)\bgit\b/) == nil, "\(text): \(words)")
        }
    }
}
