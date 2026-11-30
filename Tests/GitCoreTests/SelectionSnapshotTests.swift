import Foundation
import Testing
import GitCore

private let hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

private let fullParams: [String: JSONValue] = [
    "commit": .string(hashA),
    "parent": .string("empty"),
    "file": .object(["path": .string("src/b.txt"), "oldPath": .string("src/a.txt")]),
    "lines": .array([
        .object(["kind": .string(" "), "old": .number(3), "new": .number(3), "text": .string("keep")]),
        .object(["kind": .string("-"), "old": .number(4), "new": .null, "text": .string("old")]),
        .object(["kind": .string("+"), "old": .null, "new": .number(4), "text": .string("new")]),
    ]),
    "truncated": .bool(true),
]

private let emptyParams: [String: JSONValue] = ["commit": .null, "parent": .null, "file": .null, "lines": .array([]), "truncated": .bool(false)]

private func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}

private func snapshot(_ text: String) throws -> SelectionSnapshot {
    try JSONDecoder().decode(SelectionSnapshot.self, from: Data(text.utf8))
}

@Suite struct SelectionSnapshotTests {
    @Test func aSnapshotRoundTrips() throws {
        let written = SelectionSnapshot(windows: [
            WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: fullParams)),
            WindowSelection(repo: "/tmp/two", report: try SelectionReport(params: emptyParams)),
        ])

        #expect(try JSONDecoder().decode(SelectionSnapshot.self, from: JSONEncoder().encode(written)) == written)
    }

    @Test func aWindowObjectHoldsTheRepoBesideTheReportsFields() throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: fullParams))])

        var window = fullParams
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test func aReportWithoutACommitWritesNulls() throws {
        let written = SelectionSnapshot(windows: [WindowSelection(repo: "/tmp/one", report: try SelectionReport(params: [
            "lines": .array([]), "truncated": .bool(false),
        ]))])

        var window = emptyParams
        window["repo"] = .string("/tmp/one")
        #expect(try json(written) == .object(["version": .number(1), "windows": .array([.object(window)])]))
    }

    @Test func anEmptySnapshotIsVersion1WithoutWindows() throws {
        #expect(try json(SelectionSnapshot(windows: [])) == .object(["version": .number(1), "windows": .array([])]))
    }

    @Test func aVersion2FileIsRejected() {
        #expect(throws: DecodingError.self) { try snapshot(#"{"version":2,"windows":[]}"#) }
    }

    @Test func aFileWithAnInvalidReportIsRejected() {
        #expect(throws: DecodingError.self) {
            try snapshot(#"{"version":1,"windows":[{"repo":"/tmp/one","commit":"HEAD","lines":[],"truncated":false}]}"#)
        }
    }

    @Test func aFileWithoutARepoIsRejected() {
        #expect(throws: DecodingError.self) { try snapshot(#"{"version":1,"windows":[{"commit":null,"lines":[],"truncated":false}]}"#) }
    }
}
