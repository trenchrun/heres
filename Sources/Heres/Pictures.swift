import CoreGraphics
import Foundation
import GitCore
import ImageIO
import UniformTypeIdentifiers

/// A picture written to the screenshots folder: its file, pixel size and PNG bytes.
struct WrittenPicture: Sendable {
    let url: URL
    let width: Int
    let height: Int
    let png: Data
}

/// A picture refused or not written: the bridge's error code and the message the page shows.
struct PictureFailure: Error, Sendable, Equatable {
    let code: String
    let message: String

    static let tooLarge = PictureFailure(
        code: "pictureTooLarge", message: "The picture is too large: Heres takes pictures up to 20 MB and 50 megapixels."
    )
    static let unreadable = PictureFailure(code: "pictureUnreadable", message: "This file isn't a picture Heres can read.")
    static let gone = PictureFailure(code: "pictureGone", message: "The picture is gone: Heres deletes pictures when their review or window closes.")

    static func notSaved(_ reason: String) -> PictureFailure {
        PictureFailure(code: "pictureFailed", message: "The picture couldn't be saved: \(reason)")
    }
}

/// Reads the pictures users add to comments and writes them, and their outlined copies, as PNGs.
enum Pictures {
    /// The most pixels of a picture `importPicture` decodes.
    static let maxPixels = 50_000_000

    /// Reads the file at `url`, when it isn't over the size limit, and imports its bytes.
    static func importPicture(at url: URL, into folder: URL) throws(PictureFailure) -> WrittenPicture {
        let data: Data
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= BridgeRequest.pictureBytesLimit else { throw PictureFailure.tooLarge }
            data = try Data(contentsOf: url)
        } catch let failure as PictureFailure {
            throw failure
        } catch {
            throw PictureFailure(code: "pictureUnreadable", message: "The file couldn't be read: \(error.localizedDescription)")
        }
        return try importPicture(data, into: folder)
    }

    /// Reads a file's bytes, turns its first image upright, scales it down and writes it as a new `<UUID>.png` in `folder`.
    static func importPicture(_ data: Data, into folder: URL) throws(PictureFailure) -> WrittenPicture {
        guard data.count <= BridgeRequest.pictureBytesLimit else { throw .tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { throw .unreadable }
        // divided, since the product of two large numbers overflows
        guard width <= maxPixels / height else { throw .tooLarge }
        // orientations 5 to 8 lie on their side
        let isTurned = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: isTurned ? longSide(width: height, height: width) : longSide(width: width, height: height),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw .unreadable }
        let (url, png) = try write(image, in: folder)
        return WrittenPicture(url: url, width: image.width, height: image.height, png: png)
    }

    /// Writes a copy of the PNG at `url` with `rect` outlined, as a new `<UUID>.png` in `folder`.
    static func markPicture(at url: URL, rect: PictureRect, into folder: URL) throws(PictureFailure) -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else { throw .gone }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw .notSaved("its file can't be read.")
        }
        guard rect.x + rect.width <= image.width, rect.y + rect.height <= image.height else {
            throw PictureFailure(code: "pictureFailed", message: "The marked area is outside the picture.")
        }
        guard let context = context(for: image) else { throw .notSaved("it couldn't be drawn.") }
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        // the context's y starts at the bottom, the mark's at the top
        let mark = CGRect(x: rect.x, y: image.height - rect.y - rect.height, width: rect.width, height: rect.height)
        let (red, white) = bandWidths(longSide: max(image.width, image.height))
        let redEdge = mark.insetBy(dx: -Double(red), dy: -Double(red)), whiteEdge = redEdge.insetBy(dx: -Double(white), dy: -Double(white))
        fill(between: mark, and: redEdge, CGColor(srgbRed: 1, green: 59 / 255, blue: 48 / 255, alpha: 1), in: context)
        fill(between: redEdge, and: whiteEdge, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), in: context)
        guard let outlined = context.makeImage() else { throw .notSaved("it couldn't be drawn.") }
        return try write(outlined, in: folder).url
    }

    /// The long side, in pixels, that a picture of this upright size is scaled to.
    static func longSide(width: Int, height: Int) -> Int {
        let long = Double(max(width, height)), short = Double(min(width, height))
        let scale = min(1, Double(AgentCosts.screenshotWidth) / long, Double(AgentCosts.screenshotHeight) / short)
        return Int((long * scale).rounded())
    }

    /// The widths in pixels of the outline's red and white bands, for a picture whose long side is `longSide`.
    static func bandWidths(longSide: Int) -> (red: Int, white: Int) {
        let red = max(2, Int((Double(longSide) / 300).rounded()))
        return (red, max(1, Int((Double(red) / 2).rounded())))
    }

    // keeps the picture's own colors when they are RGB; a gray picture gets sRGB, so the outline is red
    private static func context(for image: CGImage) -> CGContext? {
        let spaces = [image.colorSpace?.model == .rgb ? image.colorSpace : nil, CGColorSpace(name: CGColorSpace.sRGB)].compactMap(\.self)
        return spaces.lazy.compactMap { space in
            CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }.first
    }

    private static func fill(between inner: CGRect, and outer: CGRect, _ color: CGColor, in context: CGContext) {
        context.setFillColor(color)
        context.addRects([outer, inner])
        context.fillPath(using: .evenOdd)
    }

    private static func write(_ image: CGImage, in folder: URL) throws(PictureFailure) -> (url: URL, png: Data) {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw .notSaved("it couldn't be encoded.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw .notSaved("it couldn't be encoded.") }
        let png = data as Data, url = folder.appendingPathComponent("\(UUID().uuidString).png", isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: url, options: .withoutOverwriting)
        } catch {
            throw .notSaved(error.localizedDescription)
        }
        return (url, png)
    }
}
