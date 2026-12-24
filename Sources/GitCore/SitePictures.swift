import Foundation

/// A page's picture: the version it was taken of, its address without a fragment, when, and the widths cut at the longest height.
public struct SitePicture: Sendable, Codable, Equatable {
    public let version: CommitHash
    public let address: String
    public let takenAt: Date
    public let cut: [Int]

    /// Keeps `takenAt` in whole seconds.
    public init(version: CommitHash, address: String, takenAt: Date, cut: [Int]) {
        self.version = version
        self.address = address
        self.takenAt = Date(timeIntervalSince1970: takenAt.timeIntervalSince1970.rounded(.down))
        self.cut = cut
    }

    private enum CodingKeys: String, CodingKey { case version, address, takenAt, cut }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            version: try CommitHash(values.decode(String.self, forKey: .version)), address: try values.decode(String.self, forKey: .address),
            takenAt: Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .takenAt)), cut: try values.decode([Int].self, forKey: .cut)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version.value, forKey: .version)
        try values.encode(address, forKey: .address)
        try values.encode(takenAt.timeIntervalSince1970, forKey: .takenAt)
        try values.encode(cut, forKey: .cut)
    }
}

/// The pictures of versions' pages, by repository and by the tree of the version's files.
public enum SitePictures {
    /// The page widths a picture is taken at, in CSS px.
    public static let widths = [1280, 390]
    // the most bytes a repository's folder holds once a picture is kept
    static let repositoryLimit = 500 << 20

    /// `site-pictures/` beside the state file.
    public static func folder(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("site-pictures", isDirectory: true)
    }

    /// Writes a page's picture with a JPEG for each width, replacing its earlier one, then deletes the repository's oldest pictures over 500 MB.
    public static func keep(_ picture: SitePicture, images: [Int: Data], tree: CommitHash, commonDir: String, in folder: URL) throws(GitError) {
        try keep(picture, images: images, tree: tree, commonDir: commonDir, in: folder, limit: repositoryLimit)
    }

