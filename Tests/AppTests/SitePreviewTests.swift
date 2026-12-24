import Foundation
import GitCore
import Testing
@testable import Heres

private let host = "w4.r"
private let otherHost = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.r"

private let version = String(repeating: "c", count: 40)
private let otherVersion = String(repeating: "d", count: 40)

private func url(_ string: String) -> URL {
    URL(string: string)!
}

private func text(_ response: SiteResponse) -> String {
    String(decoding: response.body, as: UTF8.self)
}

private func frame(x: Double, y: Double, width: Double, height: Double) -> PreviewFrame {
    PreviewFrame(
        side: .after, site: .files(SiteLocation(version: .workingTree(generation: 0), root: nil)), address: "/", x: x, y: y, width: width, height: height,
        visible: true
    )
}

private func json(_ text: String) -> String {
    "\"" + text + "\""
}

private func mark(
    kind: String = "pin", quote: String = json("Care"), rect: String = #"{"x": -4, "y": 10.5, "width": 200, "height": 0}"#, element: [String: String] = [:]
) -> String {
    let fields = [
        "tag": json("h1"), "index": "0", "id": "null", "classes": json("lead"), "path": json("main > h1"), "html": #""<h1 class=\"lead\">""#,
    ].merging(element) { $1 }
    let object = fields.sorted { $0.key < $1.key }.map { "\(json($0.key)): \($0.value)" }.joined(separator: ", ")
    return #"{"kind": "\#(kind)", "quote": \#(quote), "rect": \#(rect), "element": {\#(object)}}"#
}

private func message(_ text: String) -> PreviewMessage? {
    PreviewMessage(try! JSONSerialization.jsonObject(with: Data(text.utf8)))
}

private func encoded(_ fields: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
}

@Suite struct SitePreviewTests {
    @Suite struct Responses {
        @Test func aFileIsServedWithItsContentTypeAndLength() {
            let response = SiteResponse.make(.success(.file(path: "css/site.css", bytes: Data("p{}".utf8))), address: "/css/site.css", method: "GET")

            #expect(response == SiteResponse(status: 200, headers: ["Content-Type": "text/css; charset=utf-8", "Content-Length": "3"], body: Data("p{}".utf8)))
        }

        @Test func headSendsAFilesHeadersWithoutItsBody() {
            let response = SiteResponse.make(.success(.file(path: "index.html", bytes: Data("<p>hi</p>".utf8))), address: "/", method: "HEAD")

            #expect(response == SiteResponse(status: 200, headers: ["Content-Type": "text/html; charset=utf-8", "Content-Length": "9"], body: Data()))
        }

        @Test func aRedirectIsAPageThatRefreshesToTheEscapedAddress() {
            let response = SiteResponse.make(.success(.redirect(to: "/about/?a=1&b=\"2\"")), address: "/about?a=1&b=\"2\"", method: "GET")

            #expect(response.status == 200)
            #expect(response.headers["Content-Type"] == "text/html; charset=utf-8")
            #expect(text(response).contains("<meta http-equiv=\"refresh\" content=\"0; url=/about/?a=1&amp;b=&quot;2&quot;\">"))
            #expect(response.headers["Content-Length"] == String(response.body.count))
        }

        @Test func aMissingAddressServesTheFoldersNotFoundPage() {
            let page = Data("<h1>Lost</h1>".utf8)

            let response = SiteResponse.make(.success(.notFound(page: page)), address: "/nope", method: "GET")

            #expect(response == SiteResponse(status: 404, headers: ["Content-Type": "text/html; charset=utf-8", "Content-Length": "13"], body: page))
        }

        @Test func aMissingAddressWithoutANotFoundPageServesHeresPageNamingItEscaped() {
            let response = SiteResponse.make(.success(.notFound(page: nil)), address: "/%3Cb%3E&x", method: "GET")

            #expect(response.status == 404)
            #expect(response.headers["Content-Type"] == "text/html; charset=utf-8")
            #expect(text(response).contains("/&lt;b&gt;&amp;x isn't in this version of the site."))
            #expect(!text(response).contains("<b>"))
        }

        @Test func aFileOver16MiBAnswers413() {
            let response = SiteResponse.make(.success(.tooLarge(size: 20 << 20)), address: "/big.mp4", method: "GET")

            #expect(response.status == 413)
            #expect(response.headers["Content-Type"] == "text/plain; charset=utf-8")
            #expect(text(response) == "This file is over 16 MiB.")
        }

        @Test func contentsNotDownloadedAnswers503WithItsMessage() {
            let response = SiteResponse.make(.failure(.contentsNotDownloaded), address: "/", method: "GET")

            #expect(response.status == 503)
            #expect(response.headers["Content-Type"] == "text/plain; charset=utf-8")
            #expect(text(response) == "This partial clone doesn't have these files' contents yet; they need downloading from its remote.")
        }

        @Test func anotherFailureAnswers500WithItsMessage() {
            let response = SiteResponse.make(.failure(.failed(exitCode: 128, stderr: "fatal: bad object")), address: "/", method: "GET")

            #expect(response.status == 500)
            #expect(response.headers["Content-Type"] == "text/plain; charset=utf-8")
            #expect(text(response) == "fatal: bad object")
        }

