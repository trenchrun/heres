import Foundation
import GitCore

/// What opening a folder does: open its repository or its history, ask about keeping versions of it, or show why it can't open.
enum FolderOpening: Equatable {
    case repository, history, ask, notAFolder

    /// What opening a folder does, from `GitClient.open`'s outcome and whether a history exists for it.
    static func decide(openError: GitError?, hasHistory: Bool, isFolder: Bool) -> FolderOpening {
        guard let openError else { return .repository }
        guard case .notARepository = openError, isFolder else { return .notAFolder }
        return hasHistory ? .history : .ask
    }

    /// What opening `folder` does, reading whether it is a folder and whether it or a folder containing it has a history in `histories`.
    static func decide(_ folder: URL, openError: GitError?, histories: URL) -> FolderOpening {
        var isDirectory: ObjCBool = false
        let isFolder = FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
        return decide(openError: openError, hasHistory: FolderHistory.find(for: folder, in: histories) != nil, isFolder: isFolder)
    }
}
