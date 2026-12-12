import Foundation
import Testing
import GitCore
import RepoBuilder

private let sha1 = "3f786850e387550fdab836ed7e6dc881de23001e"
private let sha256 = "6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321"

@Suite struct SiteLocationTests {
    @Test(arguments: [
        (sha1 + ".r", sha1 as String?, 0, nil as String?), (sha1 + ".r646f6373", sha1, 0, "docs"), (sha1 + ".r636166c3a9206d656e75", sha1, 0, "café menu"),
        (sha256 + ".r", sha256, 0, nil), ("w0.r", nil, 0, nil), ("w12.r646f6373", nil, 12, "docs"),
    ])
    func aHostNamesTheVersionAndTheFolder(host: String, commit: String?, generation: Int, root: String?) throws {
        let version = try commit.map { SiteVersion.commit(try CommitHash($0)) } ?? .workingTree(generation: generation)
        let location = SiteLocation(version: version, root: try root.map(RepoPath.init))

        #expect(location.host == host)
        #expect(try SiteLocation(host: host) == location)
    }

    @Test(arguments: [
        sha1.uppercased() + ".r", "3f786850e.r", "w01.r", "w-1.r", "w.r", "w99999999999999999999.r", sha1 + ".rzz", sha1 + ".r646", sha1 + ".r646F6373",
        sha1 + ".r2e2e", sha1 + ".r2f646f6373", sha1 + ".rff", sha1, sha1 + ".", sha1 + ".r.x", sha1 + ".r646f6373.x", "x." + sha1 + ".r", "",
    ] as [String])
    func aHostInAnyOtherFormatIsRefusedNamingTheURL(host: String) {
        #expect { try SiteLocation(host: host) } throws: { error in
            guard case GitError.invalidRequest(field: "url", reason: _) = error else { return false }
            return true
        }
    }
}

@Suite struct SiteContentTypeTests {
    @Test(arguments: [
        ("index.html", "text/html; charset=utf-8"), ("old.htm", "text/html; charset=utf-8"), ("styles.css", "text/css; charset=utf-8"),
        ("app.js", "text/javascript; charset=utf-8"), ("app.mjs", "text/javascript; charset=utf-8"), ("data.json", "application/json; charset=utf-8"),
        ("app.js.map", "application/json; charset=utf-8"), ("site.webmanifest", "application/manifest+json"), ("feed.xml", "application/xml"),
        ("robots.txt", "text/plain; charset=utf-8"), ("logo.svg", "image/svg+xml"), ("a.png", "image/png"), ("a.jpg", "image/jpeg"),
        ("a.jpeg", "image/jpeg"), ("a.gif", "image/gif"), ("a.webp", "image/webp"), ("a.avif", "image/avif"), ("a.bmp", "image/bmp"),
        ("favicon.ico", "image/x-icon"), ("f.woff", "font/woff"), ("f.woff2", "font/woff2"), ("f.ttf", "font/ttf"), ("f.otf", "font/otf"),
        ("v.mp4", "video/mp4"), ("v.webm", "video/webm"), ("s.mp3", "audio/mpeg"), ("s.wav", "audio/wav"), ("s.ogg", "audio/ogg"),
        ("doc.pdf", "application/pdf"), ("lib.wasm", "application/wasm"),
    ] as [(String, String)])
    func aServedFileHasTheTypeOfItsExtension(path: String, type: String) {
        #expect(GitClient.siteContentType(of: "assets/" + path) == type)
    }

    @Test(arguments: [("INDEX.HTML", "text/html; charset=utf-8"), ("Photo.JPG", "image/jpeg"), ("Styles.Css", "text/css; charset=utf-8")])
    func anExtensionsCaseIsIgnored(path: String, type: String) {
        #expect(GitClient.siteContentType(of: path) == type)
    }

    @Test(arguments: ["archive.zip", "Makefile", "folder.css/README", ".htaccess"])
    func anyOtherFileIsAnOctetStream(path: String) {
        #expect(GitClient.siteContentType(of: path) == "application/octet-stream")
    }

    @Test(arguments: [
        "<!doctype html><meta charset=\"windows-1252\"><p>Caf\u{e9}</p>",
        "<HTML><HEAD><META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=Shift_JIS\"></HEAD>",
    ])
    func aPageNamingItsCharsetInAMetaTagIsServedWithoutUTF8(page: String) {
        #expect(GitClient.siteContentType(of: "index.html", content: Data(page.utf8)) == "text/html")
    }

