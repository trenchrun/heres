import Foundation
import Testing
import GitCore

private let sha1 = "0123456789abcdef0123456789abcdef01234567"
private let sha256 = String(repeating: "ab", count: 32)

private func invalidField(_ error: any Error) -> String? {
    guard case GitError.invalidRequest(field: let field, reason: _) = error else { return nil }
    return field
}

private func link(_ string: String) -> URL {
    URL(string: string)!
}

@Suite struct OpenTargetTests {
    @Test func aTargetsURLHasTheDocumentedForm() throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash(sha1), file: RepoPath("src/a.txt"))

        #expect(target.url.absoluteString == "gitview://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt")
    }

    @Test func theDocumentedFormReads() throws {
        let target = try OpenTarget(url: link("gitview://open?repo=/tmp/repo&commit=\(sha1)&file=src/a.txt"))

        #expect(target.folder.path == "/tmp/repo")
        #expect(target.commit == (try CommitHash(sha1)))
        #expect(target.file == (try RepoPath("src/a.txt")))
    }

    @Test func aFolderAloneReads() throws {
        let target = try OpenTarget(url: link("gitview://open?repo=/tmp/repo"))

        #expect(target.folder.path == "/tmp/repo")
        #expect(target.commit == nil)
        #expect(target.file == nil)
    }

    @Test func aStrayAmpersandIsIgnored() throws {
        #expect(try OpenTarget(url: link("gitview://open?&repo=/tmp/repo&")).folder.path == "/tmp/repo")
    }

    @Test func aPlusSignReadsAsAPlusSign() throws {
        let target = try OpenTarget(url: link("gitview://open?repo=/tmp/c++&commit=\(sha1)&file=a+b.txt"))

        #expect(target.folder.path == "/tmp/c++")
        #expect(target.file == (try RepoPath("a+b.txt")))
    }

    @Test(arguments: [
        ("/tmp/my repo", "src/a b.txt"),
        ("/tmp/a&b=c", "x&y=z.txt"),
        ("/tmp/#1?", "notes/#2?.md"),
        ("/tmp/c++", "a+b.txt"),
        ("/tmp/100%", "50%20off.txt"),
        ("/Users/me/données", "dossier/naïve 日本.txt"),
    ])
    func aTargetRoundTripsThroughItsURL(folder: String, file: String) throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: folder, isDirectory: true), commit: CommitHash(sha1), file: RepoPath(file))

        let read = try OpenTarget(url: target.url)

        #expect(read == target)
        #expect(read.folder.path == folder)
        #expect(read.file?.value == file)
    }

    @Test func aTargetWithoutAFileRoundTrips() throws {
        let target = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo", isDirectory: true), commit: CommitHash(sha256), file: nil)

        #expect(try OpenTarget(url: target.url) == target)
    }

    @Test func aFolderWithoutATrailingSlashEqualsTheSameFolderWithOne() throws {
        let plain = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: nil)
        let directory = try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo/", isDirectory: true), commit: nil, file: nil)

        #expect(plain == directory)
    }

    @Test(arguments: ["http://open?repo=/tmp/repo", "file:///tmp/repo"])
    func anotherSchemeNamesTheScheme(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "scheme" }
    }

    @Test(arguments: ["gitview://close?repo=/tmp/repo", "gitview:open?repo=/tmp/repo"])
    func anotherHostNamesTheHost(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "host" }
    }

    @Test(arguments: ["gitview://open/x?repo=/tmp/repo", "gitview://open?repo=/tmp/a#b", "gitview://me@open?repo=/tmp/repo", "gitview://open:1?repo=/tmp/repo"])
    func aPathFragmentUserOrPortNamesTheURL(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "url" }
    }

    @Test(arguments: ["gitview://open", "gitview://open?", "gitview://open?repo", "gitview://open?repo=", "gitview://open?repo=tmp/repo", "gitview://open?repo=/tmp/a%00b"])
    func aMissingEmptyOrRelativeRepoNamesTheRepo(string: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == "repo" }
    }

    @Test(arguments: ["HEAD", "", "0123456", String(repeating: "a", count: 39), sha1.uppercased(), sha1 + "0"])
    func aCommitOtherThanAFullHashNamesTheCommit(commit: String) {
        #expect { try OpenTarget(url: link("gitview://open?repo=/tmp/repo&commit=\(commit)")) } throws: { invalidField($0) == "commit" }
    }

    @Test func aFileWithoutACommitNamesTheFile() {
        #expect { try OpenTarget(url: link("gitview://open?repo=/tmp/repo&file=a.txt")) } throws: { invalidField($0) == "file" }
    }

    @Test(arguments: ["", "/etc/passwd"])
    func aFileThatRepoPathRejectsNamesTheFile(file: String) {
        #expect { try OpenTarget(url: link("gitview://open?repo=/tmp/repo&commit=\(sha1)&file=\(file)")) } throws: { invalidField($0) == "file" }
    }

    @Test(arguments: [
        ("gitview://open?repo=/tmp/a&repo=/tmp/b", "repo"),
        ("gitview://open?repo=/tmp/repo&commit=\(sha1)&commit=\(sha1)", "commit"),
        ("gitview://open?repo=/tmp/repo&commit=\(sha1)&file=a.txt&file=b.txt", "file"),
    ])
    func aDuplicatedParameterNamesIt(string: String, field: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        ("gitview://open?repo=/tmp/repo&range=a..b", "range"),
        ("gitview://open?range=a..b", "range"),
        ("gitview://open?Repo=/tmp/repo", "Repo"),
    ])
    func anUnknownParameterNamesIt(string: String, field: String) {
        #expect { try OpenTarget(url: link(string)) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [link("https://example.com/repo"), link("tmp/repo")])
    func theMemberwiseInitRejectsAFolderThatIsntAnAbsoluteFileURL(folder: URL) {
        #expect { try OpenTarget(folder: folder, commit: nil, file: nil) } throws: { invalidField($0) == "repo" }
    }

    @Test func theMemberwiseInitRejectsAnAbbreviatedCommit() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: CommitHash("0123456"), file: nil)
        } throws: { invalidField($0) == "commit" }
    }

    @Test func theMemberwiseInitRejectsAFileWithoutACommit() {
        #expect {
            try OpenTarget(folder: URL(fileURLWithPath: "/tmp/repo"), commit: nil, file: RepoPath("a.txt"))
        } throws: { invalidField($0) == "file" }
    }
}
