import Foundation
import Testing
@testable import GitCore

private let version = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
private let treeA = "1111111111111111111111111111111111111111"
private let treeB = "2222222222222222222222222222222222222222"
// the FNV-1a hash of "/"
private let homeID = "af63a24c860189fe"

private func jpegs(_ byte: UInt8, count: Int = 40) -> [Int: Data] {
    [1280: Data([0xFF, 0xD8, 0xFF, byte]) + Data(count: count - 4), 390: Data([0xFF, 0xD8, 0xFF, byte, 1]) + Data(count: count - 5)]
}

private struct Store {
    static let commonDir = "/tmp/heres-site-pictures-tests/PetCover/.git"
    static let otherDir = "/tmp/heres-site-pictures-tests/Other/.git"

    let directory: URL, folder: URL

    init() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-site-pictures-\(UUID().uuidString)", isDirectory: true)
        folder = SitePictures.folder(besides: directory.appendingPathComponent("selection.json"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    func repositoryFolder(_ commonDir: String = commonDir) -> URL {
        folder.appendingPathComponent(KeptVersions.folderID(RepoKey(root: commonDir)), isDirectory: true)
    }

    func file(_ name: String, tree: String = treeA, commonDir: String = commonDir) -> URL {
        repositoryFolder(commonDir).appendingPathComponent(tree, isDirectory: true).appendingPathComponent(name)
    }

    func files(tree: String = treeA, commonDir: String = commonDir) -> [String] {
        let folder = repositoryFolder(commonDir).appendingPathComponent(tree, isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @discardableResult
    func keep(
        _ address: String, images: [Int: Data] = jpegs(0), tree: String = treeA, commonDir: String = commonDir, takenAt: TimeInterval = 100, cut: [Int] = [],
        modified: TimeInterval? = nil, limit: Int = 1 << 20
    ) throws -> SitePicture {
        let before = Set(files(tree: tree, commonDir: commonDir))
        let picture = SitePicture(version: try CommitHash(version), address: address, takenAt: Date(timeIntervalSince1970: takenAt), cut: cut)
        try SitePictures.keep(picture, images: images, tree: CommitHash(tree), commonDir: commonDir, in: folder, limit: limit)
        if let modified {
            let json = try #require(files(tree: tree, commonDir: commonDir).first { !before.contains($0) && $0.hasSuffix(".json") })
            let path = file(json, tree: tree, commonDir: commonDir).path
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: path)
        }
        return picture
    }

    func pictures(tree: String = treeA, commonDir: String = commonDir) throws -> [SitePicture] {
        try SitePictures.pictures(tree: CommitHash(tree), commonDir: commonDir, in: folder)
    }

    func addresses(tree: String = treeA, commonDir: String = commonDir) throws -> [String] {
        try pictures(tree: tree, commonDir: commonDir).map(\.address)
    }

    func images(_ address: String, tree: String = treeA, commonDir: String = commonDir) throws -> [Int: Data]? {
        try SitePictures.images(address: address, tree: CommitHash(tree), commonDir: commonDir, in: folder)?.1
    }
}

private func withStore(_ body: (Store) throws -> Void) rethrows {
    let store = Store()
    defer { store.remove() }
    try body(store)
}

@Suite struct SitePicturesTests {
    @Test func theStoreIsBesideTheStateFile() {
        #expect(SitePictures.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json")) == URL(
            fileURLWithPath: "/tmp/heres/site-pictures", isDirectory: true))
    }

    @Test func aKeptPictureIsReadBackWithItsImages() throws {
        try withStore { store in
            let picture = try store.keep("/über?q=1", images: jpegs(7), takenAt: 1_766_160_000.75, cut: [390])

            let read = try #require(try SitePictures.images(address: "/über?q=1", tree: CommitHash(treeA), commonDir: Store.commonDir, in: store.folder))
            #expect(read.0 == picture)
            #expect(read.1 == jpegs(7))
            #expect(try store.pictures() == [picture])
            #expect(picture.takenAt == Date(timeIntervalSince1970: 1_766_160_000))
        }
    }

    @Test func aPicturesFilesAreNamedByItsAddressInItsTreesFolder() throws {
        try withStore { store in
            try store.keep("/", takenAt: 5, cut: [1280])

            #expect(store.files() == ["\(homeID)-1280.jpg", "\(homeID)-390.jpg", "\(homeID).json"])
            #expect(try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: store.file("\(homeID).json"))) == .object([
                "version": .string(version), "address": .string("/"), "takenAt": .number(5), "cut": .array([.number(1280)]),
            ]))
        }
    }

    @Test func picturesAreSortedByAddress() throws {
        try withStore { store in
            for address in ["/pricing", "/", "/about/team", "/about"] { try store.keep(address) }

            #expect(try store.addresses() == ["/", "/about", "/about/team", "/pricing"])
        }
    }

    @Test func aTreeOrARepositoryWithoutPicturesHasNone() throws {
        try withStore { store in
            #expect(try store.pictures() == [])
            try store.keep("/")

            #expect(try store.pictures(tree: treeB) == [])
            #expect(try store.pictures(commonDir: Store.otherDir) == [])
            #expect(try store.images("/about") == nil)
            #expect(try store.images("/", tree: treeB) == nil)
        }
    }

    @Test(arguments: [[:], [1280: Data([1])], [1280: Data([1]), 390: Data([1]), 800: Data([1])]] as [[Int: Data]])
    func aPictureWithoutExactlyAnImageForEachWidthIsRefused(images: [Int: Data]) {
        withStore { store in
            #expect(throws: GitError.invalidRequest(field: "images", reason: "expected one for each width: 1280 and 390")) {
                try store.keep("/", images: images)
            }
            #expect(store.files() == [])
        }
    }

    @Test(arguments: ["\(homeID).json", "\(homeID)-1280.jpg", "\(homeID)-390.jpg"])
    func aPageMissingAFileHasNoPicture(name: String) throws {
        try withStore { store in
            try store.keep("/")
            try store.keep("/about")
            try FileManager.default.removeItem(at: store.file(name))

            #expect(try store.addresses() == ["/about"])
            #expect(try store.images("/") == nil)
        }
    }

    @Test(arguments: [
        "{", "[]", #"{"version":"\#(version)","address":"/"}"#, #"{"version":"main","address":"/","takenAt":5,"cut":[]}"#,
        #"{"version":"\#(version)","address":"/about","takenAt":5,"cut":[]}"#,
    ])
    func aPageWhoseJSONIsMalformedOrNamesAnotherAddressHasNoPicture(json: String) throws {
        try withStore { store in
            try store.keep("/")
            try Data(json.utf8).write(to: store.file("\(homeID).json"))

            #expect(try store.pictures() == [])
            #expect(try store.images("/") == nil)
            #expect(try store.images("/about") == nil)
        }
    }

    @Test func aPageKeptAgainReplacesItsPicture() throws {
        try withStore { store in
            try store.keep("/", images: jpegs(1), takenAt: 100, cut: [390])
            let again = try store.keep("/", images: jpegs(2), takenAt: 200)

            #expect(try store.pictures() == [again])
            #expect(try store.images("/") == jpegs(2))
        }
    }

    @Test func overTheLimitTheOldestPicturesOfTheRepositoryGoFirst() throws {
        try withStore { store in
            // each picture takes 2,000 bytes of images and under 200 of JSON
            try store.keep("/old", images: jpegs(0, count: 1_000), tree: treeB, modified: 10)
            try store.keep("/older", images: jpegs(0, count: 1_000), modified: 5)
            try store.keep("/newer", images: jpegs(0, count: 1_000), modified: 20)
            try store.keep("/", images: jpegs(0, count: 1_000), commonDir: Store.otherDir, modified: 1)

            try store.keep("/new", images: jpegs(0, count: 1_000), limit: 5_000)

            #expect(try store.addresses() == ["/new", "/newer"])
            #expect(!FileManager.default.fileExists(atPath: store.repositoryFolder().appendingPathComponent(treeB).path))
            #expect(try store.addresses(commonDir: Store.otherDir) == ["/"])
        }
    }

    @Test func thePictureJustKeptStaysEvenWhenItAlonePassesTheLimit() throws {
        try withStore { store in
            try store.keep("/old", modified: 10)
            try store.keep("/", limit: 10)

            #expect(try store.addresses() == ["/"])
        }
    }

    @Test func imagesWithoutTheirJSONGoBeforeAnyPicture() throws {
        try withStore { store in
            try store.keep("/", images: jpegs(0, count: 1_000))
            try FileManager.default.removeItem(at: store.file("\(homeID).json"))
            try store.keep("/old", images: jpegs(0, count: 1_000), modified: 10)

            try store.keep("/new", images: jpegs(0, count: 1_000), limit: 5_000)

            #expect(try store.addresses() == ["/new", "/old"])
            #expect(!store.files().contains("\(homeID)-1280.jpg"))
        }
    }

    @Test func deletingARepositorysPicturesLeavesAnothers() throws {
        try withStore { store in
            try store.keep("/")
            try store.keep("/", commonDir: Store.otherDir)

            try SitePictures.delete(commonDir: Store.commonDir, in: store.folder)
            try SitePictures.delete(commonDir: Store.commonDir, in: store.folder)

            #expect(try store.pictures() == [])
            #expect(try store.addresses(commonDir: Store.otherDir) == ["/"])
        }
    }

    @Test func movedPicturesAreFoundThroughTheNewRepositoryOnly() throws {
        try withStore { store in
            try store.keep("/", images: jpegs(3))
            try store.keep("/about", tree: treeB)

            try SitePictures.move(from: Store.commonDir, to: Store.otherDir, in: store.folder)

            #expect(try store.images("/", commonDir: Store.otherDir) == jpegs(3))
            #expect(try store.addresses(tree: treeB, commonDir: Store.otherDir) == ["/about"])
            #expect(!FileManager.default.fileExists(atPath: store.repositoryFolder().path))
        }
    }

    @Test func movingKeepsTheNewRepositorysOwnPicturesAndAddsTheOthers() throws {
        try withStore { store in
            try store.keep("/", images: jpegs(1))
            try store.keep("/about", images: jpegs(1))
            try store.keep("/", images: jpegs(2), commonDir: Store.otherDir)

            try SitePictures.move(from: Store.commonDir, to: Store.otherDir, in: store.folder)

            #expect(try store.images("/", commonDir: Store.otherDir) == jpegs(2))
            #expect(try store.images("/about", commonDir: Store.otherDir) == jpegs(1))
        }
    }

    @Test func movingWithoutPicturesDoesNothing() throws {
        try withStore { store in
            try store.keep("/", commonDir: Store.otherDir)

            try SitePictures.move(from: Store.commonDir, to: Store.otherDir, in: store.folder)

            #expect(try store.addresses(commonDir: Store.otherDir) == ["/"])
        }
    }

    @Test func aLinkedFolderIsNeitherReadNorWritten() throws {
        try withStore { store in
            try store.keep("/", commonDir: Store.otherDir)
            try FileManager.default.createSymbolicLink(at: store.repositoryFolder(), withDestinationURL: store.repositoryFolder(Store.otherDir))

            #expect(try store.pictures() == [])
            #expect(try store.images("/") == nil)
            #expect(throws: GitError.self) { try store.keep("/about") }
            #expect(try store.addresses(commonDir: Store.otherDir) == ["/"])
        }
    }

    @Test func aLinkedImageIsNotReadAndKeepingReplacesTheLinkAlone() throws {
        try withStore { store in
            try store.keep("/")
            let image = store.file("\(homeID)-390.jpg"), outside = store.directory.appendingPathComponent("outside.jpg")
            try Data("outside".utf8).write(to: outside)
            try FileManager.default.removeItem(at: image)
            try FileManager.default.createSymbolicLink(at: image, withDestinationURL: outside)

            #expect(try store.images("/") == nil)
            try store.keep("/", images: jpegs(4))

            #expect(try store.images("/") == jpegs(4))
            #expect(try Data(contentsOf: outside) == Data("outside".utf8))
        }
    }
}
