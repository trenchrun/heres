import Foundation
import GitCore
import Testing
@testable import gitview

private let one = RepoKey(root: "/tmp/gitview-tests/one")
private let two = RepoKey(root: "/tmp/gitview-tests/two")

private func report(_ hash: String) throws -> SelectionReport {
    try SelectionReport(params: ["commit": .string(hash), "parent": .string("empty"), "lines": .array([]), "truncated": .bool(false)])
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gitview-store-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func written(_ url: URL) throws -> [String] {
    try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: url)).windows.map(\.repo)
}

@Suite @MainActor struct SelectionStoreTests {
    @Test func windowsAreWrittenMostRecentlyFocusedFirst() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("missing/selection.json")
        let store = SelectionStore(fileURL: file)

        store.focus(one)
        try store.update(report("aaaa"), for: one)
        store.focus(two)
        try store.update(report("bbbb"), for: two)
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
        try store.update(report("aaaa"), for: one)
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
        try store.update(report("aaaa"), for: one)
        try store.update(report("bbbb"), for: two)
        try store.update(report("cccc"), for: two)

        #expect(try written(file) == [one.path, two.path])
    }

    @Test func aRemovedWindowIsDropped() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one)
        store.focus(two)
        try store.update(report("bbbb"), for: two)

        store.remove(two)

        #expect(try written(file) == [one.path])
    }

    @Test func resetWritesNoWindows() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one)

        store.reset()

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: Data(contentsOf: file)) == SelectionSnapshot(windows: []))
    }

    @Test func deleteFileRemovesTheFile() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        try store.update(report("aaaa"), for: one)

        store.deleteFile()

        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func nothingWritesTheFileAgainAfterItIsDeleted() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("selection.json")
        let store = SelectionStore(fileURL: file)
        store.focus(one)
        try store.update(report("aaaa"), for: one)

        store.deleteFile()
        store.remove(one)
        store.focus(two)
        try store.update(report("bbbb"), for: two)

        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func anUnwritableFolderFailsTheUpdate() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let locked = directory.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o555])
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let store = SelectionStore(fileURL: locked.appendingPathComponent("selection.json"))

        #expect(throws: (any Error).self) { try store.update(report("aaaa"), for: one) }
    }
}