    @Test(arguments: [
        "<!doctype html><meta name=\"viewport\" content=\"width=device-width\"><p>charset</p>",
        String(repeating: " ", count: 1_024) + "<meta charset=\"windows-1252\">",
    ])
    func aPageWithoutAMetaCharsetInItsFirst1024BytesIsServedAsUTF8(page: String) {
        #expect(GitClient.siteContentType(of: "index.html", content: Data(page.utf8)) == "text/html; charset=utf-8")
    }

    @Test func aStylesheetStartingWithACharsetRuleIsServedWithoutUTF8() {
        #expect(GitClient.siteContentType(of: "styles.css", content: Data("@charset \"iso-8859-1\";\nbody {}\n".utf8)) == "text/css")
    }

    @Test(arguments: [("styles.css", "body {}\n", "text/css; charset=utf-8"), ("app.js", "@charset \"iso-8859-1\";", "text/javascript; charset=utf-8")])
    func anyOtherFileKeepsTheTypeOfItsExtension(path: String, content: String, type: String) {
        #expect(GitClient.siteContentType(of: path, content: Data(content.utf8)) == type)
    }
}

enum SiteSide: CustomTestStringConvertible, CaseIterable {
    case commit, workingTree

    var testDescription: String { self == .commit ? "at a commit" : "in the working tree" }
}

@Suite(SiteRepo.Scope()) struct SiteFileTests {
    @Test(arguments: SiteSide.allCases, [("/", "index.html"), ("/about/", "about/index.html"), ("/plans", "plans.html"), ("/plans.html", "plans.html")])
    func anAddressServesItsFolderIndexItselfOrItsHTMLFile(side: SiteSide, page: (address: String, path: String)) async throws {
        let repo = try SiteRepo.require()

        let served = try await repo.serve(page.address, side)

        #expect(served == .file(path: page.path, bytes: Data("<p>\(page.path)</p>\n".utf8)))
    }

    @Test(arguments: SiteSide.allCases)
    func aFileIsServedWithItsExactBytes(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/styles.css", side) == .file(path: "styles.css", bytes: stylesBytes))
    }

    @Test(arguments: SiteSide.allCases)
    func anExecutableFileIsServed(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/tool.sh", side) == .file(path: "tool.sh", bytes: Data("<p>tool.sh</p>\n".utf8)))
    }

    @Test(arguments: SiteSide.allCases)
    func aPercentEncodedPathIsDecoded(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/caf%C3%A9.html", side) == .file(path: "café.html", bytes: Data("<p>café.html</p>\n".utf8)))
    }

    @Test(arguments: SiteSide.allCases, [("/about", "/about/"), ("/about?x=1", "/about/?x=1"), ("/about?x=1#team", "/about/?x=1")])
    func aFolderWithAnIndexRedirectsToItsAddressWithATrailingSlashKeepingTheQuery(side: SiteSide, move: (address: String, target: String)) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve(move.address, side) == .redirect(to: move.target))
    }

    @Test(arguments: SiteSide.allCases, ["/missing.html", "/link.html", "/vendor", "/linked/index.html", "/linked/"])
    func aMissingPathASymlinkASubmoduleOrAFileThroughASymlinkedFolderServesThe404Page(side: SiteSide, address: String) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve(address, side) == .notFound(page: notFoundBytes))
    }

    @Test(arguments: SiteSide.allCases)
    func aMissingPathInAFolderWithoutA404PageIsNotFoundWithoutAPage(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/missing.html", side, root: "docs") == .notFound(page: nil))
    }

    @Test(arguments: SiteSide.allCases)
    func aSiteInAFolderServesItsOwnFiles(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/", side, root: "docs") == .file(path: "docs/index.html", bytes: Data("<p>docs/index.html</p>\n".utf8)))
    }

    @Test(arguments: SiteSide.allCases)
    func aFileOverTheLimitIsTooLarge(side: SiteSide) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/large.bin", side) == .tooLarge(size: GitClient.siteFileLimit + 1))
    }

    @Test func aPathWithADotSegmentAnEmptySegmentNULOrABackslashIsNotFoundWithoutReadingGitOrTheDisk() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("index.html", "<p>Home</p>\n")
        try builder.write("404.html", "<p>Not here</p>\n")
        let commit = try CommitHash(builder.commit("Add the site"))
        let client = try await GitClient.open(builder.root, runner: makeRunner(home: builder.directory))
        // a read would fail at the commit, whose objects are gone, and find the 404 page in the working tree
        try FileManager.default.removeItem(at: builder.root.appendingPathComponent(".git"))
        let addresses = ["/../index.html", "/about/../index.html", "/./index.html", "/about/.", "//index.html", "/about//", "/%00.html", "/a%5Cb"]

        for version in [SiteVersion.commit(commit), .workingTree(generation: 0)] {
            for address in addresses {
                #expect(try await client.siteFile(SiteLocation(version: version, root: nil), address: address) == .notFound(page: nil), "\(address)")
            }
        }
    }

    @Test func anUntrackedPageIsServedOnlyInTheWorkingTree() async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/draft", .workingTree) == .file(path: "draft.html", bytes: Data("<p>draft.html</p>\n".utf8)))
        #expect(try await repo.serve("/draft", .commit) == .notFound(page: notFoundBytes))
    }

    @Test func anIgnoredFileIsNotServedInTheWorkingTree() async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/build.log", .workingTree) == .notFound(page: notFoundBytes))
    }

    @Test(arguments: ["/.git/config", "/.git/HEAD", "/.GIT/config"])
    func aFileInTheGitFolderIsNotServedInTheWorkingTree(address: String) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve(address, .workingTree) == .notFound(page: notFoundBytes))
    }

    @Test(arguments: ["/private", "/private/"])
    func anIgnoredFoldersPageIsNotServedOrRedirectedToInTheWorkingTree(address: String) async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve(address, .workingTree) == .notFound(page: notFoundBytes))
    }

    @Test func anIgnoredNotFoundPageIsNotServedInTheWorkingTree() async throws {
        let repo = try SiteRepo.require()

        #expect(try await repo.serve("/missing", .workingTree, root: "private") == .notFound(page: nil))
    }
}

