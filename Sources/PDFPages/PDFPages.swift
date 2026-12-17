import CoreGraphics
import CryptoKit
import Foundation
import GitCore
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A page as the `pdf` request describes it: its size in points as shown, its text, and its drawing's fingerprint in lowercase hex.
public struct PDFPageSummary: Sendable, Equatable {
    public let width, height: Double
    public let text, fingerprint: String
}

/// A PDF's pages, or why they can't be shown.
public enum PDFReading: Sendable, Equatable {
    case pages([PDFPageSummary]), unreadable, locked, tooManyPages(Int)
}

/// A page drawn as a PNG of `width` × `height` pixels, or why it can't be.
public enum PDFPageDrawing: Sendable, Equatable {
    case drawn(png: Data, width: Int, height: Int), unreadable, locked, tooManyPages(Int), noPage
}

/// Reads a PDF's pages and draws them with PDFKit, each call opening its own document off the caller's actor.
public enum PDFPages {
    /// The most pixels a page's drawing has.
    public static let pixelLimit = 8_000_000
    private static let fingerprintSide = 512.0

    private enum Refusal: Error {
        case unreadable, locked, tooManyPages(Int)
    }

    /// Reads each page's size, text and fingerprint.
    @concurrent public static func read(_ bytes: Data) async -> PDFReading {
        let document: PDFDocument
        switch open(bytes) {
        case .success(let opened): document = opened
        case .failure(.unreadable): return .unreadable
        case .failure(.locked): return .locked
        case .failure(.tooManyPages(let count)): return .tooManyPages(count)
        }
        var pages: [PDFPageSummary] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { return .unreadable }
            let size = shownSize(of: page)
            pages.append(PDFPageSummary(width: size.width, height: size.height, text: page.string ?? "", fingerprint: fingerprint(of: page, size: size)))
        }
        return .pages(pages)
    }

    /// Draws a page, numbered from 1, as a PNG `width` pixels wide, or narrower when that would be over `pixelLimit` pixels.
    @concurrent public static func draw(_ bytes: Data, page number: Int, width: Int) async -> PDFPageDrawing {
        precondition(width >= 1, "a page draws at least 1 pixel wide")
        let document: PDFDocument
        switch open(bytes) {
        case .success(let opened): document = opened
        case .failure(.unreadable): return .unreadable
        case .failure(.locked): return .locked
        case .failure(.tooManyPages(let count)): return .tooManyPages(count)
        }
        guard (1...document.pageCount).contains(number), let page = document.page(at: number - 1) else { return .noPage }
        let size = shownSize(of: page), pixels = drawingSize(of: size, width: width)
        guard let image = bitmap(of: page, size: size, width: pixels.width, height: pixels.height).makeImage() else {
            preconditionFailure("a bitmap context makes an image")
        }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            preconditionFailure("ImageIO writes PNGs")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { preconditionFailure("ImageIO encodes a \(pixels.width) × \(pixels.height) bitmap as a PNG") }
        return .drawn(png: png as Data, width: pixels.width, height: pixels.height)
    }

    // the pixels of a drawing `width` wide of a page of `size` points, narrowed to the widest that fits within `pixelLimit` pixels
    private static func drawingSize(of size: CGSize, width: Int) -> (width: Int, height: Int) {
        func height(_ width: Int) -> Int { max(1, Int((Double(width) * size.height / size.width).rounded())) }
        guard width * height(width) > pixelLimit else { return (width, height(width)) }
        var narrower = min(width, max(1, Int((Double(pixelLimit) * size.width / size.height).squareRoot())))
        while narrower > 1, narrower * height(narrower) > pixelLimit { narrower -= 1 }
        while narrower < width, (narrower + 1) * height(narrower + 1) <= pixelLimit { narrower += 1 }
        return (narrower, height(narrower))
    }

    private static func open(_ bytes: Data) -> Result<PDFDocument, Refusal> {
        guard let document = PDFDocument(data: bytes) else { return .failure(.unreadable) }
        if document.isLocked { return .failure(.locked) }
        if document.pageCount == 0 { return .failure(.unreadable) }
        if document.pageCount > BridgeRequest.pdfPagesLimit { return .failure(.tooManyPages(document.pageCount)) }
        return .success(document)
    }

    // the crop box's size with the page's rotation applied, each side at least 1 point
    private static func shownSize(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
        return CGSize(width: max(1, turned ? box.height : box.width), height: max(1, turned ? box.width : box.height))
    }

    // the SHA-256 of the page's bitmap fitted within 512 × 512 pixels
    private static func fingerprint(of page: PDFPage, size: CGSize) -> String {
        let scale = min(fingerprintSide / size.width, fingerprintSide / size.height)
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        let context = bitmap(of: page, size: size, width: width, height: height)
        let bytes = UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * context.height)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    // the page's crop box, rotated, with its annotations, on white, scaled to fill the bitmap: 8-bit premultiplied RGBA in sRGB
    private static func bitmap(of page: PDFPage, size: CGSize, width: Int, height: Int) -> CGContext {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            preconditionFailure("an sRGB bitmap context of \(width) × \(height) pixels")
        }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        page.draw(with: .cropBox, to: context)
        return context
    }
}
