import Testing
import GitCore

@Suite struct ValuesTests {
    @Test(arguments: ["abcd", "0123456789abcdef0123456789abcdef01234567", String(repeating: "f", count: 64)])
    func commitHashAcceptsFourToSixtyFourLowercaseHexCharacters(raw: String) throws {
        #expect(try CommitHash(raw).value == raw)
    }

    @Test(arguments: ["", "abc", String(repeating: "a", count: 65)])
    func commitHashRejectsTheWrongLength(raw: String) {
        #expect(throws: GitError.self) { try CommitHash(raw) }
    }

    @Test(arguments: ["ABCD", "abcg", "-abc", "ab cd", "HEAD"])
    func commitHashRejectsCharactersOtherThanLowercaseHex(raw: String) {
        #expect(throws: GitError.self) { try CommitHash(raw) }
    }

    @Test func commitHashErrorNamesTheField() {
        #expect {
            try CommitHash("xyz")
        } throws: { error in
            guard case GitError.invalidRequest(field: "hash", reason: _) = error else { return false }
            return true
        }
    }

    @Test(arguments: ["1f3a", "0000", "abcd"])
    func reviewCodeAcceptsFourLowercaseHexCharacters(raw: String) throws {
        #expect(try ReviewCode(raw).value == raw)
    }

    @Test(arguments: ["", "1f3", "1f3a0", "1F3A", "1f3g", "1f3 ", ".*.*", "１f3a"])
    func reviewCodeRejectsAnythingElseNamingTheField(raw: String) {
        #expect {
            try ReviewCode(raw)
        } throws: { error in
            guard case GitError.invalidRequest(field: "code", reason: _) = error else { return false }
            return true
        }
    }

    @Test(arguments: ["session_0123456789", "session_01AbCdEfGhIjKlMnOpQrStUv", "session_" + String(repeating: "z", count: 64)])
    func cloudSessionAcceptsTenToSixtyFourLettersAndDigits(raw: String) throws {
        #expect(try CloudSession(raw).value == raw)
    }

    @Test(arguments: [
        "", "session_", "0123456789", "sessions_0123456789", "Session_0123456789", "session_012345678", "session_" + String(repeating: "z", count: 65),
        "session_01234/6789", "session_01234 6789", "session_0123456789\n", "session_01234_6789", "-session_0123456789", "session_-0123456789",
        "session_012345678é", "session_０１２３４５６７８９",
    ])
    func cloudSessionRejectsAnythingElseNamingTheField(raw: String) {
        #expect {
            try CloudSession(raw)
        } throws: { error in
            guard case GitError.invalidRequest(field: "session", reason: _) = error else { return false }
            return true
        }
    }

    @Test func aCloudSessionsAddressIsItsPageOnClaudeAI() throws {
        #expect(try CloudSession("session_01AbCdEfGh").url.absoluteString == "https://claude.ai/code/session_01AbCdEfGh")
    }

    @Test(arguments: ["refs/heads/main", "refs/heads/feature/a", "refs/remotes/origin/main", "refs/tags/v1.0", "refs/heads/-x"])
    func refNameAcceptsRefsUnderHeadsRemotesAndTags(raw: String) throws {
        #expect(try RefName(raw).value == raw)
    }

    @Test(arguments: ["main", "HEAD", "refs/notes/commits", "refs/stash", "refs/headsX/main", "-refs/heads/main", "/refs/heads/main"])
    func refNameRejectsNamesOutsideTheThreePrefixes(raw: String) {
        #expect(throws: GitError.self) { try RefName(raw) }
    }

    @Test(arguments: ["refs/heads/a\tb", "refs/heads/a\nb", "refs/heads/a\u{0}b", "refs/heads/a\u{7f}b"])
    func refNameRejectsControlCharacters(raw: String) {
        #expect(throws: GitError.self) { try RefName(raw) }
    }

    @Test func refNameRejectsSpaces() {
        #expect(throws: GitError.self) { try RefName("refs/heads/my branch") }
    }

    @Test func refNameRejectsDoubleDots() {
        #expect(throws: GitError.self) { try RefName("refs/heads/a..b") }
    }

    @Test func refNameRejectsAtBrace() {
        #expect(throws: GitError.self) { try RefName("refs/heads/main@{1}") }
    }

    @Test(arguments: ["refs/heads/", "refs/heads/feature/"])
    func refNameRejectsATrailingSlash(raw: String) {
        #expect(throws: GitError.self) { try RefName(raw) }
    }

    @Test func refNameRejectsATrailingLockSuffix() {
        #expect(throws: GitError.self) { try RefName("refs/heads/main.lock") }
    }

    @Test(arguments: ["README.md", "src/app/main.txt", "données/naïve.txt", "-p", "a b/c"])
    func repoPathAcceptsRelativePaths(raw: String) throws {
        #expect(try RepoPath(raw).value == raw)
    }

    @Test func repoPathRejectsAnEmptyPath() {
        #expect(throws: GitError.self) { try RepoPath("") }
    }

    @Test func repoPathRejectsNUL() {
        #expect(throws: GitError.self) { try RepoPath("a\u{0}b") }
    }

    @Test func repoPathRejectsALeadingSlash() {
        #expect(throws: GitError.self) { try RepoPath("/etc/passwd") }
    }

    @Test(arguments: [
        ("a/../b", "contains a \"..\" component"), ("..", "contains a \"..\" component"), ("./a", "contains a \".\" component"),
        ("a/.", "contains a \".\" component"), ("a//b", "contains an empty component"), ("a/", "contains an empty component"),
    ])
    func repoPathRejectsDotAndDotDotAndEmptyComponents(raw: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: "path", reason: reason)) { try RepoPath(raw) }
    }

    @Test(arguments: [".gitignore", "..x", "a/.b", "a/b..", "...", ".a/b"])
    func repoPathAcceptsOtherComponentsWithDots(raw: String) throws {
        #expect(try RepoPath(raw).value == raw)
    }

    @Test(arguments: ["HEAD", "HEAD~2", "v1.0", "abc1234", "main^{commit}", "feature/a-b", "naïve", String(repeating: "a", count: 256)])
    func revisionAcceptsWhatGitReadsAsOneRevision(raw: String) throws {
        #expect(try Revision(raw).value == raw)
    }

    @Test func revisionRejectsAnEmptyRevision() {
        #expect(throws: GitError.invalidRequest(field: "revision", reason: "is empty")) { try Revision("") }
    }

    @Test(arguments: [String(repeating: "a", count: 257), String(repeating: "é", count: 129)])
    func revisionRejectsMoreThan256Bytes(raw: String) {
        #expect(throws: GitError.self) { try Revision(raw) }
    }

    @Test func revisionRejectsNUL() {
        #expect(throws: GitError.self) { try Revision("HEAD\u{0}~1") }
    }

    @Test(arguments: ["HEAD\n", "a\tb", "HEAD\u{1b}", "HEAD\u{7f}"])
    func revisionRejectsControlCharacters(raw: String) {
        #expect(throws: GitError.self) { try Revision(raw) }
    }

    @Test(arguments: ["-n", "--all", "-"])
    func revisionRejectsALeadingDash(raw: String) {
        #expect(throws: GitError.self) { try Revision(raw) }
    }

    @Test func lineRangeReadsOneLine() throws {
        let lines = try LineRange("40", side: .new)

        #expect(lines == (try LineRange(side: .new, start: 40, end: 40)))
        #expect(lines.text == "40")
    }

    @Test func lineRangeReadsARange() throws {
        let lines = try LineRange("40-58", side: .old)

        #expect(lines == (try LineRange(side: .old, start: 40, end: 58)))
        #expect(lines.text == "40-58")
    }

    @Test func lineRangeWritesARangeOfOneLineAsOneNumber() throws {
        #expect(try LineRange("7-7", side: .new).text == "7")
    }

    @Test(arguments: ["", "0", "0-3", "58-40", "-4", "+4", "4-", "a", "4,8", " 4", "4 ", "1-2-3", "1234567890", "٤", "4-５"])
    func lineRangeRejectsTextOtherThanOneOrTwoPositiveNumbersInOrder(text: String) {
        #expect {
            try LineRange(text, side: .new)
        } throws: { error in
            guard case GitError.invalidRequest(field: "lines", reason: _) = error else { return false }
            return true
        }
    }

    @Test(arguments: [(0, 0), (0, 3), (5, 4), (-1, 2)])
    func lineRangeRejectsAStartBelowOneOrAfterTheEnd(start: Int, end: Int) {
        #expect {
            try LineRange(side: .new, start: start, end: end)
        } throws: { error in
            guard case GitError.invalidRequest(field: "lines", reason: _) = error else { return false }
            return true
        }
    }
}
