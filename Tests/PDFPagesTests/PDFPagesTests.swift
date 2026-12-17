import Foundation
import GitCore
import ImageIO
import PDFKit
import RepoBuilder
import Testing
@testable import PDFPages

@Suite struct PDFPagesTests {
    @Test func theBrochuresClaimFormsAndFlyersPagesHaveTheirSizesInPointsWithTheRotatedPageTurned() async throws {
        let brochure = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: false, title: "Brochure")))
        let updated = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: true, title: "Brochure")))
        let claimForm = try pages(await PDFPages.read(OfficeRepo.claimFormPDF(office: "1 Park Row, Leeds LS1 5AB")))
        let flyer = try pages(await PDFPages.read(OfficeRepo.flyerPDF))

        #expect(brochure.map(size) == Array(repeating: Size(612, 792), count: 5) + [Size(792, 612)])
        #expect(updated.count == 7)
        #expect(claimForm.map(size) == [Size(595, 842), Size(595, 842)])
        #expect(flyer.map(size) == [Size(420, 595)])
    }

    @Test func eachPagesTextReadsBack() async throws {
        let brochure = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: false, title: "Brochure")))
        let claimForm = try pages(await PDFPages.read(OfficeRepo.claimFormPDF(office: "1 Park Row, Leeds LS1 5AB")))
        let flyer = try pages(await PDFPages.read(OfficeRepo.flyerPDF))

        let headings = ["Paws & Claws", "Why Paws & Claws", "Our plans", "Prices", "How to claim", "Cover by plan"]
        #expect(zip(brochure, headings).allSatisfy { $0.text.contains($1) })
        #expect(brochure[3].text.contains("Cats from £12 a month."))
        #expect(claimForm[0].text.contains("Policy number"))
        #expect(claimForm[1].text.contains("Paws & Claws Claims, 1 Park Row, Leeds LS1 5AB"))
        #expect(flyer[0].text.contains("Dental cover is here") && flyer[0].text.contains("From £3 a month on any plan."))
    }

    @Test func aPagesFingerprintIsTheSameAcrossReadsAndTitlesAnd64LowercaseHexDigits() async throws {
        let first = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: true, title: "Brochure")))
        let again = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: true, title: "Brochure")))
        let retitled = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: true, title: "Brochure 2024")))

        #expect(first.map(\.fingerprint) == again.map(\.fingerprint))
        #expect(first.map(\.fingerprint) == retitled.map(\.fingerprint))
        #expect(first.allSatisfy { $0.fingerprint.wholeMatch(of: /[0-9a-f]{64}/) != nil })
    }

    @Test func theRecoloredCoverHasAnotherFingerprintAndTheUnchangedPagesKeepTheirs() async throws {
        let before = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: false, title: "Brochure")))
        let after = try pages(await PDFPages.read(OfficeRepo.brochurePDF(updated: true, title: "Brochure")))

        #expect(before[0].fingerprint != after[0].fingerprint)
        #expect(before[1].fingerprint == after[2].fingerprint)
        #expect(before[3].fingerprint != after[4].fingerprint)
    }

    @Test func bytesThatArentAPDFAndTheDamagedScanAreUnreadable() async {
        #expect(await PDFPages.read(Data("not a PDF".utf8)) == .unreadable)
        #expect(await PDFPages.read(OfficeRepo.damagedPDF) == .unreadable)
        #expect(await PDFPages.draw(OfficeRepo.damagedPDF, page: 1, width: 600) == .unreadable)
    }

    @Test func aDocumentWithAUserPasswordIsLocked() async throws {
        let options: [AnyHashable: Any] = [PDFDocumentWriteOption.userPasswordOption: "secret", PDFDocumentWriteOption.ownerPasswordOption: "owner"]
        let locked = try #require(PDFDocument(data: OfficeRepo.flyerPDF)?.dataRepresentation(options: options))

        #expect(await PDFPages.read(locked) == .locked)
        #expect(await PDFPages.draw(locked, page: 1, width: 600) == .locked)
    }

    @Test func overFiveHundredPagesIsTooManyPages() async {
        let long = PDFWriter.document(Array(repeating: PDFWriter.Page(width: 100, height: 100, items: []), count: 501), title: "Long")

        #expect(await PDFPages.read(long) == .tooManyPages(501))
        #expect(await PDFPages.draw(long, page: 1, width: 600) == .tooManyPages(501))
    }

    @Test func aPageDrawsAsAPNGAtTheWidthAskedWithThePagesProportions() async throws {
        let drawing = try drawn(await PDFPages.draw(OfficeRepo.flyerPDF, page: 1, width: 600))

        #expect(drawing.size == Size(600, 850))
        #expect(try decodedSize(drawing.png) == Size(600, 850))
    }

    @Test func theRotatedPageDrawsLandscape() async throws {
        let drawing = try drawn(await PDFPages.draw(OfficeRepo.brochurePDF(updated: false, title: "Brochure"), page: 6, width: 792))

        #expect(try decodedSize(drawing.png) == Size(792, 612))
    }

    @Test func aPageOverEightMillionPixelsDrawsAtTheWidestWidthThatFits() async throws {
        let tall = PDFWriter.document([PDFWriter.Page(width: 100, height: 20_000, items: [.text("Tall", x: 10, y: 19_000, size: 12)])], title: "Tall")

        let drawing = try drawn(await PDFPages.draw(tall, page: 1, width: 2_400))

        #expect(drawing.size == Size(200, 40_000))
        #expect(try decodedSize(drawing.png) == Size(200, 40_000))
    }

    @Test func aPagePastTheLastIsNoPage() async {
        #expect(await PDFPages.draw(OfficeRepo.flyerPDF, page: 2, width: 600) == .noPage)
    }
}

