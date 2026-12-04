import Foundation
import GitCore

/// A channel notice for one Send or Send Review.
struct ChannelNotice: Equatable {
    enum Kind: String { case selection, review }
    let kind: Kind
    let id: UUID
    /// The sending window's repo top level.
    let repo: String
    /// The Send Review's number of comments; nil for a selection.
    let comments: Int?

    /// `notifications/claude/channel`'s params: `content`, and `meta` with `kind`, `id` and `repo`.
    var params: JSONValue {
        let content = switch kind {
        case .selection:
            "The user sent a selection from Heres, from the window of \(repo). Call the take_send tool with id \(id.uuidString) to read it, "
                + "and use it as the selection they mean."
        case .review:
            "The user sent a review with \(comments == 1 ? "1 comment" : "\(comments ?? 0) comments") from Heres, from the window of \(repo). "
                + "Call the take_send tool with id \(id.uuidString) to read it, then fix what each comment asks and reply to each with reply_to_review."
        }
        return .object([
            "content": .string(content), "meta": .object(["kind": .string(kind.rawValue), "id": .string(id.uuidString), "repo": .string(repo)]),
        ])
    }
}

extension CLI {
    /// The Sends and Send Reviews of the windows of the worktree at `root` made since `since`, neither known nor delivered; adds their ids to `known`.
    static func channelNotices(
        in snapshot: SelectionSnapshot, root: String, since: Date, known: inout Set<UUID>, isDelivered: (UUID) -> Bool
    ) -> [ChannelNotice] {
        let worktree = RepoKey(root: root)
        var notices: [ChannelNotice] = []
        func add(_ kind: ChannelNotice.Kind, _ id: UUID, at: Date, repo: String, comments: Int?) {
            guard at >= since, !known.contains(id), !isDelivered(id) else { return }
            known.insert(id)
            notices.append(ChannelNotice(kind: kind, id: id, repo: repo, comments: comments))
        }
        for window in snapshot.windows where RepoKey(root: window.repo) == worktree {
            if let sent = window.sent { add(.selection, sent.id, at: sent.at, repo: window.repo, comments: nil) }
            if let sent = window.review?.sent { add(.review, sent.id, at: sent.at, repo: window.repo, comments: sent.comments.count) }
        }
        return notices
    }

    /// Writes a notice for each new Send of the worktree at `root` until cancelled; logs unreadable state files through `log`.
    static func watchSends(
        environment: MCPEnvironment, root: String, notify: @escaping @Sendable (ChannelNotice) async -> Void,
        log: @escaping @Sendable (String) -> Void, pollInterval: Duration = .seconds(2)
    ) async {
        // a Send's time has whole seconds, so one made in the second the watch starts counts
        let since = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let fileURL = environment.stateFile, folder = fileURL.deletingLastPathComponent()
        let delivered = SelectionSnapshot.deliveredFolder(besides: fileURL)
        var known: Set<UUID> = [], logged: Set<String> = [], source: (any DispatchSourceFileSystemObject)?
        let (checks, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        // the poll also covers a state folder that appears later, and a crash, which leaves the file unchanged
        let poll = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                continuation.yield()
            }
        }
        defer {
            poll.cancel()
            source?.cancel()
        }

        func watchFolder() {
            if source != nil, !FileManager.default.fileExists(atPath: folder.path) {
                source?.cancel()
                source = nil
            }
            guard source == nil else { return }
            let descriptor = open(folder.path, O_EVTONLY)
            guard descriptor >= 0 else { return }
            let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename])
            watch.setEventHandler { continuation.yield() }
            watch.setCancelHandler { close(descriptor) }
            watch.resume()
            source = watch
        }

        func check() async {
            watchFolder()
            // a crash leaves the file behind, so it is only read while the app runs
            guard environment.isAppRunning() else { return }
            do throws(CLIError) {
                let notices = channelNotices(in: try readSnapshot(fileURL: fileURL), root: root, since: since, known: &known) { id in
                    FileManager.default.fileExists(atPath: deliveredMarker(id, folder: delivered).path)
                }
                for notice in notices where !Task.isCancelled { await notify(notice) }
            } catch {
                if logged.insert(error.message).inserted { log(error.message) }
            }
        }

        await check()
        // cancellation ends the stream, after any buffered check
        for await _ in checks where !Task.isCancelled { await check() }
    }
}
