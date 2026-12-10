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
}
