import CoreServices
import Foundation
import GitCore

/// Watches a repo's work tree and git dirs with FSEvents, and calls back for changes of its refs or HEAD and of its working tree or index.
@MainActor
final class RepoWatcher {
    private static let debounce = Duration.milliseconds(300)
    private static let workingTreeInterval = Duration.seconds(2)

    let root: String
    let gitDirs: [String]
    /// The other worktrees' top levels; events under those inside `root` don't count as working-tree changes.
    var otherWorktrees: [String] = []
    private let onRefsChange: @MainActor () -> Void
    private let onWorkingTreeChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?
    private var pendingRefs: Task<Void, Never>?
    private var pendingWorkingTree: Task<Void, Never>?
    private var workingTreeDeadline: ContinuousClock.Instant?

    /// Calls back 300 ms after the last change of each kind, and at least every 2 seconds while working tree changes continue.
    init(root: String, gitDirs: [String], onRefsChange: @escaping @MainActor () -> Void, onWorkingTreeChange: @escaping @MainActor () -> Void) {
        self.root = root
        self.gitDirs = gitDirs
        self.onRefsChange = onRefsChange
        self.onWorkingTreeChange = onWorkingTreeChange
    }

    /// Starts the FSEvents stream; false when FSEvents refuses to watch the folders.
    func start() -> Bool {
        guard stream == nil else { return true }
        // the stream retains the watcher until it is released in stop()
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: retainWatcher, release: releaseWatcher, copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, watcherCallback, &context, ([root] + gitDirs) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.05,
            flags
        ) else { return false }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return false
        }
        self.stream = stream
        return true
    }

    func stop() {
        pendingRefs?.cancel()
        pendingWorkingTree?.cancel()
        pendingRefs = nil
        pendingWorkingTree = nil
        workingTreeDeadline = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    fileprivate func handle(paths: [String], flags: [FSEventStreamEventFlags]) {
        // FSEvents coalesced or dropped events below these paths, so any of them may have changed
        let dropped = flags.contains { $0 & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
        let now = ContinuousClock.now
        if dropped || paths.contains(where: { RefreshFilter.shouldRefresh(eventPath: $0, gitDirs: gitDirs) }) {
            pendingRefs?.cancel()
            pendingRefs = callBack(at: now + Self.debounce) { $0.onRefsChange() }
        }
        if dropped || paths.contains(where: { RefreshFilter.isWorkingTreeChange(eventPath: $0, root: root, gitDirs: gitDirs, others: otherWorktrees) }) {
            let deadline = workingTreeDeadline ?? now + Self.workingTreeInterval
            workingTreeDeadline = deadline
            pendingWorkingTree?.cancel()
            pendingWorkingTree = callBack(at: min(now + Self.debounce, deadline)) { watcher in
                watcher.workingTreeDeadline = nil
                watcher.onWorkingTreeChange()
            }
        }
    }

    private func callBack(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor (RepoWatcher) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            do {
                try await Task.sleep(until: instant, clock: .continuous)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            action(self)
        }
    }
}

private func watcherCallback(
    _ stream: ConstFSEventStreamRef, _ info: UnsafeMutableRawPointer?, _ count: Int, _ paths: UnsafeMutableRawPointer,
    _ flags: UnsafePointer<FSEventStreamEventFlags>, _ ids: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let watcher = Unmanaged<RepoWatcher>.fromOpaque(info).takeUnretainedValue()
    let paths = Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
    let flags = Array(UnsafeBufferPointer(start: flags, count: count))
    // the stream delivers on the main queue
    MainActor.assumeIsolated { watcher.handle(paths: paths, flags: flags) }
}

private func retainWatcher(_ info: UnsafeRawPointer?) -> UnsafeRawPointer? {
    guard let info else { return nil }
    return UnsafeRawPointer(Unmanaged<RepoWatcher>.fromOpaque(info).retain().toOpaque())
}

private func releaseWatcher(_ info: UnsafeRawPointer?) {
    guard let info else { return }
    Unmanaged<RepoWatcher>.fromOpaque(info).release()
}
