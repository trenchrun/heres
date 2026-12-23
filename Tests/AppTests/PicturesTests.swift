import CoreGraphics
import Foundation
import GitCore
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Heres

private typealias Pixel = [UInt8]

private let red: Pixel = [255, 59, 48], white: Pixel = [255, 255, 255], blue: Pixel = [20, 60, 200], green: Pixel = [30, 160, 60]

private func withFolder(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-pictures-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

private func context(_ width: Int, _ height: Int, space name: CFString = CGColorSpace.sRGB, alpha: CGImageAlphaInfo = .noneSkipLast) throws -> CGContext {
    let space = try #require(CGColorSpace(name: name))
    return try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue
    ))
}

private func color(_ pixel: Pixel) -> CGColor {
    CGColor(srgbRed: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255, alpha: 1)
}

private func blueImageWithGreenTopLeft(_ width: Int, _ height: Int) throws -> CGImage {
    let context = try context(width, height)
    context.setFillColor(color(blue))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(color(green))
    context.fill(CGRect(x: 0, y: height - height / 2, width: width / 2, height: height / 2))
    return try #require(context.makeImage())
}

private func encoded(_ image: CGImage, as type: UTType, _ properties: [CFString: Any] = [:]) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
}

private func properties(_ data: Data) throws -> [CFString: Any] {
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
}

private struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]
    private let bytesPerRow: Int

    init(_ data: Data) throws {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try context(image.width, image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let start = try #require(context.data)
        width = image.width
        height = image.height
        bytesPerRow = context.bytesPerRow
        bytes = Array(UnsafeRawBufferPointer(start: start, count: bytesPerRow * height))
    }

    subscript(x: Int, y: Int) -> Pixel {
        Array(bytes[(y * bytesPerRow + x * 4)..<(y * bytesPerRow + x * 4 + 3)])
    }

    func row(_ y: Int, _ columns: ClosedRange<Int>) -> [Pixel] {
        columns.map { self[$0, y] }
    }

    func column(_ x: Int, _ rows: ClosedRange<Int>) -> [Pixel] {
        rows.map { self[x, $0] }
    }

    func isNear(_ pixel: Pixel, x: Int, y: Int) -> Bool {
        zip(self[x, y], pixel).allSatisfy { abs(Int($0) - Int($1)) < 40 }
    }
}

private func bigEndianBytes(_ value: UInt32) -> [UInt8] {
    withUnsafeBytes(of: value.bigEndian) { Array($0) }
}

private func crc32(_ bytes: Data) -> UInt32 {
    var sum = UInt32.max
    for byte in bytes {
        sum ^= UInt32(byte)
        for _ in 0..<8 {
            let shifted: UInt32 = sum >> 1
            sum = sum & 1 == 1 ? shifted ^ 0xEDB8_8320 : shifted
        }
    }
    return ~sum
}

private func pngClaiming(width: UInt32, height: UInt32) throws -> Data {
    var png = try encoded(blueImageWithGreenTopLeft(8, 8), as: .png)
    png.replaceSubrange(16..<24, with: bigEndianBytes(width) + bigEndianBytes(height))
    png.replaceSubrange(29..<33, with: bigEndianBytes(crc32(png[12..<29])))
    // ImageIO reads no size from a file too short for the pixels its header claims
    return png + Data(count: 1 << 20)
}

@Suite struct PicturesTests {
    @Suite struct Size {
        @Test(arguments: [
            (1_179, 2_556, 1_200), (2_556, 1_179, 1_200), (2_000, 2_000, 900), (1_000, 1_250, 1_125), (300, 200, 300), (1_200, 900, 1_200), (1, 1, 1),
        ])
        func theLongSideFitsTheScreenshotsCapInThePicturesOwnOrientationAndNeverGrows(width: Int, height: Int, longSide: Int) {
            #expect(Pictures.longSide(width: width, height: height) == longSide)
        }

        @Test(arguments: [(100, 2, 1), (300, 2, 1), (600, 2, 1), (1_200, 4, 2)])
        func theBandsGrowWithThePicturesLongSide(longSide: Int, red: Int, white: Int) {
            #expect(Pictures.bandWidths(longSide: longSide) == (red, white))
        }
    }

