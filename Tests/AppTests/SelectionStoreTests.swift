import Foundation
import GitCore
import Testing
@testable import Heres

private let one = RepoKey(root: "/tmp/heres-tests/one")
private let two = RepoKey(root: "/tmp/heres-tests/two")
private let commonDir = "/tmp/heres-tests/one/.git"
private let firstID = UUID(uuidString: "8F0C2D4E-1B2A-4C3D-9E8F-0A1B2C3D4E5F")!
private let secondID = UUID(uuidString: "1C2D3E4F-5A6B-4C7D-8E9F-A0B1C2D3E4F5")!
private let sentAt = Date(timeIntervalSince1970: 1_796_133_802)
private let reviewID = UUID(uuidString: "2B3C4D5E-6F70-4182-93A4-B5C6D7E8F901")!
private let otherReviewID = UUID(uuidString: "3C4D5E6F-7081-4293-A4B5-C6D7E8F90A1B")!

private func review(_ count: Int, id: UUID = reviewID, replied: Bool = false) throws -> Review {
    try Review(id: id, comments: (1...count).map { number in
        try ReviewComment(
            number: number, anchor: NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("a.txt"), lines: nil), diffLines: [],
            text: "Comment \(number).", reply: replied && number == 1 ? ReviewReply(text: "Done.", addressed: true) : nil
        )
    }, sent: nil)
}

private func sent(_ review: Review, _ numbers: [Int], id: UUID, at: Date) throws -> Review {
    try Review(id: review.id, comments: review.comments, sent: SentReview(id: id, at: at, comments: numbers))
}

private func report(_ hash: String) throws -> SelectionReport {
    try SelectionReport(params: ["commit": .string(hash), "parent": .string("empty"), "lines": .array([]), "truncated": .bool(false)])
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-store-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func written(_ url: URL) throws -> [String] {
    try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: url)).windows.map(\.repo)
}

private func windows(_ url: URL) throws -> [WindowSelection] {
    try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: url)).windows
}

private func deliveredFolder(besides file: URL) throws -> URL {
    let folder = SelectionSnapshot.deliveredFolder(besides: file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent(firstID.uuidString))
    return folder
}

