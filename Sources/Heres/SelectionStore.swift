import Foundation
import GitCore

/// Keeps every window's selection and latest Send and writes them to the state file, most recently focused first.
@MainActor
final class SelectionStore {
    private let fileURL: URL
    // most recently focused first; a window that reports before its first focus goes last
    private var order: [RepoKey] = []
    private var windows: [RepoKey: WindowSelection] = [:]
    private var isDeleted = false

    init(fileURL: URL = SelectionSnapshot.fileURL) {
        self.fileURL = fileURL
    }

    /// Keeps a window's report and rewrites the file, throwing when it can't be written.
    func update(_ report: SelectionReport, for key: RepoKey, commonDir: String) throws {
        try keep(WindowSelection(repo: key.path, commonDir: commonDir, report: report, sent: windows[key]?.sent), for: key)
    }

    /// Keeps a window's report as its selection and as its latest Send, replacing an earlier Send, and rewrites the file.
    func send(_ report: SelectionReport, for key: RepoKey, commonDir: String, id: UUID, at: Date) throws {
        let sent = SentSelection(id: id, at: at, report: report)
        try keep(WindowSelection(repo: key.path, commonDir: commonDir, report: report, sent: sent), for: key)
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
        windows[key] = nil
        writeLoggingFailure()
    }

    /// Forgets every window, rewrites the file without any, and removes the delivered-Send markers.
    func reset() {
        order = []
        windows = [:]
        writeLoggingFailure()
        removeLoggingFailure(SelectionSnapshot.deliveredFolder(besides: fileURL))
    }

    /// Deletes the file and the delivered-Send markers, when there are any, and stops writing the file.
    func deleteFile() {
        isDeleted = true
        removeLoggingFailure(fileURL)
        removeLoggingFailure(SelectionSnapshot.deliveredFolder(besides: fileURL))
    }

    private func keep(_ window: WindowSelection, for key: RepoKey) throws {
        windows[key] = window
        if !order.contains(key) { order.append(key) }
        try write()
    }

    private func write() throws {
        // AppKit closes the windows left open after the quit handler deletes the file
        guard !isDeleted else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(SelectionSnapshot(windows: order.compactMap { windows[$0] }))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func writeLoggingFailure() {
        do {
            try write()
        } catch {
            NSLog("Heres couldn't write %@: %@", fileURL.path, error.localizedDescription)
        }
    }

    private func removeLoggingFailure(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            NSLog("Heres couldn't delete %@: %@", url.path, error.localizedDescription)
        }
    }
}