@Suite struct PDFReaderTests {
    @Test func pdfAtACommitIsItsPagesAndInTheWorkingTreeAlsoTheFilesSizeLine() async throws {
        let (builder, commit) = try readerRepo()
        defer { try? builder.remove() }
        let reader = PDFReader(client: try await client(builder))

        let committed = try success(await reader.reply(to: .pdf(at: commit, path: try RepoPath("flyer.pdf"))))
        let working = try success(await reader.reply(to: .pdf(at: nil, path: try RepoPath("flyer.pdf"))))

        #expect(committed["state"] == .string("pages") && committed["working"] == nil)
        #expect(pageSizes(committed) == [Size(420, 595)])
        #expect(working["working"] == .string("\(OfficeRepo.claimFormPDF(office: "Leeds").count)\n"))
        #expect(pageSizes(working) == [Size(595, 842), Size(595, 842)])
    }

    @Test func anAbsentPathAndASymlinkAreTheirStates() async throws {
        let (builder, commit) = try readerRepo()
        defer { try? builder.remove() }
        let reader = PDFReader(client: try await client(builder))

        let absent = await reader.reply(to: .pdf(at: commit, path: try RepoPath("gone.pdf")))
        let absentWorking = await reader.reply(to: .pdf(at: nil, path: try RepoPath("gone.pdf")))
        let symlink = await reader.reply(to: .pdfPage(at: commit, path: try RepoPath("link.pdf"), page: 1, width: 600))

        #expect(absent == .success(["state": .string("absent")]))
        #expect(absentWorking == .success(["state": .string("absent"), "working": .string("")]))
        #expect(symlink == .success(["state": .string("notRegular")]))
    }

    @Test func aFileOverTenMiBIsTooLargeWithItsSize() async throws {
        let builder = try RepoBuilder()
        defer { try? builder.remove() }
        try builder.write("large.pdf", bytes: OfficeRepo.flyerPDF + Data(count: GitClient.contentLimit))
        let commit = try CommitHash(builder.commit("Add a large PDF"))
        let reader = PDFReader(client: try await client(builder))
        let bytes = OfficeRepo.flyerPDF.count + GitClient.contentLimit, size = JSONValue.number(Double(bytes))

        let committed = await reader.reply(to: .pdf(at: commit, path: try RepoPath("large.pdf")))
        let working = await reader.reply(to: .pdf(at: nil, path: try RepoPath("large.pdf")))

        #expect(committed == .success(["state": .string("tooLarge"), "size": size]))
        #expect(working == .success(["state": .string("tooLarge"), "size": size, "working": .string("\(bytes)\n")]))
    }

    @Test func pdfPageDrawsAPageAsBase64PNGAndIsNoPagePastTheLast() async throws {
        let (builder, commit) = try readerRepo()
        defer { try? builder.remove() }
        let reader = PDFReader(client: try await client(builder))

        let drawn = try success(await reader.reply(to: .pdfPage(at: commit, path: try RepoPath("flyer.pdf"), page: 1, width: 420)))
        let past = await reader.reply(to: .pdfPage(at: nil, path: try RepoPath("flyer.pdf"), page: 3, width: 420))

        #expect(drawn["state"] == .string("drawn") && drawn["width"] == .number(420) && drawn["height"] == .number(595))
        guard case .string(let png) = drawn["png"] else { Issue.record("expected the PNG in base64"); return }
        #expect(try decodedSize(try #require(Data(base64Encoded: png))) == Size(420, 595))
        #expect(past == .success(["state": .string("noPage")]))
    }

