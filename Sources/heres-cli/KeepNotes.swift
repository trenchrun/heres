import Foundation
import GitCore

/// Why keeping a set failed: a mistake in the input, exit 2, or anything else, exit 1.
enum KeepFailure: Error, Equatable {
    case input(NotesInputError)
    case other(CLIError)
}

extension CLI {
    /// Reads each note's image, keyed by note index; relative paths start at `currentDirectory`, or are refused when it's nil.
    static func readImages(_ input: NotesInput, currentDirectory: URL?) throws(NotesInputError) -> [Int: Data] {
        var images: [Int: Data] = [:]
        for (index, note) in input.notes.enumerated() {
            guard let path = note.image else { continue }
            func mistake(_ problem: String) -> NotesInputError { NotesInputError(message: "notes[\(index)].image: \(problem)") }
            let url: URL
            if path.hasPrefix("/") {
                url = URL(fileURLWithPath: path)
            } else if let currentDirectory {
                url = URL(fileURLWithPath: path, relativeTo: currentDirectory).absoluteURL
            } else {
                throw mistake("expected an absolute path")
            }
            let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { throw mistake("\(path) couldn't be read: \(String(cString: strerror(errno)))") }
            defer { close(descriptor) }
            guard let data = readFile(descriptor, upTo: NoteImage.maxBytes) else {
                throw mistake("\(path) couldn't be read: \(String(cString: strerror(errno)))")
            }
            if data.count > NoteImage.maxBytes { throw mistake("\(path) is over 10 MiB") }
            if NoteImage.kind(of: data) == nil { throw mistake("\(path) isn't a PNG or JPEG image") }
            images[index] = data
        }
        return images
    }

    /// Resolves the set's commit in `repo`, writes the set beside `stateFile` and prunes; returns the line to print.
    static func keepNotes(
        _ input: NotesInput, images: [Int: Data], repo: Repo, stateFile: URL, now: Date, warn: (String) -> Void
    ) async throws(KeepFailure) -> String {
        let info = repo.client.repo
        guard info.history != "heres" else { throw .other(CLIError("Kept notes need a commit, and this folder has no git repository.")) }
        var resolver = PlaceResolver(
            repoName: info.name, resolve: { (revision) async throws(CLIError) in try await repo.resolve(revision) },
            // kept notes are on commits only, which never warn about merge bases
            mergeBases: { (a, b) async throws(CLIError) in try await repo.mergeBases(a, b) }, warn: { _ in })
        var commit: CommitHash?
        var notes: [VersionNote] = []
        for (index, note) in input.notes.enumerated() {
            let hash: CommitHash?
            do throws(CLIError) { hash = try await resolver.resolve(note.place).commit } catch { throw .other(error) }
            guard let hash else { throw .input(NotesInputError(message: "notes[\(index)]: expected commit; kept notes are on a commit")) }
            if let commit, hash != commit {
                let names = "names \(hash.value.prefix(7)), not \(commit.value.prefix(7)) as notes[0] does"
                throw .input(NotesInputError(message: "notes[\(index)].commit: \(names); kept notes are on one commit"))
            }
            commit = hash
            var kind: NoteImage.Kind?
            if note.image != nil {
                guard let data = images[index], let found = NoteImage.kind(of: data) else {
                    throw .input(NotesInputError(message: "notes[\(index)].image: expected a PNG or JPEG image"))
                }
                kind = found
            }
            notes.append(try inputMistake(prefix: "notes[\(index)].") { () throws(GitError) in
                try VersionNote(file: note.file, lines: note.lines, text: note.text, image: kind)
            })
        }
        guard let commit else { throw .input(NotesInputError(message: "notes: expected 1 to \(NoteSet.maxNotes) notes, not 0")) }
        let set = try inputMistake(prefix: "") { () throws(GitError) in
            try VersionNoteSet(id: UUID(), repository: RepoKey(root: info.commonDir).path, commit: commit, time: now, title: input.title, notes: notes)
        }

        let folder = VersionNotes.folder(besides: stateFile)
        do throws(GitError) { try VersionNotes.keep(set, images: images, in: folder) } catch { throw .other(CLIError(error)) }
        do throws(GitError) {
            _ = try VersionNotes.prune(commonDir: set.repository, in: folder, keeping: set.id)
        } catch {
            warn(CLIError(error).message)
        }
        return "Kept \(notes.count) \(notes.count == 1 ? "note" : "notes") with \(commit.value.prefix(7))."
    }

    private static func inputMistake<T>(prefix: String, _ body: () throws(GitError) -> T) throws(KeepFailure) -> T {
        do throws(GitError) {
            return try body()
        } catch .invalidRequest(let field, let reason) {
            throw .input(NotesInputError(message: "\(prefix)\(field): \(reason)"))
        } catch {
            throw .other(CLIError(error))
        }
    }
}
