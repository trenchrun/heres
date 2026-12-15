import Foundation
import GitCore

extension CLI {
    /// Marks a Send delivered; true when this call is the first to, false when it was already delivered.
    static func takeSend(_ id: UUID, folder: URL) throws(CLIError) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw CLIError("The delivered folder \(folder.path) can't be written: \(error.localizedDescription)")
        }
        // the exclusive create succeeds for one caller only, across processes
        let descriptor = open(deliveredMarker(id, folder: folder).path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard descriptor < 0 else {
            close(descriptor)
            return true
        }
        let code = errno
        if code == EEXIST { return false }
        throw CLIError("The delivered folder \(folder.path) can't be written: \(String(cString: strerror(code)))")
    }

    /// The marker file whose existence records a Send as delivered.
    static func deliveredMarker(_ id: UUID, folder: URL) -> URL {
        folder.appendingPathComponent(id.uuidString)
    }

    /// Waits for a Send made after the call starts, takes it and returns its window as sent; nil when the timeout passes first.
    static func waitForSend(
        fileURL: URL, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1)
    ) async throws(CLIError) -> WindowSelection? {
        try await waitToTake(fileURL: fileURL, timeout: timeout, isAppRunning: isAppRunning, pollInterval: pollInterval) { snapshot in
            snapshot.windows.compactMap { window in window.sent.map { (id: $0.id, value: WindowSelection(repo: window.repo, report: $0.report)) } }
        }
    }

    /// Waits for a new Send Review in the repo with `commonDir`, or in any for nil, and takes it: its window with the comments it carried; nil on timeout.
    static func waitForReview(
        fileURL: URL, commonDir: String?, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1)
    ) async throws(CLIError) -> ReviewEntry? {
        try await waitToTake(fileURL: fileURL, timeout: timeout, isAppRunning: isAppRunning, pollInterval: pollInterval) { snapshot in
            let entries = commonDir.map { reviews(in: snapshot, commonDir: $0, comments: \.sentComments) } ?? reviews(in: snapshot, comments: \.sentComments)
            return entries.compactMap { entry in entry.sentID.map { (id: $0, value: entry) } }
        }
    }

    /// Waits for a Send that `pending` lists after the call starts, takes it and returns its value; nil on timeout, or once its task is cancelled.
    static func waitToTake<Value>(
        fileURL: URL, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1),
        pending: (SelectionSnapshot) -> [(id: UUID, value: Value)]
    ) async throws(CLIError) -> Value? {
        guard isAppRunning() else { throw CLIError("Heres isn't running.") }
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        var skipped = Set(pending(try readSnapshot(fileURL: fileURL)).map(\.id))

        func takeNewSend() throws(CLIError) -> Value? {
            for send in pending(try readSnapshot(fileURL: fileURL)) where !skipped.contains(send.id) {
                // a cancelled wait takes nothing, so the Send stays for another reader
                if Task.isCancelled { return nil }
                if try takeSend(send.id, folder: delivered) { return send.value }
                skipped.insert(send.id)
            }
            return nil
        }

        let folder = fileURL.deletingLastPathComponent()
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { throw CLIError("The selection folder \(folder.path) can't be watched: \(String(cString: strerror(errno)))") }
        let (checks, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename])
        source.setEventHandler { continuation.yield() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        // a crash leaves the file unchanged, so only the poll notices it
        let poll = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                continuation.yield()
            }
        }
        let deadline = Task {
            try? await Task.sleep(for: timeout)
            continuation.finish()
        }
        defer {
            source.cancel()
            poll.cancel()
            deadline.cancel()
        }

        // a Send made between the first read and the start of the watch shows up here
        if let value = try takeNewSend() { return value }
        // cancellation ends the stream, after any buffered check
        for await _ in checks where !Task.isCancelled {
            guard isAppRunning() else { throw CLIError("Heres quit.") }
            if let value = try takeNewSend() { return value }
        }
        return nil
    }
}
