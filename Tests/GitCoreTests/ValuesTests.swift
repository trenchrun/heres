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
}