    @Test func aFifthPDFReadAtACommitDropsTheLeastRecentWhichIsThenReadAgain() async throws {
        let loads = Loads(), reader = PDFReader { commit, path throws(GitError) in await loads.load(commit, path) }
        let paths = try (1...5).map { try RepoPath("p\($0).pdf") }, commit = try CommitHash(String(repeating: "a", count: 40))

        for path in paths.prefix(4) + paths.prefix(4) { _ = await reader.reply(to: .pdf(at: commit, path: path)) }
        let keptFour = await loads.count
        _ = await reader.reply(to: .pdfPage(at: commit, path: paths[4], page: 1, width: 600))
        _ = await reader.reply(to: .pdf(at: commit, path: paths[0]))

        #expect(keptFour == 4)
        #expect(await loads.paths == ["p1.pdf", "p2.pdf", "p3.pdf", "p4.pdf", "p5.pdf", "p1.pdf"])
    }

    @Test func aWorkingFileIsReadOnEveryRequest() async throws {
        let loads = Loads(), reader = PDFReader { commit, path throws(GitError) in await loads.load(commit, path) }

        _ = await reader.reply(to: .pdf(at: nil, path: try RepoPath("a.pdf")))
        _ = await reader.reply(to: .pdfPage(at: nil, path: try RepoPath("a.pdf"), page: 1, width: 600))

        #expect(await loads.count == 2)
    }

    @Test func aGitFailureIsAFailureReplyAndAnyOtherRequestIsInvalid() async throws {
        let reader = PDFReader { _, _ throws(GitError) in throw .timeout }

        #expect(await reader.reply(to: .pdf(at: nil, path: try RepoPath("a.pdf"))) == BridgeReply(.timeout))
        #expect(await reader.reply(to: .repoInfo) == .failure(code: "invalidRequest", message: "Invalid kind: expected pdf or pdfPage."))
    }
}

private struct Size: Equatable, CustomStringConvertible {
    let width, height: Double
    init(_ width: Double, _ height: Double) { (self.width, self.height) = (width, height) }
    var description: String { "\(width) × \(height)" }
}

private actor Loads {
    private(set) var paths: [String] = []
    var count: Int { paths.count }

    func load(_ commit: CommitHash?, _ path: RepoPath) -> FileContent {
        paths.append(path.value)
        return .present(OfficeRepo.flyerPDF)
    }
}

private func pages(_ reading: PDFReading) throws -> [PDFPageSummary] {
    guard case .pages(let pages) = reading else { throw Unexpected(description: "expected pages, got \(reading)") }
    return pages
}

private func size(_ page: PDFPageSummary) -> Size {
    Size(page.width, page.height)
}

private func drawn(_ drawing: PDFPageDrawing) throws -> (png: Data, size: Size) {
    guard case .drawn(let png, let width, let height) = drawing else { throw Unexpected(description: "expected a drawing, got \(drawing)") }
    return (png, Size(Double(width), Double(height)))
}

private func decodedSize(_ png: Data) throws -> Size {
    let image = try #require(CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    return Size(Double(image.width), Double(image.height))
}

private func success(_ reply: BridgeReply) throws -> [String: JSONValue] {
    guard case .success(let data) = reply else { throw Unexpected(description: "expected a success, got \(reply)") }
    return data
}

private func pageSizes(_ data: [String: JSONValue]) -> [Size]? {
    guard case .array(let pages) = data["pages"] else { return nil }
    return pages.map { page in
        guard case .object(let fields) = page, case .number(let width) = fields["width"], case .number(let height) = fields["height"] else { return Size(0, 0) }
        return Size(width, height)
    }
}

private struct Unexpected: Error, CustomStringConvertible {
    let description: String
}

private func readerRepo() throws -> (RepoBuilder, CommitHash) {
    let builder = try RepoBuilder()
    do {
        try builder.write("flyer.pdf", bytes: OfficeRepo.flyerPDF)
        try builder.symlink("link.pdf", to: "flyer.pdf")
        let commit = try CommitHash(builder.commit("Add the flyer"))
        try builder.write("flyer.pdf", bytes: OfficeRepo.claimFormPDF(office: "Leeds"))
        return (builder, commit)
    } catch {
        try? builder.remove()
        throw error
    }
}

private func client(_ builder: RepoBuilder) async throws -> GitClient {
    let environment = ProcessInfo.processInfo.environment.merging(["HOME": builder.directory.path, "XDG_CONFIG_HOME": builder.directory.path]) { $1 }
    return try await GitClient.open(builder.root, runner: GitRunner(git: try GitLocator.find(), environment: environment))
}
