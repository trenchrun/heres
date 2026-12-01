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
        guard isAppRunning() else { throw CLIError("Heres isn't running.") }
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        var skipped = Set(try readSnapshot(fileURL: fileURL).windows.compactMap(\.sent?.id))

        func takeNewSend() throws(CLIError) -> WindowSelection? {
            for window in try readSnapshot(fileURL: fileURL).windows {
                guard let sent = window.sent, !skipped.contains(sent.id) else { continue }
                if try takeSend(sent.id, folder: delivered) { return WindowSelection(repo: window.repo, report: sent.report) }
                skipped.insert(sent.id)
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
        if let window = try takeNewSend() { return window }
        for await _ in checks {
            guard isAppRunning() else { throw CLIError("Heres quit.") }
            if let window = try takeNewSend() { return window }
        }
        return nil
    }
}
