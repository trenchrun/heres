import AppKit
import Testing
@testable import Heres

private func feed(
    tag: String = "v0.6.0", page: String? = "https://github.com/trenchrun/heres/releases/tag/v0.6.0",
    assets: [String: String] = ["arm64.tar.gz": "https", "arm64.tar.gz.sha256": "https", "arm64.dmg": "https"]
) -> Data {
    let version = tag.dropFirst()
    let entries = assets.sorted { $0.key < $1.key }.map { suffix, scheme in
        let name = "heres-\(version)-\(suffix)"
        let url = scheme == "file" ? "file:///tmp/\(name)" : "\(scheme)://github.com/trenchrun/heres/releases/download/\(tag)/\(name)"
        return #"{"name": "\#(name)", "size": 1, "browser_download_url": "\#(url)"}"#
    }
    let pageField = page.map { #""html_url": "\#($0)", "# } ?? ""
    return Data(#"{"tag_name": "\#(tag)", \#(pageField)"draft": false, "assets": [\#(entries.joined(separator: ", "))]}"#.utf8)
}

private func refusal(_ data: Data, feedIsFile: Bool = false) -> String? {
    do throws(UpdateError) {
        _ = try Release.parse(data, feedIsFile: feedIsFile)
        return nil
    } catch {
        return error.message
    }
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-updates-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func bundle(in folder: URL) throws -> URL {
    let bundle = folder.appendingPathComponent("Applications/Heres.app", isDirectory: true)
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    return bundle
}

final class StubFeed: URLProtocol {
    static let replies: [String: (status: Int, body: Data)] = [
        "/latest": (200, feed()), "/old": (200, feed(tag: "v0.1.0", page: "https://github.com/trenchrun/heres/releases/tag/v0.1.0")),
        "/404": (404, Data(#"{"message": "Not Found"}"#.utf8)), "/403": (403, Data(#"{"message": "API rate limit exceeded"}"#.utf8)),
        "/429": (429, Data()), "/500": (500, Data("Internal Server Error".utf8)),
    ]

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubFeed.self]
        return URLSession(configuration: configuration)
    }()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let headersSent = request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json"
            && request.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2022-11-28"
            && request.value(forHTTPHeaderField: "User-Agent") == "Heres/0.5.0"
        let reply = headersSent ? Self.replies["/" + request.url!.lastPathComponent] ?? (status: 418, body: Data()) : (status: 400, body: Data())
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor private final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor private func checker(
    _ path: String = "/latest", eligibility: Eligibility = .canInstall, clock: Clock = Clock()
) -> (UpdateChecker, UserDefaults) {
    let suite = "heres-updates-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let checker = UpdateChecker(
        feed: URL(string: "https://api.github.test/repos/trenchrun/heres\(path)")!, current: AppVersion("0.5.0")!, eligibility: eligibility,
        defaults: defaults, session: StubFeed.session, now: { clock.now }
    )
    return (checker, defaults)
}

@MainActor private func failure(_ checker: UpdateChecker) async -> String? {
    do throws(UpdateError) {
        _ = try await checker.check()
        return nil
    } catch {
        return error.message
    }
}

@Suite struct UpdatesTests {
    @Test func aFullReplyParses() throws {
        let release = try Release.parse(feed(), feedIsFile: false)

        let download = "https://github.com/trenchrun/heres/releases/download/v0.6.0/"
        #expect(release == Release(
            version: AppVersion("0.6.0")!, page: URL(string: "https://github.com/trenchrun/heres/releases/tag/v0.6.0")!,
            archive: URL(string: download + "heres-0.6.0-arm64.tar.gz")!, checksum: URL(string: download + "heres-0.6.0-arm64.tar.gz.sha256")!,
            diskImage: URL(string: download + "heres-0.6.0-arm64.dmg")!
        ))
    }

    @Test(arguments: ["0.6.0", "v0.6.0.1", "v0.6"])
    func aTagThatIsntVThreeNumbersIsRefused(tag: String) {
        #expect(refusal(feed(tag: tag)) == "The release's tag \(tag) isn't v<major>.<minor>.<patch>.")
    }

    @Test func aMissingAssetIsRefusedByName() {
        let data = feed(assets: ["arm64.tar.gz": "https", "arm64.dmg": "https"])

        #expect(refusal(data) == "The release has no asset named heres-0.6.0-arm64.tar.gz.sha256.")
    }

    @Test func aMissingFieldIsRefusedByName() {
        #expect(refusal(feed(page: nil)) == "The release feed has no html_url.")
    }

    @Test func aReplyThatIsntAnObjectIsRefused() {
        #expect(refusal(Data("[]".utf8)) == "The release feed wasn't the JSON object Heres expected.")
    }

    @Test func anHTTPAssetIsRefusedByName() {
        let data = feed(assets: ["arm64.tar.gz": "https", "arm64.tar.gz.sha256": "https", "arm64.dmg": "http"])

        let address = "http://github.com/trenchrun/heres/releases/download/v0.6.0/heres-0.6.0-arm64.dmg"
        #expect(refusal(data) == "The release's heres-0.6.0-arm64.dmg isn't at an https address: \(address)")
    }

    @Test func fileAssetsAreAcceptedForAFileFeed() throws {
        let data = feed(assets: ["arm64.tar.gz": "file", "arm64.tar.gz.sha256": "file", "arm64.dmg": "file"])

        #expect(try Release.parse(data, feedIsFile: true).diskImage == URL(fileURLWithPath: "/tmp/heres-0.6.0-arm64.dmg"))
    }

    @Test func fileAssetsAreRefusedForAWebFeed() {
        let data = feed(assets: ["arm64.tar.gz": "file", "arm64.tar.gz.sha256": "https", "arm64.dmg": "https"])

        #expect(refusal(data) == "The release's heres-0.6.0-arm64.tar.gz isn't at an https address: file:///tmp/heres-0.6.0-arm64.tar.gz")
    }

    @Test func versionsOrderByEachNumber() {
        #expect(AppVersion("1.10.0")! > AppVersion("1.9.9")!)
        #expect(AppVersion("2.0.0")! > AppVersion("1.99.99")!)
        #expect(AppVersion("0.5.1")! > AppVersion("0.5.0")!)
    }

    @Test func equalVersionsAreEqual() {
        #expect(AppVersion("0.5.0")! == AppVersion("0.5.0")!)
        #expect(AppVersion("0.5.0")!.description == "0.5.0")
    }

    @Test(arguments: ["", "1.2", "1.2.3.4", "1.2.x", "1..3", "v1.2.3", "1.2.-3", "1.2.+3", "1.2.3 "])
    func textThatIsntThreeNumbersIsntAVersion(text: String) {
        #expect(AppVersion(text) == nil)
    }

    @Test func aCaskroomLinkToTheBundleIsHomebrew() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundle = try bundle(in: folder), caskroom = folder.appendingPathComponent("Caskroom", isDirectory: true)
        let version = caskroom.appendingPathComponent("heres/0.5.0", isDirectory: true)
        try FileManager.default.createDirectory(at: version, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: version.appendingPathComponent("Heres.app"), withDestinationURL: bundle)

        let eligibility = Eligibility.check(bundleURL: bundle, teamID: nil, caskrooms: [caskroom], fileManager: .default)

        #expect(eligibility == .homebrew)
    }

    @Test func aCaskroomLinkToAnotherCopyIsntHomebrew() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundle = try bundle(in: folder), other = folder.appendingPathComponent("Other/Heres.app", isDirectory: true)
        let version = folder.appendingPathComponent("Caskroom/heres/0.5.0", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: version, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: version.appendingPathComponent("Heres.app"), withDestinationURL: other)

        let caskroom = folder.appendingPathComponent("Caskroom", isDirectory: true)
        #expect(Eligibility.check(bundleURL: bundle, teamID: "ABCDE12345", caskrooms: [caskroom], fileManager: .default) == .canInstall)
    }

    @Test func noTeamIsUnsigned() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let eligibility = Eligibility.check(bundleURL: try bundle(in: folder), teamID: nil, caskrooms: [], fileManager: .default)

        #expect(eligibility == .unsigned)
    }

    @Test func aTranslocatedPathIsItsLocation() {
        let bundle = URL(fileURLWithPath: "/private/var/folders/x/T/AppTranslocation/2F3A-41B6/d/Heres.app", isDirectory: true)

        let eligibility = Eligibility.check(bundleURL: bundle, teamID: "ABCDE12345", caskrooms: [], fileManager: .default)

        #expect(eligibility == .location(.translocated))
    }

    @Test func aFolderWithoutWritePermissionIsNotWritable() throws {
        let folder = try temporaryFolder()
        let bundle = try bundle(in: folder), applications = bundle.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: applications.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: applications.path)
            try? FileManager.default.removeItem(at: folder)
        }

        let eligibility = Eligibility.check(bundleURL: bundle, teamID: "ABCDE12345", caskrooms: [], fileManager: .default)

        #expect(eligibility == .notWritable)
    }

    @Test func aSignedCopyInAWritableFolderCanInstall() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let eligibility = Eligibility.check(bundleURL: try bundle(in: folder), teamID: "ABCDE12345", caskrooms: [], fileManager: .default)

        #expect(eligibility == .canInstall)
    }

    @MainActor @Test func aDueCheckShowsTheNewerRelease() async throws {
        let (checker, _) = checker()

        #expect(await checker.checkIfDue()?.version == AppVersion("0.6.0"))
    }

    @MainActor @Test func aCheckWithin24HoursIsntDue() async throws {
        let clock = Clock()
        let (checker, defaults) = checker(clock: clock)
        defaults.set(clock.now.addingTimeInterval(-23 * 3600), forKey: "lastUpdateCheck")

        #expect(await checker.checkIfDue() == nil)
    }

    @MainActor @Test func aCheckAfter24HoursIsDue() async throws {
        let clock = Clock()
        let (checker, defaults) = checker(clock: clock)
        defaults.set(clock.now.addingTimeInterval(-24 * 3600), forKey: "lastUpdateCheck")

        #expect(await checker.checkIfDue() != nil)
    }

    @MainActor @Test func theSwitchOffStopsAutomaticChecks() async throws {
        let (checker, defaults) = checker()
        defaults.set(false, forKey: "checksForUpdates")

        #expect(await checker.checkIfDue() == nil)
        #expect(defaults.object(forKey: "lastUpdateCheck") == nil)
    }

    @MainActor @Test(arguments: [Eligibility.homebrew, .unsigned, .location(.readOnly), .notWritable])
    func onlyACopyThatCanInstallChecksAutomatically(eligibility: Eligibility) async throws {
        let (checker, defaults) = checker(eligibility: eligibility)

        #expect(await checker.checkIfDue() == nil)
        #expect(defaults.object(forKey: "lastUpdateCheck") == nil)
    }

    @MainActor @Test func aSkippedVersionIsntShownAutomatically() async throws {
        let (checker, _) = checker()
        checker.skip(AppVersion("0.6.0")!)

        #expect(await checker.checkIfDue() == nil)
    }

    @MainActor @Test func aSkippedVersionIsStillShownWhenAsked() async throws {
        let (checker, defaults) = checker()
        defaults.set(false, forKey: "checksForUpdates")
        checker.skip(AppVersion("0.6.0")!)

        #expect(try await checker.check()?.version == AppVersion("0.6.0"))
    }

    @MainActor @Test func aSuccessfulCheckRecordsItsTime() async throws {
        let clock = Clock()
        let (checker, defaults) = checker(clock: clock)

        _ = await checker.checkIfDue()

        #expect(defaults.object(forKey: "lastUpdateCheck") as? Date == clock.now)
    }

    @MainActor @Test func aFailedCheckRecordsNothing() async throws {
        let (checker, defaults) = checker("/500")

        #expect(await checker.checkIfDue() == nil)
        #expect(defaults.object(forKey: "lastUpdateCheck") == nil)
    }

    @MainActor @Test func theSameOrAnOlderReleaseIsUpToDate() async throws {
        let (checker, _) = checker("/old")

        #expect(try await checker.check() == nil)
    }

    @MainActor @Test func noReleaseYetIsUpToDate() async throws {
        let (checker, _) = checker("/404")

        #expect(try await checker.check() == nil)
    }

    @MainActor @Test(arguments: ["/403", "/429"])
    func GitHubsLimitAsksToTryAgainLater(path: String) async {
        let (checker, _) = checker(path)

        #expect(await failure(checker) == "GitHub's limit for update checks was reached. Try again in an hour.")
    }

    @MainActor @Test func anotherStatusNamesItself() async {
        let (checker, _) = checker("/500")

        #expect(await failure(checker) == "GitHub answered the update check with status 500.")
    }

    @MainActor @Test(arguments: [(UpdateState.checking, "Cancel"), (.upToDate, "OK"), (.failed("The feed is down."), "OK")])
    func aLoneButtonSitsAtTheTrailingEdge(state: UpdateState, title: String) throws {
        _ = NSApplication.shared
        let (checker, _) = checker()
        let controller = UpdateWindowController(updates: checker, install: nil, onClose: {})
        controller.display(state)
        let content = try #require(controller.window?.contentView)
        content.layoutSubtreeIfNeeded()

        let button = try #require(subviews(of: content).compactMap { $0 as? NSButton }.first { $0.title == title })
        // the layout pins the alignment rect; on some macOS versions a push button's frame reaches past it for the bezel
        let edge = button.convert(button.alignmentRect(forFrame: button.bounds), to: content).maxX
        #expect(abs(edge - (content.bounds.maxX - 20)) < 1)
    }
}

@MainActor private func subviews(of view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(subviews(of:))
}