// bytes that aren't UTF-8
private let stylesBytes = Data([0x62, 0x6f, 0x64, 0x79, 0x20, 0x7b, 0x7d, 0xff, 0xfe, 0x0a])
private let notFoundBytes = Data("<p>Not here</p>\n".utf8)

private struct SiteRepo: Sendable {
    @TaskLocal static var current: SiteRepo?

    let home: URL, root: URL
    let client: GitClient
    let commit: CommitHash

    static func require() throws -> SiteRepo {
        try #require(current, "SiteFileTests needs the SiteRepo.Scope trait")
    }

    struct Scope: SuiteTrait, TestScoping {
        func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
            let builder = try RepoBuilder()
            defer { try? builder.remove() }
            let repo = try await SiteRepo.build(builder)
            try await SiteRepo.$current.withValue(repo) { try await function() }
        }
    }

    func location(_ side: SiteSide, root: String? = nil) throws -> SiteLocation {
        SiteLocation(version: side == .commit ? .commit(commit) : .workingTree(generation: 3), root: try root.map(RepoPath.init))
    }

    func serve(_ address: String, _ side: SiteSide, root: String? = nil) async throws -> SiteFile {
        try await client.siteFile(try location(side, root: root), address: address)
    }

    private static func build(_ repo: RepoBuilder) async throws -> SiteRepo {
        for path in ["index.html", "about/index.html", "plans.html", "café.html", "docs/index.html"] { try repo.write(path, "<p>\(path)</p>\n") }
        try repo.write("tool.sh", "<p>tool.sh</p>\n")
        try repo.chmod("tool.sh", 0o755)
        try repo.write("styles.css", bytes: stylesBytes)
        try repo.write("404.html", String(decoding: notFoundBytes, as: UTF8.self))
        try repo.write("large.bin", bytes: Data(count: GitClient.siteFileLimit + 1))
        try repo.write(".gitignore", "*.log\nprivate/\n")
        try repo.symlink("link.html", to: "plans.html")
        try repo.symlink("linked", to: "about")
        let vendor = repo.builder(forWorktree: repo.root.appendingPathComponent("vendor"))
        try repo.initRepository(in: "vendor")
        try vendor.write("lib.txt", "lib\n")
        try vendor.commit("Start the library")
        let commit = try CommitHash(repo.commit("Add the site"))
        try repo.write("draft.html", "<p>draft.html</p>\n")
        try repo.write("build.log", "built\n")
        try repo.write("private/index.html", "<p>private/index.html</p>\n")
        try repo.write("private/404.html", "<p>Private 404</p>\n")
        let client = try await GitClient.open(repo.root, runner: makeRunner(home: repo.directory))
        return SiteRepo(home: repo.directory, root: repo.root, client: client, commit: commit)
    }
}

private func makeRunner(home: URL) throws -> GitRunner {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "XDG_CONFIG_HOME": home.path]) { $1 }
    return GitRunner(git: try GitLocator.find(), environment: environment)
}