    @Suite struct Import {
        @Test(arguments: [UTType.png, .jpeg, .heic])
        func aPictureIsWrittenAsAPNGOfTheFittedSizeInANewFolder(type: UTType) throws {
            try withFolder { folder in
                let picture = try Pictures.importPicture(encoded(blueImageWithGreenTopLeft(1_600, 1_000), as: type), into: folder)

                let written = try Data(contentsOf: picture.url), pixels = try Pixels(written)
                #expect(written == picture.png)
                #expect(written.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
                #expect(CGSize(width: picture.width, height: picture.height) == CGSize(width: 1_200, height: 750))
                #expect(CGSize(width: pixels.width, height: pixels.height) == CGSize(width: 1_200, height: 750))
                #expect(pixels.isNear(green, x: 100, y: 100) && pixels.isNear(blue, x: 1_100, y: 100) && pixels.isNear(blue, x: 100, y: 700))
                #expect(picture.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
                #expect(picture.url.pathExtension == "png")
                #expect(UUID(uuidString: picture.url.deletingPathExtension().lastPathComponent) != nil)
            }
        }

        @Test func aSmallPictureKeepsItsSize() throws {
            try withFolder { folder in
                let picture = try Pictures.importPicture(encoded(blueImageWithGreenTopLeft(300, 200), as: .png), into: folder)

                #expect(CGSize(width: picture.width, height: picture.height) == CGSize(width: 300, height: 200))
            }
        }

        // a camera held upright stores its rows from the scene's right side: orientation 6
        @Test func aPictureOnItsSideComesOutUpright() throws {
            try withFolder { folder in
                let onItsSide = try encoded(blueImageWithGreenTopLeft(400, 300), as: .jpeg, [kCGImagePropertyOrientation: 6])
                let picture = try Pictures.importPicture(onItsSide, into: folder)

                let pixels = try Pixels(picture.png)
                #expect(CGSize(width: picture.width, height: picture.height) == CGSize(width: 300, height: 400))
                #expect(pixels.isNear(green, x: 250, y: 50) && pixels.isNear(blue, x: 50, y: 50) && pixels.isNear(blue, x: 250, y: 350))
                #expect(try properties(picture.png)[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
            }
        }

        @Test func theOriginalsMetadataIsLeftOut() throws {
            let original = try encoded(blueImageWithGreenTopLeft(400, 300), as: .jpeg, [
                kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 52.37, kCGImagePropertyGPSLatitudeRef: "N"],
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:01 10:00:00", kCGImagePropertyExifUserComment: "At home"],
            ])
            let before = try properties(original)
            try #require(before[kCGImagePropertyGPSDictionary] != nil && before[kCGImagePropertyExifDictionary] != nil)

            try withFolder { folder in
                let after = try properties(Pictures.importPicture(original, into: folder).png)

                #expect(after[kCGImagePropertyGPSDictionary] == nil)
                // ImageIO writes an Exif block of its own to every PNG
                let exif = after[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
                #expect(Set(exif.keys).isSubset(of: [kCGImagePropertyExifColorSpace, kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension]))
            }
        }

        @Test func aFileThatIsntAPictureIsRefused() throws {
            try withFolder { folder in
                #expect(throws: PictureFailure(code: "pictureUnreadable", message: "This file isn't a picture Heres can read.")) {
                    try Pictures.importPicture(Data("not a picture".utf8), into: folder)
                }
                #expect(!FileManager.default.fileExists(atPath: folder.path))
            }
        }

        @Test func aFileOver20MiBIsRefused() throws {
            let padded = try encoded(blueImageWithGreenTopLeft(10, 10), as: .png) + Data(count: 20 << 20)
            try withFolder { folder in
                #expect { try Pictures.importPicture(padded, into: folder) } throws: { ($0 as? PictureFailure)?.code == "pictureTooLarge" }
            }
        }

        // a decoded one would be refused as unreadable, since it holds 8 × 8 pixels
        @Test func aPictureOver50MegapixelsIsRefusedBeforeItIsDecoded() throws {
            let claiming = try pngClaiming(width: 10_000, height: 6_000)
            try #require(try properties(claiming)[kCGImagePropertyPixelWidth] as? Int == 10_000)

            try withFolder { folder in
                #expect { try Pictures.importPicture(claiming, into: folder) } throws: { ($0 as? PictureFailure)?.code == "pictureTooLarge" }
            }
        }