        @Test func aRefusedHostAnswers400() {
            let response = SiteResponse.make(nil, address: "/", method: "GET")

            #expect(response.status == 400)
            #expect(response.headers["Content-Type"] == "text/plain; charset=utf-8")
            #expect(!response.body.isEmpty)
        }

        @Test(arguments: ["POST", "PUT", "OPTIONS"])
        func aMethodOtherThanGetOrHeadAnswers405WithoutABody(method: String) {
            let response = SiteResponse.make(.success(.file(path: "index.html", bytes: Data("x".utf8))), address: "/", method: method)

            #expect(response == SiteResponse(status: 405, headers: ["Content-Length": "0"], body: Data()))
        }
    }

    @Suite struct Pictures {
        private func kept(_ address: String) throws -> (SitePicture, [Int: Data]) {
            let picture = SitePicture(version: try CommitHash(version), address: address, takenAt: Date(timeIntervalSince1970: 1_700_000_000), cut: [])
            return (picture, [1280: Data("wide".utf8), 390: Data("narrow".utf8)])
        }

        @Test func aPicturesPageHoldsBothWidthsImages() throws {
            let response = SiteResponse.picture(try kept("/pricing"), address: "/pricing")

            #expect(response.status == 200)
            #expect(response.headers["Content-Type"] == "text/html; charset=utf-8")
            #expect(response.headers["Content-Length"] == String(response.body.count))
            #expect(text(response).contains("src=\"data:image/jpeg;base64,d2lkZQ==\""))
            #expect(text(response).contains("src=\"data:image/jpeg;base64,bmFycm93\""))
        }

        @Test func aPicturesPageAllowsOnlyItsOwnImagesAndStyle() throws {
            let response = SiteResponse.picture(try kept("/"), address: "/")

            #expect(response.headers["Content-Security-Policy"] == "default-src 'none'; img-src data:; style-src 'unsafe-inline'")
            #expect(!text(response).contains("<script"))
        }

        @Test func aPicturesPageNamesItsAddressEscaped() throws {
            let response = SiteResponse.picture(try kept("/%3Cb%3E?a=%22&b"), address: "/%3Cb%3E?a=%22&b")

            #expect(text(response).contains("<title>Picture of /&lt;b&gt;?a=&quot;&amp;b</title>"))
            #expect(text(response).contains("alt=\"Picture of /&lt;b&gt;?a=&quot;&amp;b\""))
            #expect(!text(response).contains("<b>"))
        }

        @Test func aPageWithoutAPictureAnswers404SayingSo() {
            let response = SiteResponse.picture(nil, address: "/%3Cb%3E")

            #expect(response.status == 404)
            #expect(response.headers["Content-Type"] == "text/html; charset=utf-8")
            #expect(text(response).contains("Heres has no picture of /&lt;b&gt; in this version."))
        }

        @Test(arguments: [
            ("/pricing", ["/pricing", "/pricing/"]), ("/pricing/?plan=cat#top", ["/pricing/?plan=cat", "/pricing?plan=cat"]), ("/", ["/"]), ("", ["/"]),
            ("/?q=a", ["/?q=a"]), ("/a%20b", ["/a%20b", "/a%20b/"]),
        ])
        func aPagesPictureIsFoundWithOrWithoutItsPathsLastSlash(address: String, addresses: [String]) {
            #expect(PictureRequest.addresses(of: url("heres-picture://\(version)\(address)")) == addresses)
        }

        @Test func picturesAreServedToTheirOwnPagesOnly() {
            #expect(PictureRequest.isServed(to: url("heres-picture://\(version)/")))
            #expect(!PictureRequest.isServed(to: url("http://localhost:3000/")))
            #expect(!PictureRequest.isServed(to: url("heres-site://\(host)/")))
            #expect(!PictureRequest.isServed(to: nil))
        }
    }

    @Suite struct Ledger {
        private let task = ObjectIdentifier(NSObject())

        @Test func aStartedTaskFinishesOnce() {
            var ledger = TaskLedger()
            ledger.start(task)

            let finished = ledger.finish(task)
            #expect(finished)
            let again = ledger.finish(task)
            #expect(!again)
        }

        @Test func aStoppedTaskCantFinish() {
            var ledger = TaskLedger()
            ledger.start(task)
            ledger.stop(task)

            let finished = ledger.finish(task)
            #expect(!finished)
        }

        @Test func anUnknownTaskCantFinish() {
            var ledger = TaskLedger()

            let finished = ledger.finish(task)
            #expect(!finished)
        }
    }

    @Suite struct Geometry {
        @Test func aFramesRectangleIsItsCSSRectangleAtPageZoom1() {
            #expect(PreviewGeometry.rectangle(of: frame(x: 10, y: 40, width: 300, height: 200), pageZoom: 1) == CGRect(x: 10, y: 40, width: 300, height: 200))
        }

