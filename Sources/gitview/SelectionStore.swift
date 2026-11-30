import Foundation
import GitCore

/// Keeps every window's selection and writes them to the state file, most recently focused first.
@MainActor
final class SelectionStore {
    private let fileURL: URL
    // most recently focused first; a window that reports before its first focus goes last
    private var order: [RepoKey] = []
    private var reports: [RepoKey: SelectionReport] = [:]
    private var isDeleted = false

    init(fileURL: URL = SelectionSnapshot.fileURL) {
        self.fileURL = fileURL
    }

    /// Keeps a window's report and rewrites the file, throwing when it can't be written.
    func update(_ report: SelectionReport, for key: RepoKey) throws {
        reports[key] = report
        if !order.contains(key) { order.append(key) }
        try write()
    }

    /// Moves a window to the front.
    func focus(_ key: RepoKey) {
        order.removeAll { $0 == key }
        order.insert(key, at: 0)
        writeLoggingFailure()
    }

    /// Drops a window's selection.
    func remove(_ key: RepoKey) {
        order.removeAll { $0 == key }
        reports[key] = nil
        writeLoggingFailure()
    }

    /// Forgets every window and rewrites the file without any.
    func reset() {
        order = []
        reports = [:]
        writeLoggingFailure()
    }

    /// Deletes the file, when there is one, and stops writing it.
    func deleteFile() {
        isDeleted = true
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            NSLog("gitview couldn't delete %@: %@", fileURL.path, error.localizedDescription)
        }
    }

    private func write() throws {
        // AppKit closes the windows left open after the quit handler deletes the file
        guard !isDeleted else { return }
        let windows = order.compactMap { key in reports[key].map { WindowSelection(repo: key.path, report: $0) } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(SelectionSnapshot(windows: windows))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func writeLoggingFailure() {
        do {
            try write()
        } catch {
            NSLog("gitview couldn't write %@: %@", fileURL.path, error.localizedDescription)
        }
    }
}