        @Test func aChosenFileIsReadAndOneTooLargeOrMissingIsRefused() throws {
            try withFolder { folder in
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let small = folder.appendingPathComponent("small.jpg"), large = folder.appendingPathComponent("large.png")
                try encoded(blueImageWithGreenTopLeft(300, 200), as: .jpeg).write(to: small)
                try Data(count: (20 << 20) + 1).write(to: large)

                #expect(try Pictures.importPicture(at: small, into: folder).width == 300)
                #expect { try Pictures.importPicture(at: large, into: folder) } throws: { ($0 as? PictureFailure)?.code == "pictureTooLarge" }
                #expect { try Pictures.importPicture(at: folder.appendingPathComponent("missing.png"), into: folder) } throws: {
                    guard let failure = $0 as? PictureFailure else { return false }
                    return failure.code == "pictureUnreadable" && failure.message.hasPrefix("The file couldn't be read: ")
                }
            }
        }
    }

    @Suite struct Outline {
        // a 600-pixel picture's bands are 2 red pixels and 1 white one
        @Test func theBandsRunJustOutsideTheMarkAndNothingElseChanges() throws {
            try withFolder { folder in
                let source = try Pictures.importPicture(encoded(blueImageWithGreenTopLeft(600, 400), as: .png), into: folder)

                let url = try Pictures.markPicture(at: source.url, rect: PictureRect(x: 350, y: 150, width: 100, height: 80), into: folder)

                let before = try Pixels(source.png), after = try Pixels(Data(contentsOf: url))
                #expect(after.row(190, 346...350) == [blue, white, red, red, blue])
                #expect(after.row(190, 449...453) == [blue, red, red, white, blue])
                #expect(after.column(400, 146...150) == [blue, white, red, red, blue])
                #expect(after.column(400, 229...233) == [blue, red, red, white, blue])
                #expect(after[347, 147] == white && after[348, 148] == red && after[452, 232] == white && after[451, 231] == red)
                let changed = (0..<400).map { y in (0..<600).count { after[$0, y] != before[$0, y] } }.reduce(0, +)
                #expect(changed == 106 * 86 - 100 * 80)
                #expect(CGSize(width: after.width, height: after.height) == CGSize(width: 600, height: 400))
                #expect(url != source.url && url.pathExtension == "png")
                #expect(try Data(contentsOf: source.url) == source.png)
            }
        }

        @Test func theBandsAreCutAtThePicturesEdges() throws {
            try withFolder { folder in
                let source = try Pictures.importPicture(encoded(blueImageWithGreenTopLeft(600, 400), as: .png), into: folder)

                let url = try Pictures.markPicture(at: source.url, rect: PictureRect(x: 0, y: 1, width: 50, height: 399), into: folder)

                let after = try Pixels(Data(contentsOf: url))
                #expect(after.column(0, 0...1) == [red, green] && after[0, 399] == blue)
                #expect(after.row(399, 49...53) == [blue, red, red, white, blue])
            }
        }

        @Test func aGrayPicturesOutlineIsRed() throws {
            let context = try context(100, 100, space: CGColorSpace.genericGrayGamma2_2, alpha: .none)
            let gray = try encoded(#require(context.makeImage()), as: .png)
            try withFolder { folder in
                let source = try Pictures.importPicture(gray, into: folder)

                let url = try Pictures.markPicture(at: source.url, rect: PictureRect(x: 20, y: 20, width: 10, height: 10), into: folder)

                #expect(try Pixels(Data(contentsOf: url))[19, 25] == red)
            }
        }

        @Test(arguments: [(551, 0, 50, 10), (0, 391, 10, 10)])
        func aMarkPastThePicturesEdgeIsRefused(x: Int, y: Int, width: Int, height: Int) throws {
            try withFolder { folder in
                let source = try Pictures.importPicture(encoded(blueImageWithGreenTopLeft(600, 400), as: .png), into: folder)

                #expect(throws: PictureFailure(code: "pictureFailed", message: "The marked area is outside the picture.")) {
                    try Pictures.markPicture(at: source.url, rect: PictureRect(x: x, y: y, width: width, height: height), into: folder)
                }
            }
        }

        @Test func aPictureWhoseFileIsMissingIsGone() throws {
            try withFolder { folder in
                let missing = folder.appendingPathComponent("a.png"), rect = try PictureRect(x: 0, y: 0, width: 1, height: 1)

                #expect { try Pictures.markPicture(at: missing, rect: rect, into: folder) } throws: { ($0 as? PictureFailure)?.code == "pictureGone" }
            }
        }
    }
}