        @Test func aFramesRectangleIsScaledByThePagesZoom() {
            let rectangle = PreviewGeometry.rectangle(of: frame(x: 10, y: 40, width: 300, height: 200), pageZoom: 1.25)

            #expect(rectangle == CGRect(x: 12.5, y: 50, width: 375, height: 250))
        }

        @Test func aSidesZoomLaysItOutAtDesktopWidth() {
            #expect(PreviewGeometry.zoom(width: 400, siteWidth: 1280) == 0.3125)
        }

        @Test func aSidesZoomLaysItOutAtPhoneWidth() {
            #expect(PreviewGeometry.zoom(width: 585, siteWidth: 390) == 1.5)
        }
    }

    @Suite struct Policy {
        @Test(arguments: [
            ("heres-site://\(host)/plans.html", PreviewPolicy.Target.mainFrame, false, PreviewPolicy.Decision.allow),
            ("heres-site://\(host)/about", .mainFrame, true, .allow),
            ("about:blank", .mainFrame, false, .allow),
            ("https://example.com/", .mainFrame, true, .openExternally),
            ("http://example.com/", .mainFrame, true, .openExternally),
            ("mailto:hi@example.com", .mainFrame, true, .openExternally),
            ("https://example.com/", .newWindow, true, .openExternally),
            ("https://example.com/", .mainFrame, false, .cancel),
            ("https://example.com/", .newWindow, false, .cancel),
            ("heres-site://\(host)/plans.html", .newWindow, false, .cancel),
            ("heres-site://\(otherHost)/plans.html", .mainFrame, true, .cancel),
            ("heres://open?path=/tmp/repo", .mainFrame, true, .cancel),
            ("heres://app/index.html", .childFrame, false, .cancel),
            ("file:///etc/passwd", .mainFrame, true, .cancel),
            ("https://www.youtube.com/embed/x", .childFrame, false, .allow),
            ("http://example.com/embed", .childFrame, false, .allow),
            ("about:blank", .childFrame, false, .allow),
            ("heres-site://\(host)/frame.html", .childFrame, false, .allow),
            ("heres-site://\(otherHost)/frame.html", .childFrame, false, .cancel),
            ("mailto:hi@example.com", .childFrame, false, .cancel),
            ("heres-site://\(host)/plans.html", .newWindow, true, .loadInSide),
            ("heres-site://\(otherHost)/plans.html", .newWindow, true, .cancel),
            ("about:srcdoc", .childFrame, false, .allow),
            ("data:text/html,hi", .childFrame, false, .allow),
            ("blob:heres-site://\(host)/0b1c", .childFrame, false, .allow),
            ("about:srcdoc", .mainFrame, false, .cancel),
            ("data:text/html,hi", .mainFrame, true, .cancel),
            ("heres-picture://\(version)/plans.html", .mainFrame, false, .cancel),
        ] as [(String, PreviewPolicy.Target, Bool, PreviewPolicy.Decision)])
        func navigationsAreDecidedByTargetSchemeHostAndClick(
            link: String, target: PreviewPolicy.Target, clicked: Bool, decision: PreviewPolicy.Decision
        ) throws {
            let site = PreviewSite.files(try SiteLocation(host: host))

            #expect(PreviewPolicy.decide(url(link), target: target, clicked: clicked, site: site) == decision)
        }

        @Test(arguments: [
            ("http://localhost:3000/quote?pet=cat", PreviewPolicy.Target.mainFrame, false, PreviewPolicy.Decision.allow),
            ("http://127.0.0.1:3000/", .mainFrame, false, .allow),
            ("http://[::1]:3000/", .mainFrame, true, .allow),
            ("http://shop.localhost:3000/", .mainFrame, false, .allow),
            ("https://localhost:3000/", .mainFrame, false, .allow),
            ("about:blank", .mainFrame, false, .allow),
            ("http://localhost:3001/", .mainFrame, true, .openExternally),
            ("http://localhost:3001/", .mainFrame, false, .cancel),
            ("http://localhost/", .mainFrame, false, .cancel),
            ("https://example.com:3000/", .mainFrame, true, .openExternally),
            ("https://example.com:3000/", .mainFrame, false, .cancel),
            ("http://localhost.example.com:3000/", .mainFrame, false, .cancel),
            ("mailto:hi@example.com", .mainFrame, true, .openExternally),
            ("heres-site://\(host)/", .mainFrame, true, .cancel),
            ("heres://open?path=/tmp/repo", .mainFrame, true, .cancel),
            ("file:///etc/passwd", .mainFrame, true, .cancel),
            ("http://127.0.0.1:3000/quote", .newWindow, true, .loadInSide),
            ("http://localhost:3000/quote", .newWindow, false, .cancel),
            ("https://example.com/", .newWindow, true, .openExternally),
            ("https://example.com/", .newWindow, false, .cancel),
            ("heres-site://\(host)/", .newWindow, true, .cancel),
            ("heres-picture://\(version)/", .mainFrame, true, .cancel),
            ("heres-picture://\(version)/", .childFrame, false, .cancel),
            ("http://localhost:3000/embed", .childFrame, false, .allow),
            ("https://www.youtube.com/embed/x", .childFrame, false, .allow),
            ("about:srcdoc", .childFrame, false, .allow),
            ("heres-site://\(host)/frame.html", .childFrame, false, .cancel),
            ("mailto:hi@example.com", .childFrame, false, .cancel),
        ] as [(String, PreviewPolicy.Target, Bool, PreviewPolicy.Decision)])
        func aServersSideKeepsToItsPortOnThisMac(
            link: String, target: PreviewPolicy.Target, clicked: Bool, decision: PreviewPolicy.Decision
        ) throws {
            let site = PreviewSite.server(try ServerOrigin("http://localhost:3000"))

            #expect(PreviewPolicy.decide(url(link), target: target, clicked: clicked, site: site) == decision)
        }