@Suite @MainActor struct SelectionStoreTests {
    @Test func windowsAreWrittenMostRecentlyFocusedFirst() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("missing/selection.json")
        let store = SelectionStore(fileURL: file)

        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)
        store.focus(two)
        try store.update(report("bbbb"), for: two, commonDir: commonDir)
        let beforeRefocus = try written(file)
        store.focus(one)

        #expect(beforeRefocus == [two.path, one.path])
        #expect(try written(file) == [one.path, two.path])
    }

    @Test func aWindowAppearsOnceItReports() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)
        store.focus(two)

        #expect(try written(file) == [one.path])
    }

    @Test func anUpdateKeepsTheWindowsPlace() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        store.focus(two)
        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)
        try store.update(report("bbbb"), for: two, commonDir: commonDir)
        try store.update(report("cccc"), for: two, commonDir: commonDir)

        #expect(try written(file) == [one.path, two.path])
    }

    @Test func aRemovedWindowIsDropped() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)
        store.focus(two)
        try store.update(report("bbbb"), for: two, commonDir: commonDir)

        store.remove(two)

        #expect(try written(file) == [one.path])
    }

    @Test func resetWritesNoWindows() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)

        store.reset()

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: file)) == SelectionSnapshot(windows: []))
    }

    @Test func deleteFileRemovesTheFile() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)

        store.deleteFile()

        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func nothingWritesTheFileAgainAfterItIsDeleted() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one, commonDir: commonDir)

        store.deleteFile()
        store.remove(one)
        store.focus(two)
        try store.update(report("bbbb"), for: two, commonDir: commonDir)

        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aSendIsWrittenAsTheWindowsSelectionWithItsSendAndCommonDir() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)

        let sent = SentSelection(id: firstID, at: sentAt, report: try report("aaaa"))
        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: try report("aaaa"), sent: sent)])
    }

    @Test func aSecondSendReplacesTheFirst() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.send(report("bbbb"), for: one, commonDir: commonDir, id: secondID, at: sentAt.addingTimeInterval(5))

        #expect(try windows(file).map(\.sent) == [SentSelection(id: secondID, at: sentAt.addingTimeInterval(5), report: try report("bbbb"))])
    }

    @Test func anUpdateKeepsTheSend() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.update(report("bbbb"), for: one, commonDir: commonDir)

        let sent = SentSelection(id: firstID, at: sentAt, report: try report("aaaa"))
        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: try report("bbbb"), sent: sent)])
    }

    @Test func resetRemovesTheDeliveredFolder() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let folder = try deliveredFolder(besides: file)

        SelectionStore(fileURL: file).reset()

        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func deleteFileRemovesTheDeliveredFolder() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)
        let folder = try deliveredFolder(besides: file)

        store.deleteFile()

        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aReviewIsWrittenBesideTheReportAndSend() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.updateReview(review(2), for: one, commonDir: commonDir)

        let send = SentSelection(id: firstID, at: sentAt, report: try report("aaaa"))
        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: try report("aaaa"), sent: send, review: try review(2))])
    }

    @Test func laterUpdatesAndSendsKeepTheReview() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.updateReview(review(1), for: one, commonDir: commonDir)
        try store.update(report("bbbb"), for: one, commonDir: commonDir)
        try store.send(report("cccc"), for: one, commonDir: commonDir, id: secondID, at: sentAt)

        #expect(try windows(file).map(\.review) == [try review(1)])
    }

    @Test func aReviewBeforeAnyReportWritesTheEmptyReport() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.updateReview(review(1), for: one, commonDir: commonDir)

        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: .empty, review: try review(1))])
    }

    @Test func sendReviewWritesTheReviewWithItsSendAndKeepsTheReport() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.update(report("aaaa"), for: one, commonDir: commonDir)
        try store.sendReview(review(2), sent: [1, 2], for: one, commonDir: commonDir, id: firstID, at: sentAt)

        let expected = try sent(review(2), [1, 2], id: firstID, at: sentAt)
        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: try report("aaaa"), review: expected)])
    }

    @Test func aSecondSendReviewReplacesTheFirstsSend() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.sendReview(review(2), sent: [1, 2], for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.sendReview(review(3), sent: [3], for: one, commonDir: commonDir, id: secondID, at: sentAt.addingTimeInterval(5))

        #expect(try windows(file).map(\.review) == [try sent(review(3), [3], id: secondID, at: sentAt.addingTimeInterval(5))])
    }

    @Test func updateReviewKeepsTheSendOfTheSameReview() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.sendReview(review(2), sent: [1, 2], for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.updateReview(review(2, replied: true), for: one, commonDir: commonDir)

        #expect(try windows(file).map(\.review) == [try sent(review(2, replied: true), [1, 2], id: firstID, at: sentAt)])
    }

    @Test func updateReviewWithAnotherReviewDropsTheSend() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.sendReview(review(2), sent: [1, 2], for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.updateReview(review(1, id: otherReviewID), for: one, commonDir: commonDir)

        #expect(try windows(file).map(\.review) == [try review(1, id: otherReviewID)])
    }

    @Test func updateReviewWithNoReviewRemovesItAndKeepsTheReportAndSend() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)

        try store.send(report("aaaa"), for: one, commonDir: commonDir, id: firstID, at: sentAt)
        try store.sendReview(review(2), sent: [1, 2], for: one, commonDir: commonDir, id: secondID, at: sentAt)
        try store.updateReview(nil, for: one, commonDir: commonDir)

        let send = SentSelection(id: firstID, at: sentAt, report: try report("aaaa"))
        #expect(try windows(file) == [WindowSelection(repo: one.path, commonDir: commonDir, report: try report("aaaa"), sent: send)])
    }

    @Test func anUnwritableFolderFailsTheUpdate() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let locked = directory.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o555])
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let store = SelectionStore(fileURL: locked.appendingPathComponent("selection.json"))

        #expect(throws: (any Error).self) { try store.update(report("aaaa"), for: one, commonDir: commonDir) }
    }
}
