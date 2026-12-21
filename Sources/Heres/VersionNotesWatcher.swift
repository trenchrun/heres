import CoreServices
import Foundation

/// The repositories whose kept notes changed: their folders' ids under `version-notes/`, or all of them when FSEvents dropped events.
enum VersionNotesChange: Equatable {
    case repositories(Set<String>), all
}

/// Watches `version-notes/` with FSEvents and reports the repository folders whose files changed.
@MainActor
final class VersionNotesWatcher {
    private let folder: URL
    private let onChange: @MainActor (VersionNotesChange) -> Void
    private var stream: FSEventStreamRef?

    init(folder: URL, onChange: @escaping @MainActor (VersionNotesChange) -> Void) {
        self.folder = folder
        self.onChange = onChange
    }

    /// Starts the FSEvents stream, whose 0.2 s latency delivers a set's images and file as one change; false when FSEvents refuses the folder.
    func start() -> Bool {
        guard stream == nil else { return true }
        // the stream retains the watcher until it is released in stop()
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: retainNotesWatcher, release: releaseNotesWatcher, copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, notesWatcherCallback, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags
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
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// The repository ids, the first path component under `folder`, of the changed paths; `.all` when FSEvents dropped events.
    nonisolated static func change(paths: [String], dropped: Bool, under folder: URL) -> VersionNotesChange {
        guard !dropped else { return .all }
        // FSEvents reports real paths, which differ from the folder's when a symlink leads to it
        let real = realpath(folder.path, nil).map { pointer in
            defer { free(pointer) }
            return String(cString: pointer)
        }
        let prefixes = Set([folder.standardizedFileURL.path] + (real.map { [$0] } ?? [])).map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        var ids: Set<String> = []
        for path in paths {
            guard let prefix = prefixes.first(where: { path.hasPrefix($0) }),
                  let id = path.dropFirst(prefix.count).split(separator: "/", maxSplits: 1).first
            else { continue }
            ids.insert(String(id))
        }
        return .repositories(ids)
    }

    fileprivate func handle(paths: [String], flags: [FSEventStreamEventFlags]) {
        let dropped = flags.contains { $0 & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
        let change = Self.change(paths: paths, dropped: dropped, under: folder)
        if change == .repositories([]) { return }
        onChange(change)
    }
}

private func notesWatcherCallback(
    _ stream: ConstFSEventStreamRef, _ info: UnsafeMutableRawPointer?, _ count: Int, _ paths: UnsafeMutableRawPointer,
    _ flags: UnsafePointer<FSEventStreamEventFlags>, _ ids: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let watcher = Unmanaged<VersionNotesWatcher>.fromOpaque(info).takeUnretainedValue()
    let paths = Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
    let flags = Array(UnsafeBufferPointer(start: flags, count: count))
    // the stream delivers on the main queue
    MainActor.assumeIsolated { watcher.handle(paths: paths, flags: flags) }
}

private func retainNotesWatcher(_ info: UnsafeRawPointer?) -> UnsafeRawPointer? {
    guard let info else { return nil }
    return UnsafeRawPointer(Unmanaged<VersionNotesWatcher>.fromOpaque(info).retain().toOpaque())
}

private func releaseNotesWatcher(_ info: UnsafeRawPointer?) {
    guard let info else { return }
    Unmanaged<VersionNotesWatcher>.fromOpaque(info).release()
}