        @Test(arguments: [
            ("heres-picture://\(version)/plans?a=1", PreviewPolicy.Target.mainFrame, false, PreviewPolicy.Decision.allow),
            ("about:blank", .mainFrame, false, .allow),
            ("heres-picture://\(otherVersion)/plans", .mainFrame, false, .cancel),
            ("http://localhost:3000/plans", .mainFrame, true, .cancel),
            ("https://example.com/", .mainFrame, true, .cancel),
            ("heres-site://\(host)/plans.html", .mainFrame, true, .cancel),
            ("https://example.com/", .newWindow, true, .cancel),
            ("heres-picture://\(version)/plans", .newWindow, true, .cancel),
            ("https://example.com/", .childFrame, false, .cancel),
        ] as [(String, PreviewPolicy.Target, Bool, PreviewPolicy.Decision)])
        func aPicturesSideKeepsToItsVersionsPictures(
            link: String, target: PreviewPolicy.Target, clicked: Bool, decision: PreviewPolicy.Decision
        ) throws {
            let site = PreviewSite.pictures(try CommitHash(version))

            #expect(PreviewPolicy.decide(url(link), target: target, clicked: clicked, site: site) == decision)
        }

        @Test(arguments: ["heres-site://\(host)/", "http://localhost:3000/"])
        func aSideNotYetAskedToLoadAllowsNoSite(link: String) {
            #expect(PreviewPolicy.decide(url(link), target: .mainFrame, clicked: false, site: nil) == .cancel)
        }
    }

    @Suite struct Sites {
        private let files = "heres-site://\(host)", server = "http://localhost:3000", pictures = "heres-picture://\(version)"

        private func site(_ string: String) throws -> PreviewSite {
            try #require(PreviewSite(url(string)))
        }

        @Test func aURLsSiteIsItsVersionsFilesOrItsServer() throws {
            #expect(try PreviewSite(url("\(files)/a.html?x#y")) == .files(SiteLocation(host: host)))
            #expect(try PreviewSite(url("https://[::1]:8443/a?x#y")) == .server(ServerOrigin("https://[::1]:8443")))
            #expect(try PreviewSite(url("\(pictures)/a?x")) == .pictures(CommitHash(version)))
        }

        @Test(arguments: [
            "about:blank", "https://example.com/", "http://ada@localhost:3000/", "heres-site://main.r/", "heres://app/index.html", "heres-picture://cccc/",
        ])
        func anotherURLHasNoSite(link: String) {
            #expect(PreviewSite(url(link)) == nil)
        }

        @Test func aFilesSideGoesBackToAnyVersionsPage() throws {
            #expect(try site(files).returning(to: url("heres-site://\(otherHost)/")) == site("heres-site://\(otherHost)"))
            #expect(try site(files).returning(to: url("\(server)/")) == nil)
        }

        @Test func aServersSideGoesBackToItsOwnPagesOnly() throws {
            #expect(try site(server).returning(to: url("http://127.0.0.1:3000/quote")) == site(server))
            #expect(try site(server).returning(to: url("http://localhost:3001/")) == nil)
            #expect(try site(server).returning(to: url("\(files)/")) == nil)
            #expect(try site(server).returning(to: url("about:blank")) == nil)
        }

        @Test func aPicturesSideGoesBackToAnyVersionsPictures() throws {
            #expect(try site(pictures).returning(to: url("heres-picture://\(otherVersion)/a")) == site("heres-picture://\(otherVersion)"))
            #expect(try site(pictures).returning(to: url("\(server)/")) == nil)
            #expect(try site(server).returning(to: url("\(pictures)/")) == nil)
            #expect(try site(files).returning(to: url("\(pictures)/")) == nil)
        }

        @Test func filesFollowFilesAndPicturesFollowPicturesOrTheLivePage() throws {
            let files = try site(files), pictures = try site(pictures), server = try site(server)

            #expect(files.address(following: files, to: "/a?b#c") == "/a?b#c")
            #expect(pictures.address(following: pictures, to: "/a?b") == "/a?b")
            #expect(pictures.address(following: server, to: "/a?b#c") == "/a?b")
            #expect(server.address(following: pictures, to: "/a") == nil)
            #expect(files.address(following: server, to: "/a") == nil)
            #expect(server.address(following: files, to: "/a") == nil)
        }

