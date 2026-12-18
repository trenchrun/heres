import Foundation

/// Writes a PDF of `pages` in order: Helvetica text, filled rectangles and a small RGB logo, with no dates or ids, so the same pages give the same bytes.
public enum PDFWriter {
    /// A page of `width` × `height` points before its rotation, whose items are placed on the page as it shows after the rotation.
    public struct Page: Sendable {
        public let width, height: Double
        /// The page's `/Rotate`: 0, 90, 180 or 270 degrees clockwise.
        public let rotation: Int
        public let items: [Item]

        public init(width: Double, height: Double, rotation: Int = 0, items: [Item]) {
            precondition([0, 90, 180, 270].contains(rotation), "a page's rotation is 0, 90, 180 or 270")
            (self.width, self.height, self.rotation, self.items) = (width, height, rotation, items)
        }
    }

    /// What a page draws, in points from the shown page's bottom-left corner; text in Windows-1252, `rgb` as 0xRRGGBB, the logo square.
    public enum Item: Sendable {
        case text(String, x: Double, y: Double, size: Double)
        case rectangle(x: Double, y: Double, width: Double, height: Double, rgb: UInt32)
        case logo(x: Double, y: Double, width: Double)
    }

    // an 8 × 8 paw, black on orange; its black pixels put NUL bytes into the file's first 8,000 bytes
    private static let paw = ["........", ".X.XX.X.", ".X.XX.X.", "........", "..XXXX..", ".XXXXXX.", ".XXXXXX.", "..X..X.."]
    private static let logoObject = 1, fontObject = 2, catalogObject = 3, pagesObject = 4, infoObject = 5

    /// The PDF's bytes: the logo's image first, then the font, catalog, page tree, `/Info` with `title`, and each page with its content stream.
    public static func document(_ pages: [Page], title: String) -> Data {
        var file = Data("%PDF-1.4\n%".utf8) + Data([0xE2, 0xE3, 0xCF, 0xD3, 0x0A])
        var offsets: [Int] = []
        func object(_ dictionary: String, stream: Data? = nil) {
            offsets.append(file.count)
            file += Data("\(offsets.count) 0 obj\n".utf8)
            if let stream {
                file += Data("<< \(dictionary) /Length \(stream.count) >>\nstream\n".utf8) + stream + Data("\nendstream\nendobj\n".utf8)
            } else {
                file += Data("<< \(dictionary) >>\nendobj\n".utf8)
            }
        }

        let logo = Data(paw.joined().flatMap { $0 == "X" ? [0, 0, 0] : [0xE6, 0x78, 0x28] as [UInt8] })
        object("/Type /XObject /Subtype /Image /Width 8 /Height 8 /ColorSpace /DeviceRGB /BitsPerComponent 8", stream: logo)
        object("/Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding")
        object("/Type /Catalog /Pages \(pagesObject) 0 R")
        let firstPage = infoObject + 1
        let kids = pages.indices.map { "\(firstPage + 2 * $0) 0 R" }.joined(separator: " ")
        object("/Type /Pages /Kids [\(kids)] /Count \(pages.count)")
        object("/Title \(literal(title))")
        for (index, page) in pages.enumerated() {
            let resources = "/Font << /F1 \(fontObject) 0 R >> /XObject << /Logo \(logoObject) 0 R >>"
            object(
                "/Type /Page /Parent \(pagesObject) 0 R /MediaBox [0 0 \(number(page.width)) \(number(page.height))] /Rotate \(page.rotation)"
                    + " /Resources << \(resources) >> /Contents \(firstPage + 2 * index + 1) 0 R"
            )
            object("", stream: Data(content(of: page).utf8))
        }

        let crossReference = file.count
        file += Data("xref\n0 \(offsets.count + 1)\n0000000000 65535 f \n".utf8)
        for offset in offsets { file += Data((String(format: "%010d", offset) + " 00000 n \n").utf8) }
        file += Data("trailer\n<< /Size \(offsets.count + 1) /Root \(catalogObject) 0 R /Info \(infoObject) 0 R >>\nstartxref\n\(crossReference)\n%%EOF\n".utf8)
        return file
    }

    private static func content(of page: Page) -> String {
        let (w, h) = (number(page.width), number(page.height))
        // maps the shown page's coordinates onto the unrotated page, which the viewer turns clockwise by the rotation
        let turn = switch page.rotation {
        case 90: "0 1 -1 0 \(w) 0 cm\n"
        case 180: "-1 0 0 -1 \(w) \(h) cm\n"
        case 270: "0 -1 1 0 0 \(h) cm\n"
        default: ""
        }
        return turn + page.items.map { item in
            switch item {
            case .text(let text, let x, let y, let size):
                "BT /F1 \(number(size)) Tf \(number(x)) \(number(y)) Td \(literal(text)) Tj ET\n"
            case .rectangle(let x, let y, let width, let height, let rgb):
                "q \([16, 8, 0].map { number(Double(rgb >> $0 & 0xFF) / 255) }.joined(separator: " ")) rg "
                    + "\(number(x)) \(number(y)) \(number(width)) \(number(height)) re f Q\n"
            case .logo(let x, let y, let width):
                "q \(number(width)) 0 0 \(number(width)) \(number(x)) \(number(y)) cm /Logo Do Q\n"
            }
        }.joined()
    }

    private static func literal(_ text: String) -> String {
        guard let bytes = text.data(using: .windowsCP1252) else { preconditionFailure("\(text) has characters outside Windows-1252") }
        return "(" + bytes.map { byte in
            switch byte {
            case UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "\\"): "\\" + String(UnicodeScalar(byte))
            case 0x20..<0x7F: String(UnicodeScalar(byte))
            default: String(format: "\\%03o", byte)
            }
        }.joined() + ")"
    }

    private static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.3f", value)
    }
}