    /// `keep`, deleting the oldest pictures over `limit` bytes.
    static func keep(
        _ picture: SitePicture, images: [Int: Data], tree: CommitHash, commonDir: String, in folder: URL, limit: Int
    ) throws(GitError) {
        guard Set(images.keys) == Set(widths) else {
            throw .invalidRequest(field: "images", reason: "expected one for each width: \(widths.map(String.init).joined(separator: " and "))")
        }
        let repository = repositoryFolder(commonDir: commonDir, in: folder), page = Page(id: pageID(picture.address), tree: treeFolder(tree, in: repository))
        try createFolder(repository)
        try createFolder(page.tree)
        // a page without its JSON has no picture, so none is read while its images change
        try remove(page.json)
        do {
            for (width, data) in images { try data.write(to: page.image(width), options: .atomic) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(picture).write(to: page.json, options: .atomic)
        } catch {
            // the write's error is the one reported; images left behind would only count against the limit
            for file in page.files { try? FileManager.default.removeItem(at: file) }
            throw .failed(exitCode: -1, stderr: "Could not keep the picture of \(picture.address) in \(page.tree.path): \(error.localizedDescription)")
        }
        try prune(repository, keeping: page, limit: limit)
    }

    /// The complete pictures of a tree's pages, by address.
    public static func pictures(tree: CommitHash, commonDir: String, in folder: URL) throws(GitError) -> [SitePicture] {
        let repository = repositoryFolder(commonDir: commonDir, in: folder), treeFolder = treeFolder(tree, in: repository)
        guard itemType(repository) == .typeDirectory, itemType(treeFolder) == .typeDirectory else { return [] }
        return try pages(in: treeFolder).compactMap { read($0.page) }.sorted { $0.address < $1.address }
    }

    /// A page's picture with its image for each width, or nil without a complete one.
    public static func images(
        address: String, tree: CommitHash, commonDir: String, in folder: URL
    ) throws(GitError) -> (SitePicture, [Int: Data])? {
        let repository = repositoryFolder(commonDir: commonDir, in: folder), page = Page(id: pageID(address), tree: treeFolder(tree, in: repository))
        guard itemType(repository) == .typeDirectory, itemType(page.tree) == .typeDirectory, let picture = read(page), picture.address == address else {
            return nil
        }
        var images: [Int: Data] = [:]
        for width in widths {
            do {
                images[width] = try Data(contentsOf: page.image(width))
            } catch {
                throw .failed(exitCode: -1, stderr: "Could not read the picture of \(address) at \(page.image(width).path): \(error.localizedDescription)")
            }
        }
        return (picture, images)
    }

    /// Deletes a repository's pictures.
    public static func delete(commonDir: String, in folder: URL) throws(GitError) {
        try remove(repositoryFolder(commonDir: commonDir, in: folder))
    }

    /// Moves a repository's pictures to another one, which keeps its own picture of a page both have.
    public static func move(from commonDir: String, to newCommonDir: String, in folder: URL) throws(GitError) {
        let source = repositoryFolder(commonDir: commonDir, in: folder), destination = repositoryFolder(commonDir: newCommonDir, in: folder)
        guard source != destination, itemType(source) == .typeDirectory else { return }
        try createFolder(destination)
        for tree in try treeFolders(in: source) {
            let newTree = destination.appendingPathComponent(tree.lastPathComponent, isDirectory: true)
            try createFolder(newTree)
            for (page, _) in try pages(in: tree) {
                let newPage = Page(id: page.id, tree: newTree)
                guard read(page) != nil, read(newPage) == nil else { continue }
                for (file, newFile) in zip(page.files, newPage.files) { try move(file, to: newFile) }
            }
        }
        try remove(source)
    }

    // a page's files in a tree's folder, its JSON last
    private struct Page: Equatable {
        let id: String
        let tree: URL

        var json: URL { tree.appendingPathComponent("\(id).json", isDirectory: false) }
        var files: [URL] { SitePictures.widths.map(image) + [json] }

        func image(_ width: Int) -> URL { tree.appendingPathComponent("\(id)-\(width).jpg", isDirectory: false) }
    }

    private static func repositoryFolder(commonDir: String, in folder: URL) -> URL {
        folder.appendingPathComponent(KeptVersions.folderID(RepoKey(root: commonDir)), isDirectory: true)
    }

    private static func treeFolder(_ tree: CommitHash, in repository: URL) -> URL {
        repository.appendingPathComponent(tree.value, isDirectory: true)
    }

    private static func pageID(_ address: String) -> String {
        KeptVersions.hashDigits(address)
    }

    // the item's own type, a symlink's too; nil when absent
    private static func itemType(_ item: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: item.path))?[.type] as? FileAttributeType
    }

    // nil without its JSON or an image, for a malformed JSON, and for one naming an address with another id
    private static func read(_ page: Page) -> SitePicture? {
        guard page.files.allSatisfy({ itemType($0) == .typeRegular }), let data = try? Data(contentsOf: page.json),
              let picture = try? JSONDecoder().decode(SitePicture.self, from: data), pageID(picture.address) == page.id
        else { return nil }
        return picture
    }

    private static func treeFolders(in repository: URL) throws(GitError) -> [URL] {
        try names(in: repository).map { repository.appendingPathComponent($0, isDirectory: true) }.filter { itemType($0) == .typeDirectory }
    }

    // each page with a file in the tree's folder, with those of its files that are there
    private static func pages(in tree: URL) throws(GitError) -> [(page: Page, files: [URL])] {
        let files = Dictionary(grouping: try names(in: tree)) { String($0.prefix { $0 != "-" && $0 != "." }) }
        return files.compactMap { id, names in
            let page = Page(id: id, tree: tree), found = page.files.filter { names.contains($0.lastPathComponent) }
            return found.isEmpty ? nil : (page, found)
        }
    }

    // deletes the pages with the oldest JSON first, those without one before them
    private static func prune(_ repository: URL, keeping kept: Page, limit: Int) throws(GitError) {
        var pages: [(page: Page, files: [URL], size: Int, modified: Date)] = []
        for tree in try treeFolders(in: repository) {
            for (page, files) in try self.pages(in: tree) {
                let attributes = files.map { (try? FileManager.default.attributesOfItem(atPath: $0.path)) ?? [:] }
                let size = attributes.reduce(0) { $0 + (($1[.size] as? NSNumber)?.intValue ?? 0) }
                let modified = files.last == page.json ? attributes.last?[.modificationDate] as? Date : nil
                pages.append((page, files, size, modified ?? .distantPast))
            }
        }
        var total = pages.reduce(0) { $0 + $1.size }
        for (page, files, size, _) in pages.sorted(by: { ($0.modified, $0.page.id) < ($1.modified, $1.page.id) }) where page != kept {
            guard total > limit else { break }
            for file in files { try remove(file) }
            total -= size
            if try names(in: page.tree).isEmpty { try remove(page.tree) }
        }
    }

    private static func names(in folder: URL) throws(GitError) -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not list the pictures in \(folder.path): \(error.localizedDescription)")
        }
    }

    private static func createFolder(_ url: URL) throws(GitError) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not create \(url.path): \(error.localizedDescription)")
        }
        // creating a folder succeeds on a symlink to one
        guard itemType(url) == .typeDirectory else { throw .failed(exitCode: -1, stderr: "Could not keep pictures in \(url.path): it isn't a folder.") }
    }

    private static func move(_ file: URL, to newFile: URL) throws(GitError) {
        try remove(newFile)
        do {
            try FileManager.default.moveItem(at: file, to: newFile)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not move \(file.path) to \(newFile.path): \(error.localizedDescription)")
        }
    }

    // removes a symlink itself, never what it names
    private static func remove(_ item: URL) throws(GitError) {
        do {
            try FileManager.default.removeItem(at: item)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not delete \(item.path): \(error.localizedDescription)")
        }
    }
}