        @Test func onlyPicturesBesideTheLivePageLeaveBackAndForwardToIt() throws {
            let files = try site(files), pictures = try site(pictures), server = try site(server)

            #expect(pictures.isLed(by: server))
            #expect(!pictures.isLed(by: pictures))
            #expect(!pictures.isLed(by: nil))
            #expect(!server.isLed(by: pictures))
            #expect(!files.isLed(by: files))
        }

        @Test(arguments: [
            ("localhost", true), ("shop.localhost", true), ("127.0.0.1", true), ("::1", true), ("example.com", false), ("192.168.1.4", false),
        ])
        func aServersSideAcceptsTheCertificatesOfThisMacOnly(name: String, accepted: Bool) throws {
            #expect(try site("https://localhost:3000").acceptsCertificate(of: name) == accepted)
            #expect(try !site(files).acceptsCertificate(of: name))
            #expect(try !site(pictures).acceptsCertificate(of: name))
        }
    }

    @Suite struct Folders {
        @Test func theTopLevelIsTheEmptyPath() throws {
            #expect(try SiteFolder.relative("/work/repo", in: "/work/repo", named: "/work/repo") == "")
        }

        @Test func aFolderInsideIsItsRelativePath() throws {
            #expect(try SiteFolder.relative("/work/repo/docs/site", in: "/work/repo", named: "/work/repo") == "docs/site")
        }

