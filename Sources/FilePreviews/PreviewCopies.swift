import Foundation

/// The temporary copies of files macOS previews, each in a folder of its own under one folder per process.
public struct PreviewCopies: Sendable {
    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// `heres-previews-<process id>` in the user's temporary folder.
    public static var processFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("heres-previews-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    }

    /// Makes a new folder and returns the address in it of a file named `name`, which doesn't exist yet.
    public func make(name: String) throws -> URL {
        let own = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        return own.appendingPathComponent(name, isDirectory: false)
    }

    /// Deletes a copy with its folder, logging a delete that fails; a missing one is fine.
    public func delete(_ copy: URL) {
        do {
            try Self.remove(copy.deletingLastPathComponent())
        } catch {
            NSLog("Heres couldn't delete the preview copy %@: %@", copy.path, error.localizedDescription)
        }
    }

    /// Deletes every copy; a missing folder is fine.
    public func deleteAll() throws {
        try Self.remove(folder)
    }

    private static func remove(_ folder: URL) throws {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }
}
