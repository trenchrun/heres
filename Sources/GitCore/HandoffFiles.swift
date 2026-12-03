import Foundation

/// Files the CLI hands the app under a UUID in a folder beside the state file: written once, then read and deleted.
/// Errors name `field`, and messages call the file's content `name`, such as "note set".
enum HandoffFiles {
    /// Writes the value's JSON to `<UUID>.json` under a new UUID in `folder`, creating the folder, and returns the UUID.
    static func write(_ value: some Encodable, to folder: URL, field: String, name: String) throws(GitError) -> UUID {
        let id = UUID()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(value)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: fileURL(id, in: folder), options: .atomic)
        } catch {
            throw .invalidRequest(field: field, reason: "the \(name) couldn't be written to \(folder.path): \(error.localizedDescription)")
        }
        return id
    }

    /// Reads the JSON object written under `id` and deletes its file, valid or not; throws when it is missing, unreadable or not an object.
    static func take(_ id: UUID, from folder: URL, field: String, name: String) throws(GitError) -> [String: JSONValue] {
        let url = fileURL(id, in: folder)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw .invalidRequest(field: field, reason: "no \(name) was handed over as \(id.uuidString); it may have been shown already")
        } catch {
            throw .invalidRequest(field: field, reason: "the \(name) \(url.path) couldn't be read: \(error.localizedDescription)")
        }
        try discard(id, from: folder, field: field)
        guard let values = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            throw .invalidRequest(field: field, reason: "the \(name) isn't a JSON object")
        }
        return values
    }

    /// Deletes the file written under `id`, when there is one.
    static func discard(_ id: UUID, from folder: URL, field: String) throws(GitError) {
        try remove(fileURL(id, in: folder), field: field)
    }

    /// Removes `folder` and the files in it; a missing folder is fine.
    static func removeFolder(_ folder: URL, field: String) throws(GitError) {
        try remove(folder, field: field)
    }

    private static func fileURL(_ id: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    private static func remove(_ url: URL, field: String) throws(GitError) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw .invalidRequest(field: field, reason: "\(url.path) couldn't be deleted: \(error.localizedDescription)")
        }
    }
}
