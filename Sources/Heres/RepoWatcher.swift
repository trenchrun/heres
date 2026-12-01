import CoreServices
import Foundation
import GitCore

/// Watches a repo's git dirs with FSEvents and calls back 300 ms after the last event that can change its refs or HEAD.
@MainActor
final class RepoWatcher {
    private static let debounce = Duration.milliseconds(300)

    let gitDirs: [String]
    private let onChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?
    private var pending: Task<Void, Never>?

    init(gitDirs: [String], onChange: @escaping @MainActor () -> Void) {
        self.gitDirs = gitDirs
        self.onChange = onChange
    }

    /// Starts the FSEvents stream; false when FSEvents refuses to watch the dirs.
    func start() -> Bool {
        guard stream == nil else { return true }
        // the stream retains the watcher until it is released in stop()
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: retainWatcher, release: releaseWatcher, copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, watcherCallback, &context, gitDirs as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.05, flags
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
        pending?.cancel()
        pending = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    fileprivate func handle(paths: [String], flags: [FSEventStreamEventFlags]) {
        // FSEvents coalesced or dropped events below these paths, so any of them may have changed
        let dropped = flags.contains { $0 & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
        guard dropped || paths.contains(where: { RefreshFilter.shouldRefresh(eventPath: $0, gitDirs: gitDirs) }) else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.debounce)
            } catch {
                return
            }
            self?.onChange()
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