        @Test(arguments: ["/work/repo2", "/work", "/elsewhere/docs"])
        func aFolderOutsideIsRefusedNamingTheWorktree(folder: String) {
            #expect { try SiteFolder.relative(folder, in: "/work/repo", named: "/work/repo") } throws: { error in
                guard case GitError.invalidRequest(field: "folder", reason: let reason) = error else { return false }
                return reason == "isn't inside /work/repo"
            }
        }
    }

    @Suite struct Addresses {
        @Test func anAddressKeepsThePathsEncodingWithTheQueryAndFragment() {
            #expect(PreviewAddress.of(url("heres-site://\(host)/a%20b/c.html?x=%2F#top")) == "/a%20b/c.html?x=%2F#top")
        }

        @Test func aURLWithoutAPathHasTheTopAddress() {
            #expect(PreviewAddress.of(url("heres-site://\(host)")) == "/")
        }
    }

    @Suite struct Messages {
        @Test func aLocationIsTakenWithItsTitleCutAt1024Characters() {
            let message = PreviewMessage(["kind": "location", "address": "/a?b#c", "title": String(repeating: "t", count: 1_100)])

            #expect(message == .location(address: "/a?b#c", title: String(repeating: "t", count: 1_024)))
        }

        @Test func aLocationWithoutATitleIsTaken() {
            #expect(PreviewMessage(["kind": "location", "address": "/"]) == .location(address: "/", title: nil))
        }

        @Test(arguments: [(true, true), (false, false), ("true", false), (7, false)] as [(any Sendable, Bool)])
        func aLocationTellsWhetherItsPageUpdatesItself(value: any Sendable, updates: Bool) {
            #expect(PreviewMessage(["kind": "location", "address": "/", "updatesItself": value]) == .location(address: "/", title: nil, updatesItself: updates))
        }

        @Test func aScrollIsTaken() {
            #expect(PreviewMessage(["kind": "scroll", "x": 0, "y": 420.5]) == .scroll(CGPoint(x: 0, y: 420.5)))
        }

        @Test(arguments: [
            ["kind": "location", "address": "plans.html"], ["kind": "location", "address": "/" + String(repeating: "a", count: 4_096)],
            ["kind": "location", "address": 7], ["kind": "scroll", "x": 1], ["kind": "scroll", "x": "1", "y": 2],
            ["kind": "scroll", "x": Double.infinity, "y": 2], ["kind": "click", "x": 1, "y": 2], [:],
        ] as [[String: any Sendable]])
        func otherMessagesAreIgnored(body: [String: any Sendable]) {
            #expect(PreviewMessage(body) == nil)
        }

        @Test func aBodyThatIsntAnObjectIsIgnored() {
            #expect(PreviewMessage("location") == nil)
        }

        @Test func aSelectionIsTakenWithItsQuoteRectangleAndElement() {
            #expect(message(mark(kind: "selection")) == .selection(PreviewMark(
                quote: "Care", rect: CGRect(x: -4, y: 10.5, width: 200, height: 0),
                element: PreviewElement(tag: "h1", index: 0, id: nil, classes: "lead", path: "main > h1", html: "<h1 class=\"lead\">")
            )))
        }

        @Test func aSelectionWithANullQuoteIsTakenAsGone() {
            #expect(message(#"{"kind": "selection", "quote": null}"#) == .selection(nil))
        }

        @Test func aPinIsTakenWithoutAQuote() {
            guard case .pin(let mark)? = message(mark(quote: "null")) else { Issue.record("expected a pin"); return }
            #expect(mark.quote == nil)
            #expect(mark.element.path == "main > h1")
        }

        @Test func pinsAreTakenWithTheirKeysAndTops() {
            let pins = #"[{"key": 3, "found": true, "top": 120.5}, {"key": null, "found": false, "top": 0}]"#

            #expect(message(#"{"kind": "pins", "pins": \#(pins)}"#)
                == .pins([PinReport(key: 3, found: true, top: 120.5), PinReport(key: nil, found: false, top: 0)]))
        }

        @Test func pinClicksAndTheEndOfPinModeAreTaken() {
            #expect(message(#"{"kind": "pinClicked", "key": 2}"#) == .pinClicked(key: 2))
            #expect(message(#"{"kind": "pinClicked", "key": null}"#) == .pinClicked(key: nil))
            #expect(message(#"{"kind": "pinModeEnded"}"#) == .pinModeEnded)
        }

        @Test func marksAtTheirLimitsAreTaken() {
            let element = [
                "tag": json("h" + String(repeating: "-", count: 63)), "index": "1000000", "id": json(String(repeating: "i", count: 500)),
                "classes": json(String(repeating: "c", count: 500)), "path": json(String(repeating: "p", count: 500)),
                "html": json(String(repeating: "h", count: 500)),
            ]
            let pin = #"{"key": 2147483647, "found": true, "top": 0}"#

            #expect(message(mark(quote: json(String(repeating: "q", count: 4_000)), element: element)) != nil)
            #expect(message(#"{"kind": "pins", "pins": [\#(Array(repeating: pin, count: 101).joined(separator: ","))]}"#) != nil)
        }

        @Test(arguments: [
            mark(element: ["tag": json("H1")]), mark(element: ["tag": json("1a")]), mark(element: ["tag": json("")]),
            mark(element: ["tag": json("h" + String(repeating: "1", count: 64))]), mark(element: ["tag": "1"]),
            mark(element: ["index": "-1"]), mark(element: ["index": "1000001"]), mark(element: ["index": "1.5"]),
            mark(element: ["id": json(String(repeating: "i", count: 501))]), mark(element: ["id": "1"]),
            mark(element: ["classes": json(String(repeating: "c", count: 501))]),
            mark(element: ["path": json("")]), mark(element: ["path": json(String(repeating: "p", count: 501))]),
            mark(element: ["html": json(String(repeating: "h", count: 501))]), mark(element: ["html": "null"]),
            mark(quote: json(String(repeating: "q", count: 4_001))), mark(kind: "selection", quote: "1"),
            mark(rect: #"{"x": 0, "y": 0, "width": -1, "height": 1}"#), mark(rect: #"{"x": "0", "y": 0, "width": 1, "height": 1}"#),
            mark(rect: #"{"x": 0, "y": 0, "width": 1}"#), #"{"kind": "pin", "quote": "Care", "element": {"tag": "h1"}}"#,
            #"{"kind": "pin", "quote": "Care", "rect": {"x": 0, "y": 0, "width": 1, "height": 1}}"#,
            #"{"kind": "pins", "pins": [\#(Array(repeating: #"{"key": 1, "found": true, "top": 0}"#, count: 102).joined(separator: ","))]}"#,
            #"{"kind": "pins", "pins": [{"key": 0, "found": true, "top": 0}]}"#,
            #"{"kind": "pins", "pins": [{"key": 2147483648, "found": true, "top": 0}]}"#,
            #"{"kind": "pins", "pins": [{"key": 1, "found": "yes", "top": 0}]}"#, #"{"kind": "pins", "pins": [{"key": 1, "found": true}]}"#,
            #"{"kind": "pins", "pins": {"key": 1}}"#, #"{"kind": "pinClicked", "key": 0}"#, #"{"kind": "pinClicked", "key": "1"}"#,
        ])
        func marksOverALimitOrOfTheWrongShapeAreIgnored(body: String) {
            #expect(message(body) == nil)
        }

        @Test func aSelectionsEventFieldsCarryItsMark() throws {
            let fields = try #require(message(mark(kind: "selection"))?.markFields)

            #expect(try encoded(fields) == """
                {"element":{"classes":"lead","html":"<h1 class=\\"lead\\">","id":null,"index":0,"path":"main > h1","tag":"h1"},\
                "kind":"selection","quote":"Care","rect":{"height":0,"width":200,"x":-4,"y":10.5}}
                """)
        }

        @Test func aGoneSelectionsAndAPinClicksEventFieldsHaveANullQuoteAndKey() throws {
            #expect(try encoded(try #require(PreviewMessage.selection(nil).markFields)) == #"{"kind":"selection","quote":null}"#)
            #expect(try encoded(try #require(PreviewMessage.pinClicked(key: nil).markFields)) == #"{"key":null,"kind":"pinClicked"}"#)
        }

        @Test func pinsEventFieldsListThem() throws {
            let fields = try #require(PreviewMessage.pins([PinReport(key: 3, found: true, top: 120.5)]).markFields)

            #expect(try encoded(fields) == #"{"kind":"pins","pins":[{"found":true,"key":3,"top":120.5}]}"#)
        }

        @Test func locationsAndScrollsHaveNoEventFields() {
            #expect(PreviewMessage.scroll(.zero).markFields == nil)
            #expect(PreviewMessage.location(address: "/", title: nil).markFields == nil)
        }
    }

    @Suite struct Served {
        private let site = "heres-site://\(host)"

        @Test func aRecordedAddressGivesItsFile() {
            var served = ServedFiles()
            served.record(url("\(site)/about/?a=1"), file: "about/index.html")

            #expect(served.file(for: url("\(site)/about/?a=1")) == "about/index.html")
            #expect(served.file(for: url("\(site)/about/?a=2")) == nil)
            #expect(served.file(for: url("heres-site://\(otherHost)/about/?a=1")) == nil)
        }

        @Test func theFragmentIsIgnored() {
            var served = ServedFiles()
            served.record(url("\(site)/about/#team"), file: "about/index.html")

            #expect(served.file(for: url("\(site)/about/#contact")) == "about/index.html")
            #expect(served.file(for: url("\(site)/about/")) == "about/index.html")
        }

        @Test func anAddressServedAgainGivesItsLatestFile() {
            var served = ServedFiles()
            served.record(url("\(site)/a"), file: "a.html")
            served.record(url("\(site)/a"), file: nil)

            #expect(served.file(for: url("\(site)/a")) == nil)
        }

        @Test func the65thAddressDropsTheOldest() {
            var served = ServedFiles()
            for index in 0...64 { served.record(url("\(site)/p\(index)"), file: "p\(index).html") }

            #expect(served.file(for: url("\(site)/p0")) == nil)
            #expect(served.file(for: url("\(site)/p1")) == "p1.html")
            #expect(served.file(for: url("\(site)/p64")) == "p64.html")
        }

        @Test func aDocumentsFileIsItsCommittedLoadsAfterTheAddressChangesWithoutALoad() {
            var served = ServedFiles()
            served.record(url("\(site)/"), file: "index.html")

            #expect(served.file(committed: url("\(site)/"), shown: url("\(site)/about")) == "index.html")
            #expect(served.file(committed: nil, shown: url("\(site)/")) == "index.html")
        }

        @Test func aRequestIsForAMainPageWhenItIsItsMainDocumentOrNamesNone() {
            #expect(ServedFiles.isPage(url("\(site)/about/"), mainDocument: url("\(site)/about/#team")))
            #expect(ServedFiles.isPage(url("\(site)/about/"), mainDocument: nil))
            #expect(!ServedFiles.isPage(url("\(site)/css/site.css"), mainDocument: url("\(site)/about/")))
        }

        @Test func onlyRequestsOfASitesOwnPagesAreServed() {
            #expect(ServedFiles.serves(mainDocument: url("\(site)/about/")))
            #expect(ServedFiles.serves(mainDocument: nil))
            #expect(!ServedFiles.serves(mainDocument: url("http://localhost:3000/")))
            #expect(!ServedFiles.serves(mainDocument: url("about:blank")))
        }

        @Test func aServedFileGivesItsPath() throws {
            let docs = try RepoPath("docs")

            #expect(ServedFiles.path(of: .file(path: "docs/a.html", bytes: Data()), root: docs) == "docs/a.html")
            #expect(ServedFiles.path(of: .notFound(page: Data("Lost".utf8)), root: docs) == "docs/404.html")
            #expect(ServedFiles.path(of: .notFound(page: Data("Lost".utf8)), root: nil) == "404.html")
            #expect(ServedFiles.path(of: .notFound(page: nil), root: docs) == nil)
            #expect(ServedFiles.path(of: .redirect(to: "/a/"), root: docs) == nil)
            #expect(ServedFiles.path(of: .tooLarge(size: 20 << 20), root: docs) == nil)
        }
    }

    @Suite struct Following {
        @Test func aReportOfAnAddressTheOtherSideIsLoadingIsntFollowed() {
            var sync = PreviewSync()
            sync.requested(.before, address: "/plans.html")

            let follow = sync.reported(.after, address: "/plans.html")
            #expect(follow == nil)
        }

        @Test func aReportOfTheOtherSidesCurrentAddressIsntFollowed() {
            var sync = PreviewSync()
            _ = sync.reported(.before, address: "/about/")

            let follow = sync.reported(.after, address: "/about/")
            #expect(follow == nil)
        }

        @Test func bothSidesAskedForOneAddressAndReportingItDontFollow() {
            var sync = PreviewSync()
            sync.requested(.before, address: "/")
            sync.requested(.after, address: "/")

            let afterFollow = sync.reported(.after, address: "/")
            #expect(afterFollow == nil)
            let beforeFollow = sync.reported(.before, address: "/")
            #expect(beforeFollow == nil)
        }

        @Test func aReportOfANewAddressIsFollowed() {
            var sync = PreviewSync()
            sync.requested(.before, address: "/")
            sync.requested(.after, address: "/")
            _ = sync.reported(.before, address: "/")
            _ = sync.reported(.after, address: "/")

            let follow = sync.reported(.after, address: "/about")
            #expect(follow == "/about")
        }

        @Test func aFollowedAddressIsntFollowedBack() {
            var sync = PreviewSync()
            _ = sync.reported(.after, address: "/about")

            let follow = sync.reported(.before, address: "/about")
            #expect(follow == nil)
        }

        @Test func anAddressIsFollowedOnceTheOtherSideMovedOnFromIt() {
            var sync = PreviewSync()
            sync.requested(.before, address: "/")
            _ = sync.reported(.before, address: "/")
            _ = sync.reported(.before, address: "/plans.html")

            let follow = sync.reported(.after, address: "/")
            #expect(follow == "/")
        }

        @Test func anAddressTheOtherSideAlreadyShowsWithoutItsFragmentIsntFollowed() {
            var sync = PreviewSync()
            _ = sync.reported(.before, address: "/about")

            let follow = sync.reported(.after, address: "/about#team") { String($0.prefix { $0 != "#" }) }
            #expect(follow == nil)
        }

        @Test func aSideThatDoesntFollowKeepsTakingScrolls() {
            var sync = PreviewSync()
            _ = sync.loaded(.after, address: "/", host: host)

            let follow = sync.reported(.before, address: "/about") { _ in nil }
            #expect(follow == nil)
            let applied = sync.scrolled(.before, to: CGPoint(x: 0, y: 300))
            #expect(applied == CGPoint(x: 0, y: 300))
        }

        @Test func aScrollGoesToTheOtherSideOnceItsLoaded() {
            var sync = PreviewSync()
            _ = sync.loaded(.before, address: "/", host: otherHost)
            _ = sync.loaded(.after, address: "/", host: host)

            let applied = sync.scrolled(.after, to: CGPoint(x: 0, y: 300))
            #expect(applied == CGPoint(x: 0, y: 300))
        }

        @Test func aScrollBeforeTheOtherSideLoadedIsHeldUntilItLoads() {
            var sync = PreviewSync()
            sync.requested(.before, address: "/")
            sync.requested(.after, address: "/")
            _ = sync.loaded(.after, address: "/", host: host)

            let applied = sync.scrolled(.after, to: CGPoint(x: 0, y: 500))
            #expect(applied == nil)
            let restored = sync.loaded(.before, address: "/", host: otherHost)
            #expect(restored == CGPoint(x: 0, y: 500))
        }

        @Test func aReloadAtANewHostRestoresTheScroll() {
            var sync = PreviewSync()
            _ = sync.loaded(.after, address: "/plans.html", host: "w1.r")
            _ = sync.scrolled(.after, to: CGPoint(x: 0, y: 800))
            sync.requested(.after, address: "/plans.html")

            let restored = sync.loaded(.after, address: "/plans.html", host: "w2.r")
            #expect(restored == CGPoint(x: 0, y: 800))
        }

        @Test func aReloadRestoresAScrollTheOtherSideApplied() {
            var sync = PreviewSync()
            _ = sync.loaded(.before, address: "/plans.html", host: otherHost)
            _ = sync.loaded(.after, address: "/plans.html", host: "w1.r")
            _ = sync.scrolled(.before, to: CGPoint(x: 0, y: 640))
            sync.requested(.after, address: "/plans.html")

            let restored = sync.loaded(.after, address: "/plans.html", host: "w2.r")
            #expect(restored == CGPoint(x: 0, y: 640))
        }

        @Test func aNewAddressDoesntRestoreTheScroll() {
            var sync = PreviewSync()
            _ = sync.loaded(.after, address: "/plans.html", host: "w1.r")
            _ = sync.scrolled(.after, to: CGPoint(x: 0, y: 800))
            sync.requested(.after, address: "/about/")

            let restored = sync.loaded(.after, address: "/about/", host: "w2.r")
            #expect(restored == nil)
        }
    }

    @Suite struct Reloading {
        private let started = url("heres-site://\(host)/b.html"), committed = url("heres-site://\(host)/a.html")
        private let requested = url("heres-site://\(host)/")

        @Test func aSideStillLoadingReloadsThePageItStartedNotTheLastOneCommitted() {
            #expect(PreviewReload.url(loading: true, down: false, started: started, committed: committed, requested: requested) == started)
        }

        @Test func aSideWhoseLoadFailedOrWhoseProcessStoppedReloadsThePageItStarted() {
            #expect(PreviewReload.url(loading: false, down: true, started: started, committed: committed, requested: requested) == started)
        }

        @Test func aSideThatStartedNoPageReloadsItsLastCommittedElseTheRequestedOne() {
            #expect(PreviewReload.url(loading: true, down: false, started: nil, committed: committed, requested: requested) == committed)
            #expect(PreviewReload.url(loading: true, down: false, started: nil, committed: nil, requested: requested) == requested)
        }

        @Test func aFormsAnswerLoadsAnewSoTheFormIsntSentAgain() {
            #expect(PreviewReload.url(loading: false, down: false, posted: true, started: started, committed: committed, requested: requested) == committed)
        }

        @Test func aLoadedSideReloadsInPlace() {
            #expect(PreviewReload.url(loading: false, down: false, started: started, committed: committed, requested: requested) == nil)
        }
    }
}
