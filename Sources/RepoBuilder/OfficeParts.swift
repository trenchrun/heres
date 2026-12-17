import Foundation

/// A run's own formatting in a Word document or a deck.
struct RunFormat: OptionSet {
    let rawValue: Int

    static let bold = RunFormat(rawValue: 1), italic = RunFormat(rawValue: 2), underline = RunFormat(rawValue: 4), strike = RunFormat(rawValue: 8)
}

/// A picture of a Word document or a deck: its file name in the media folder, its bytes and its description.
struct OfficePicture {
    let file: String, data: Data, description: String
}

/// A Word document's parts, laid out as Word writes them, from its blocks and its lists' numbering.
enum Docx {
    enum Run {
        case text(String, RunFormat = [])
        case lineBreak, tab
        case link(String, url: String)
        case anchorLink(String, anchor: String)
        case bookmark(String, [Run])
        case inserted(String), deleted(String)
        /// Text moved away from here, or to here, by the tracked move `move`.
        case movedFrom(String, move: String), movedTo(String, move: String)
        /// Text whose formatting changed from `was` as a tracked change.
        case restyled(String, RunFormat, was: RunFormat)
        case field(String, instruction: String)
        case math(String)
        case footnote(String)
        case picture(OfficePicture)
        case chart(String)
        case textBox(String)
    }

    enum Block {
        case title([Run]), heading(Int, [Run]), paragraph([Run])
        /// A paragraph of the custom style Exclusion, a level-2 heading by its base style's outline level.
        case exclusionHeading([Run])
        /// A list item of `lists[list]` at `level` from 0.
        case item(list: Int, level: Int, [Run])
        case table([Row])
        case contentControl([Block])
    }

    struct Row {
        var header = false
        let cells: [Cell]
    }

    enum Cell {
        case text([Run]), mergeStart([Run]), merged
    }

    /// A list's numbering: each level's `w:numFmt` from level 0, the levels' start, and the first level's start override.
    struct List {
        let formats: [String]
        var start = 1
        var startOverride: Int?
    }

    static func parts(_ blocks: [Block], lists: [List]) -> [(name: String, data: Data)] {
        DocxWriter(lists: lists).parts(blocks)
    }
}

/// A deck's parts, laid out as PowerPoint writes them but without layouts, masters or themes, from its slides in order.
enum Pptx {
    struct Slide {
        /// The slide's `p:sldId` `id`, from 256, which stays the same when the slide moves.
        let id: Int
        var shapes: [Shape]
        var notes: [String] = []
        var hidden = false
    }

    enum Shape {
        /// A placeholder of `p:ph` `type`, or of no type, a body placeholder.
        case placeholder(String?, [Paragraph])
        case textBox([Paragraph])
        case table(firstRow: Bool, [[String]])
        case picture(OfficePicture)
        case chart(String), diagram(String)
        case video(String, url: String, poster: OfficePicture)
    }

    struct Paragraph {
        let runs: [Run]
        var level = 0
        var bullet: Bullet?

        init(_ runs: Run..., level: Int = 0, bullet: Bullet? = nil) {
            (self.runs, self.level, self.bullet) = (runs, level, bullet)
        }
    }

    enum Bullet {
        /// `a:buChar`, `a:buAutoNum` or `a:buNone`.
        case character(String), autoNumber, off
    }

    enum Run {
        case text(String, RunFormat = [])
        case lineBreak
        case slideNumber(String)
        case link(String, url: String)
    }

    static func parts(_ slides: [Slide]) -> [(name: String, data: Data)] {
        PptxWriter().parts(slides)
    }
}

private let declaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"
private let relationshipTypes = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
private let drawingML = "http://schemas.openxmlformats.org/drawingml/2006"
private let officeTypes = "application/vnd.openxmlformats-officedocument"

private func escaped(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

private func contentTypes(_ parts: [(name: String, data: Data)], overrides: [(part: String, type: String)]) -> String {
    let mediaTypes = ["png": "image/png", "emf": "image/x-emf", "jpeg": "image/jpeg"]
    let extensions = Set(parts.compactMap { $0.name.hasPrefix("word/media/") || $0.name.hasPrefix("ppt/media/") ? $0.name.split(separator: ".").last : nil })
    return declaration + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        + extensions.sorted().map { "<Default Extension=\"\($0)\" ContentType=\"\(mediaTypes[String($0)] ?? "application/octet-stream")\"/>" }.joined()
        + overrides.map { "<Override PartName=\"/\($0.part)\" ContentType=\"\($0.type)\"/>" }.joined() + "</Types>"
}

private func packageRelationships(main: String) -> String {
    declaration + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        + "<Relationship Id=\"rId1\" Type=\"\(relationshipTypes)/officeDocument\" Target=\"\(main)\"/></Relationships>"
}

private struct Relationships {
    private var entries: [(type: String, target: String, external: Bool)] = []

    mutating func id(_ type: String, _ target: String, external: Bool = false) -> String {
        if let index = entries.firstIndex(where: { $0.type == type && $0.target == target }) { return "rId\(index + 1)" }
        entries.append((type, target, external))
        return "rId\(entries.count)"
    }

    var xml: String {
        declaration + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + entries.enumerated().map { index, entry in
                "<Relationship Id=\"rId\(index + 1)\" Type=\"\(relationshipTypes)/\(entry.type)\" Target=\"\(escaped(entry.target))\""
                    + (entry.external ? " TargetMode=\"External\"" : "") + "/>"
            }.joined() + "</Relationships>"
    }
}

private func chartPart() -> String {
    declaration + "<c:chartSpace xmlns:c=\"\(drawingML)/chart\" xmlns:a=\"\(drawingML)/main\" xmlns:r=\"\(relationshipTypes)\">"
        + "<c:chart><c:plotArea><c:layout/></c:plotArea></c:chart></c:chartSpace>"
}

private final class DocxWriter {
    private static let namespaces = [
        "wpc=\"http://schemas.microsoft.com/office/word/2010/wordprocessingCanvas\"", "mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\"",
        "o=\"urn:schemas-microsoft-com:office:office\"", "r=\"\(relationshipTypes)\"", "m=\"http://schemas.openxmlformats.org/officeDocument/2006/math\"",
        "v=\"urn:schemas-microsoft-com:vml\"", "wp=\"\(drawingML)/wordprocessingDrawing\"",
        "w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"",
        "w14=\"http://schemas.microsoft.com/office/word/2010/wordml\"", "wps=\"http://schemas.microsoft.com/office/word/2010/wordprocessingShape\"",
        "a=\"\(drawingML)/main\"", "pic=\"\(drawingML)/picture\"", "c=\"\(drawingML)/chart\"",
    ].map { " xmlns:" + $0 }.joined()
    private static let tracked = " w:author=\"Dr Sam Patel\" w:date=\"2024-03-05T09:30:00Z\""

    private let lists: [Docx.List]
    private var relationships = Relationships()
    private var media: [String: Data] = [:]
    private var footnotes: [String] = []
    private var charts = 0, changeID = 0, bookmarkID = 0, drawingID = 0, controlID = 0

    init(lists: [Docx.List]) {
        self.lists = lists
    }

    func parts(_ blocks: [Docx.Block]) -> [(name: String, data: Data)] {
        _ = relationships.id("styles", "styles.xml")
        _ = relationships.id("numbering", "numbering.xml")
        let body = blocks.map(block).joined()
        let document = declaration + "<w:document\(Self.namespaces) mc:Ignorable=\"w14\"><w:body>" + body
            + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\""
            + " w:header=\"708\" w:footer=\"708\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        if !footnotes.isEmpty { _ = relationships.id("footnotes", "footnotes.xml") }

        let main = "\(officeTypes).wordprocessingml"
        var parts: [(name: String, data: Data)] = [
            ("word/document.xml", document), ("word/_rels/document.xml.rels", relationships.xml), ("word/styles.xml", styles),
            ("word/numbering.xml", numbering),
        ].map { (name: $0.0, data: Data($0.1.utf8)) }
        var overrides = [
            ("word/document.xml", "\(main).document.main+xml"), ("word/styles.xml", "\(main).styles+xml"), ("word/numbering.xml", "\(main).numbering+xml"),
        ]
        if !footnotes.isEmpty {
            parts.append((name: "word/footnotes.xml", data: Data(footnotesPart.utf8)))
            overrides.append(("word/footnotes.xml", "\(main).footnotes+xml"))
        }
        for chart in stride(from: 1, through: charts, by: 1) {
            parts.append((name: "word/charts/chart\(chart).xml", data: Data(chartPart().utf8)))
            overrides.append(("word/charts/chart\(chart).xml", "\(officeTypes).drawingml.chart+xml"))
        }
        parts += media.sorted { $0.key < $1.key }.map { (name: "word/media/\($0.key)", data: $0.value) }
        return [
            (name: "[Content_Types].xml", data: Data(contentTypes(parts, overrides: overrides).utf8)),
            (name: "_rels/.rels", data: Data(packageRelationships(main: "word/document.xml").utf8)),
        ] + parts
    }

    private func block(_ block: Docx.Block) -> String {
        switch block {
        case .title(let runs): return paragraph(style: "Title", runs)
        case .heading(let level, let runs): return paragraph(style: "Heading\(level)", runs)
        case .exclusionHeading(let runs): return paragraph(style: "Exclusion", runs)
        case .paragraph(let runs): return paragraph(style: nil, runs)
        case .item(let list, let level, let runs):
            return paragraph(style: "ListParagraph", numbering: "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(list + 1)\"/></w:numPr>", runs)
        case .table(let rows): return table(rows)
        case .contentControl(let blocks):
            controlID += 1
            return "<w:sdt><w:sdtPr><w:alias w:val=\"Office\"/><w:id w:val=\"\(controlID)\"/></w:sdtPr><w:sdtContent>"
                + blocks.map(self.block).joined() + "</w:sdtContent></w:sdt>"
        }
    }

    private func paragraph(style: String?, numbering: String = "", _ runs: [Docx.Run]) -> String {
        let style = style.map { "<w:pStyle w:val=\"\($0)\"/>" } ?? ""
        let properties = style.isEmpty && numbering.isEmpty ? "" : "<w:pPr>" + style + numbering + "</w:pPr>"
        return "<w:p>" + properties + runs.map(run).joined() + "</w:p>"
    }

    private func table(_ rows: [Docx.Row]) -> String {
        let columns = rows.map(\.cells.count).max() ?? 1, width = 9000 / columns
        let cells = rows.map { row in
            "<w:tr>" + (row.header ? "<w:trPr><w:tblHeader/></w:trPr>" : "") + row.cells.map { cell in
                let (merge, runs): (String, [Docx.Run]) = switch cell {
                case .text(let runs): ("", runs)
                case .mergeStart(let runs): ("<w:vMerge w:val=\"restart\"/>", runs)
                case .merged: ("<w:vMerge/>", [])
                }
                return "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/>\(merge)</w:tcPr>" + paragraph(style: nil, runs) + "</w:tc>"
            }.joined() + "</w:tr>"
        }
        return "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"0\" w:type=\"auto\"/></w:tblPr><w:tblGrid>"
            + String(repeating: "<w:gridCol w:w=\"\(width)\"/>", count: columns) + "</w:tblGrid>" + cells.joined() + "</w:tbl>"
    }

    private func run(_ run: Docx.Run) -> String {
        switch run {
        case .text(let text, let format): return textRun(text, format)
        case .lineBreak: return "<w:r><w:br/></w:r>"
        case .tab: return "<w:r><w:tab/></w:r>"
        case .link(let text, let url):
            return "<w:hyperlink r:id=\"\(relationships.id("hyperlink", url, external: true))\" w:history=\"1\">" + textRun(text, [], style: "Hyperlink")
                + "</w:hyperlink>"
        case .anchorLink(let text, let anchor):
            return "<w:hyperlink w:anchor=\"\(escaped(anchor))\" w:history=\"1\">" + textRun(text, [], style: "Hyperlink") + "</w:hyperlink>"
        case .bookmark(let name, let runs):
            let id = bookmarkID
            bookmarkID += 1
            return "<w:bookmarkStart w:id=\"\(id)\" w:name=\"\(escaped(name))\"/>" + runs.map(self.run).joined() + "<w:bookmarkEnd w:id=\"\(id)\"/>"
        case .inserted(let text): return "<w:ins\(change())>" + textRun(text, []) + "</w:ins>"
        case .deleted(let text): return "<w:del\(change())>" + textRun(text, [], tag: "w:delText") + "</w:del>"
        case .movedFrom(let text, let move): return moved("moveFrom", text, move)
        case .movedTo(let text, let move): return moved("moveTo", text, move)
        case .restyled(let text, let format, let was):
            let previous = properties(was)
            return textRun(text, format, change: "<w:rPrChange\(change())>" + (previous.isEmpty ? "<w:rPr/>" : previous) + "</w:rPrChange>")
        case .field(let result, let instruction):
            return "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\">\(escaped(instruction))</w:instrText></w:r>"
                + "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>" + textRun(result, []) + "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
        case .math(let text): return "<m:oMath><m:r><m:t>\(escaped(text))</m:t></m:r></m:oMath>"
        case .footnote(let text):
            footnotes.append(text)
            return "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteReference w:id=\"\(footnotes.count)\"/></w:r>"
        case .picture(let picture): return self.picture(picture)
        case .chart(let name):
            charts += 1
            let id = relationships.id("chart", "charts/chart\(charts).xml")
            let graphic = "<a:graphicData uri=\"\(drawingML)/chart\"><c:chart r:id=\"\(id)\"/></a:graphicData>"
            return "<w:r><w:drawing>" + inline(name: name, description: nil, graphic: graphic) + "</w:drawing></w:r>"
        case .textBox(let text): return textBox(text)
        }
    }

    private func textRun(_ text: String, _ format: RunFormat, style: String? = nil, change: String = "", tag: String = "w:t") -> String {
        "<w:r>" + properties(format, style: style, change: change) + "<\(tag) xml:space=\"preserve\">\(escaped(text))</\(tag)></w:r>"
    }

    // the style comes first and the formatting change last, as the schema orders them
    private func properties(_ format: RunFormat, style: String? = nil, change: String = "") -> String {
        let toggles = [(RunFormat.bold, "<w:b/>"), (.italic, "<w:i/>"), (.underline, "<w:u w:val=\"single\"/>"), (.strike, "<w:strike/>")]
        let content = (style.map { "<w:rStyle w:val=\"\($0)\"/>" } ?? "") + toggles.filter { format.contains($0.0) }.map(\.1).joined() + change
        return content.isEmpty ? "" : "<w:rPr>" + content + "</w:rPr>"
    }

    private func change() -> String {
        changeID += 1
        return " w:id=\"\(changeID)\"" + Self.tracked
    }

    private func moved(_ kind: String, _ text: String, _ move: String) -> String {
        let range = change()
        return "<w:\(kind)RangeStart\(range) w:name=\"\(escaped(move))\"/><w:\(kind)\(change())>" + textRun(text, []) + "</w:\(kind)>"
            + "<w:\(kind)RangeEnd w:id=\"\(changeID - 1)\"/>"
    }

    private func picture(_ picture: OfficePicture) -> String {
        media[picture.file] = picture.data
        let id = relationships.id("image", "media/\(picture.file)")
        let graphic = "<a:graphicData uri=\"\(drawingML)/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"0\" name=\"\(escaped(picture.file))\""
            + " descr=\"\(escaped(picture.description))\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(id)\"/><a:stretch><a:fillRect/>"
            + "</a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"914400\" cy=\"914400\"/></a:xfrm>"
            + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData>"
        return "<w:r><w:drawing>" + inline(name: "Picture", description: picture.description, graphic: graphic) + "</w:drawing></w:r>"
    }

    private func inline(name: String, description: String?, graphic: String) -> String {
        drawingID += 1
        let description = description.map { " descr=\"\(escaped($0))\"" } ?? ""
        return "<wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"914400\" cy=\"914400\"/>"
            + "<wp:docPr id=\"\(drawingID)\" name=\"\(escaped(name)) \(drawingID)\"\(description)/><a:graphic>" + graphic + "</a:graphic></wp:inline>"
    }

    // Word's text box: a Word 2010 shape, with a VML shape for older readers
    private func textBox(_ text: String) -> String {
        drawingID += 1
        let content = "<w:txbxContent>" + paragraph(style: nil, [.text(text)]) + "</w:txbxContent>"
        let shape = "<wps:wsp><wps:cNvSpPr txBox=\"1\"/><wps:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2743200\" cy=\"457200\"/></a:xfrm>"
            + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></wps:spPr><wps:txbx>" + content + "</wps:txbx><wps:bodyPr/></wps:wsp>"
        let anchor = "<wp:anchor distT=\"0\" distB=\"0\" distL=\"114300\" distR=\"114300\" simplePos=\"0\" relativeHeight=\"251659264\" behindDoc=\"0\""
            + " locked=\"0\" layoutInCell=\"1\" allowOverlap=\"1\"><wp:simplePos x=\"0\" y=\"0\"/><wp:positionH relativeFrom=\"column\"><wp:posOffset>0"
            + "</wp:posOffset></wp:positionH><wp:positionV relativeFrom=\"paragraph\"><wp:posOffset>0</wp:posOffset></wp:positionV>"
            + "<wp:extent cx=\"2743200\" cy=\"457200\"/><wp:wrapSquare wrapText=\"bothSides\"/><wp:docPr id=\"\(drawingID)\" name=\"Text Box \(drawingID)\"/>"
            + "<a:graphic><a:graphicData uri=\"http://schemas.microsoft.com/office/word/2010/wordprocessingShape\">" + shape
            + "</a:graphicData></a:graphic></wp:anchor>"
        return "<w:r><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing>" + anchor + "</w:drawing></mc:Choice><mc:Fallback><w:pict>"
            + "<v:rect style=\"width:216pt;height:36pt\"><v:textbox>" + content + "</v:textbox></v:rect></w:pict></mc:Fallback></mc:AlternateContent></w:r>"
    }

    private var styles: String {
        func style(_ id: String, _ name: String, basedOn: String? = "Normal", custom: Bool = false, paragraph: String = "", run: String = "") -> String {
            "<w:style w:type=\"paragraph\"\(custom ? " w:customStyle=\"1\"" : "") w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>"
                + (basedOn.map { "<w:basedOn w:val=\"\($0)\"/>" } ?? "") + "<w:qFormat/>" + (paragraph.isEmpty ? "" : "<w:pPr>\(paragraph)</w:pPr>")
                + (run.isEmpty ? "" : "<w:rPr>\(run)</w:rPr>") + "</w:style>"
        }
        let headings = (1...6).map { style("Heading\($0)", "heading \($0)", paragraph: "<w:keepNext/><w:outlineLvl w:val=\"\($0 - 1)\"/>", run: "<w:b/>") }
        return declaration + "<w:styles xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:docDefaults><w:rPrDefault><w:rPr>"
            + "<w:rFonts w:ascii=\"Calibri\" w:hAnsi=\"Calibri\"/><w:sz w:val=\"22\"/><w:lang w:val=\"en-GB\"/></w:rPr></w:rPrDefault></w:docDefaults>"
            + style("Normal", "Normal", basedOn: nil).replacingOccurrences(of: "w:type=\"paragraph\"", with: "w:type=\"paragraph\" w:default=\"1\"")
            + style("Title", "Title", run: "<w:sz w:val=\"56\"/>") + headings.joined()
            + style("ExclusionBase", "Exclusion Base", custom: true, paragraph: "<w:outlineLvl w:val=\"1\"/>")
            + style("Exclusion", "Exclusion", basedOn: "ExclusionBase", custom: true, run: "<w:i/>")
            + style("ListParagraph", "List Paragraph", paragraph: "<w:ind w:left=\"720\"/>")
            + "<w:style w:type=\"character\" w:default=\"1\" w:styleId=\"DefaultParagraphFont\"><w:name w:val=\"Default Paragraph Font\"/></w:style>"
            + "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/><w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/>"
            + "</w:rPr></w:style><w:style w:type=\"character\" w:styleId=\"FootnoteReference\"><w:name w:val=\"footnote reference\"/><w:rPr>"
            + "<w:vertAlign w:val=\"superscript\"/></w:rPr></w:style><w:style w:type=\"table\" w:styleId=\"TableGrid\"><w:name w:val=\"Table Grid\"/>"
            + "</w:style></w:styles>"
    }

    private var numbering: String {
        let abstracts = lists.enumerated().map { index, list in
            "<w:abstractNum w:abstractNumId=\"\(index)\"><w:multiLevelType w:val=\"hybridMultilevel\"/>" + list.formats.enumerated().map { level, format in
                let text = format == "bullet" ? (level % 2 == 0 ? "•" : "o") : "%\(level + 1)."
                return "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"\(list.start)\"/><w:numFmt w:val=\"\(format)\"/><w:lvlText w:val=\"\(text)\"/>"
                    + "<w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\(720 * (level + 1))\" w:hanging=\"360\"/></w:pPr></w:lvl>"
            }.joined() + "</w:abstractNum>"
        }
        let nums = lists.enumerated().map { index, list in
            "<w:num w:numId=\"\(index + 1)\"><w:abstractNumId w:val=\"\(index)\"/>"
                + (list.startOverride.map { "<w:lvlOverride w:ilvl=\"0\"><w:startOverride w:val=\"\($0)\"/></w:lvlOverride>" } ?? "") + "</w:num>"
        }
        return declaration + "<w:numbering xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">" + abstracts.joined() + nums.joined()
            + "</w:numbering>"
    }

    private var footnotesPart: String {
        let separators = "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>"
            + "<w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>"
        return declaration + "<w:footnotes xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">" + separators
            + footnotes.enumerated().map { "<w:footnote w:id=\"\($0 + 1)\"><w:p><w:r><w:t>\(escaped($1))</w:t></w:r></w:p></w:footnote>" }.joined()
            + "</w:footnotes>"
    }
}

private final class PptxWriter {
    private static let namespaces = " xmlns:a=\"\(drawingML)/main\" xmlns:r=\"\(relationshipTypes)\""
        + " xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\""

    private var media: [String: Data] = [:]
    private var charts = 0, diagrams = 0

    func parts(_ slides: [Pptx.Slide]) -> [(name: String, data: Data)] {
        var presentation = Relationships()
        var parts: [(name: String, data: Data)] = []
        let main = "\(officeTypes).presentationml"
        var overrides = [("ppt/presentation.xml", "\(main).presentation.main+xml")]
        var list = ""
        for (index, slide) in slides.enumerated() {
            let number = index + 1
            list += "<p:sldId id=\"\(slide.id)\" r:id=\"\(presentation.id("slide", "slides/slide\(number).xml"))\"/>"
            var relationships = Relationships()
            let shapes = slide.shapes.enumerated().map { shape(id: $0 + 2, $1, relationships: &relationships) }.joined()
            if !slide.notes.isEmpty {
                _ = relationships.id("notesSlide", "../notesSlides/notesSlide\(number).xml")
                var back = Relationships()
                _ = back.id("slide", "../slides/slide\(number).xml")
                parts.append((name: "ppt/notesSlides/notesSlide\(number).xml", data: Data(notesSlide(slide.notes).utf8)))
                parts.append((name: "ppt/notesSlides/_rels/notesSlide\(number).xml.rels", data: Data(back.xml.utf8)))
                overrides.append(("ppt/notesSlides/notesSlide\(number).xml", "\(main).notesSlide+xml"))
            }
            let xml = declaration + "<p:sld\(Self.namespaces)\(slide.hidden ? " show=\"0\"" : "")><p:cSld>" + tree(shapes)
                + "</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"
            parts.append((name: "ppt/slides/slide\(number).xml", data: Data(xml.utf8)))
            parts.append((name: "ppt/slides/_rels/slide\(number).xml.rels", data: Data(relationships.xml.utf8)))
            overrides.append(("ppt/slides/slide\(number).xml", "\(main).slide+xml"))
        }
        for chart in stride(from: 1, through: charts, by: 1) {
            parts.append((name: "ppt/charts/chart\(chart).xml", data: Data(chartPart().utf8)))
            overrides.append(("ppt/charts/chart\(chart).xml", "\(officeTypes).drawingml.chart+xml"))
        }
        for diagram in stride(from: 1, through: diagrams, by: 1) {
            for part in Self.diagramParts {
                let xml = declaration + "<dgm:\(part.element) xmlns:dgm=\"\(drawingML)/diagram\" xmlns:a=\"\(drawingML)/main\"/>"
                parts.append((name: "ppt/diagrams/\(part.name)\(diagram).xml", data: Data(xml.utf8)))
                overrides.append(("ppt/diagrams/\(part.name)\(diagram).xml", "\(officeTypes).drawingml.\(part.contentType)+xml"))
            }
        }
        let presentationXML = declaration + "<p:presentation\(Self.namespaces) saveSubsetFonts=\"1\"><p:sldIdLst>" + list + "</p:sldIdLst>"
            + "<p:sldSz cx=\"12192000\" cy=\"6858000\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>"
        parts = [
            (name: "ppt/presentation.xml", data: Data(presentationXML.utf8)), (name: "ppt/_rels/presentation.xml.rels", data: Data(presentation.xml.utf8)),
        ] + parts + media.sorted { $0.key < $1.key }.map { (name: "ppt/media/\($0.key)", data: $0.value) }
        return [
            (name: "[Content_Types].xml", data: Data(contentTypes(parts, overrides: overrides).utf8)),
            (name: "_rels/.rels", data: Data(packageRelationships(main: "ppt/presentation.xml").utf8)),
        ] + parts
    }

    private static let diagramParts: [(attribute: String, name: String, element: String, relationship: String, contentType: String)] = [
        ("dm", "data", "dataModel", "diagramData", "diagramData"), ("lo", "layout", "layoutDef", "diagramLayout", "diagramLayout"),
        ("qs", "quickStyle", "styleDef", "diagramQuickStyle", "diagramStyle"), ("cs", "colors", "colorsDef", "diagramColors", "diagramColors"),
    ]

    private func tree(_ shapes: String) -> String {
        "<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/>"
            + "<a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>" + shapes + "</p:spTree>"
    }

    private func shape(id: Int, _ shape: Pptx.Shape, relationships: inout Relationships) -> String {
        switch shape {
        case .placeholder(let type, let paragraphs):
            let placeholder = switch type {
            case nil: "<p:ph idx=\"1\"/>"
            case let type? where type == "title" || type == "ctrTitle": "<p:ph type=\"\(type)\"/>"
            case let type?: "<p:ph type=\"\(type)\" idx=\"1\"/>"
            }
            let name = type.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Content Placeholder"
            return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name) \(id - 1)\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr>"
                + placeholder + "</p:nvPr></p:nvSpPr><p:spPr/>" + body(paragraphs, relationships: &relationships) + "</p:sp>"
        case .textBox(let paragraphs):
            let frame = "<a:xfrm><a:off x=\"838200\" y=\"\(365125 + 600000 * (id - 2))\"/><a:ext cx=\"10515600\" cy=\"1325563\"/></a:xfrm>"
            return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"TextBox \(id - 1)\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr>" + frame
                + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>" + body(paragraphs, relationships: &relationships) + "</p:sp>"
        case .table(let firstRow, let rows):
            let columns = rows.map(\.count).max() ?? 1
            let table = "<a:tbl><a:tblPr\(firstRow ? " firstRow=\"1\"" : "") bandRow=\"1\"/><a:tblGrid>"
                + String(repeating: "<a:gridCol w=\"\(10515600 / columns)\"/>", count: columns) + "</a:tblGrid>" + rows.map { cells in
                    "<a:tr h=\"370840\">" + cells.map { "<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>" + paragraph(.init(.text($0)), relationships: &relationships)
                        + "</a:txBody><a:tcPr/></a:tc>" }.joined() + "</a:tr>"
                }.joined() + "</a:tbl>"
            return graphicFrame(id: id, name: "Table", uri: "\(drawingML)/table", table)
        case .picture(let picture):
            return self.picture(id: id, picture, relationships: &relationships)
        case .chart(let name):
            charts += 1
            let chart = "<c:chart xmlns:c=\"\(drawingML)/chart\" r:id=\"\(relationships.id("chart", "../charts/chart\(charts).xml"))\"/>"
            return graphicFrame(id: id, name: name, uri: "\(drawingML)/chart", chart)
        case .diagram(let name):
            diagrams += 1
            let ids = Self.diagramParts.map { part in
                "r:\(part.attribute)=\"\(relationships.id(part.relationship, "../diagrams/\(part.name)\(diagrams).xml"))\""
            }
            let relIds = "<dgm:relIds xmlns:dgm=\"\(drawingML)/diagram\" \(ids.joined(separator: " "))/>"
            return graphicFrame(id: id, name: name, uri: "\(drawingML)/diagram", relIds)
        case .video(let name, let url, let poster):
            let link = relationships.id("video", url, external: true)
            return self.picture(id: id, poster, name: name, media: "<a:videoFile r:link=\"\(link)\"/>", relationships: &relationships)
        }
    }

    private func graphicFrame(id: Int, name: String, uri: String, _ content: String) -> String {
        "<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id=\"\(id)\" name=\"\(escaped(name)) \(id - 1)\"/><p:cNvGraphicFramePr><a:graphicFrameLocks noGrp=\"1\"/>"
            + "</p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x=\"838200\" y=\"1825625\"/><a:ext cx=\"10515600\" cy=\"2000000\"/>"
            + "</p:xfrm><a:graphic><a:graphicData uri=\"\(uri)\">" + content + "</a:graphicData></a:graphic></p:graphicFrame>"
    }

    private func picture(id: Int, _ picture: OfficePicture, name: String? = nil, media video: String = "", relationships: inout Relationships) -> String {
        media[picture.file] = picture.data
        let embed = relationships.id("image", "../media/\(picture.file)")
        return "<p:pic><p:nvPicPr><p:cNvPr id=\"\(id)\" name=\"\(escaped(name ?? "Picture \(id - 1)"))\" descr=\"\(escaped(picture.description))\"/>"
            + "<p:cNvPicPr><a:picLocks noChangeAspect=\"1\"/></p:cNvPicPr><p:nvPr>\(video)</p:nvPr></p:nvPicPr><p:blipFill><a:blip r:embed=\"\(embed)\"/>"
            + "<a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"9601200\" y=\"4572000\"/><a:ext cx=\"1828800\" cy=\"1828800\"/>"
            + "</a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
    }

    private func body(_ paragraphs: [Pptx.Paragraph], relationships: inout Relationships) -> String {
        "<p:txBody><a:bodyPr/><a:lstStyle/>" + paragraphs.map { paragraph($0, relationships: &relationships) }.joined() + "</p:txBody>"
    }

    private func paragraph(_ paragraph: Pptx.Paragraph, relationships: inout Relationships) -> String {
        let bullet = switch paragraph.bullet {
        case .character(let character): "<a:buFont typeface=\"Arial\"/><a:buChar char=\"\(escaped(character))\"/>"
        case .autoNumber: "<a:buFont typeface=\"+mj-lt\"/><a:buAutoNum type=\"arabicPeriod\"/>"
        case .off: "<a:buNone/>"
        case nil: ""
        }
        let level = paragraph.level == 0 ? "" : " lvl=\"\(paragraph.level)\""
        let paragraphProperties = level.isEmpty && bullet.isEmpty ? "" : bullet.isEmpty ? "<a:pPr\(level)/>" : "<a:pPr\(level)>\(bullet)</a:pPr>"
        let runs = paragraph.runs.map { run -> String in
            switch run {
            case .text(let text, let format): return "<a:r>" + properties(format) + "<a:t>\(escaped(text))</a:t></a:r>"
            case .lineBreak: return "<a:br><a:rPr lang=\"en-GB\"/></a:br>"
            case .slideNumber(let number):
                return "<a:fld id=\"{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}\" type=\"slidenum\"><a:rPr lang=\"en-GB\"/><a:t>\(number)</a:t></a:fld>"
            case .link(let text, let url):
                let link = "<a:hlinkClick r:id=\"\(relationships.id("hyperlink", url, external: true))\"/>"
                return "<a:r><a:rPr lang=\"en-GB\" dirty=\"0\">\(link)</a:rPr><a:t>\(escaped(text))</a:t></a:r>"
            }
        }
        return "<a:p>" + paragraphProperties + runs.joined() + (paragraph.runs.isEmpty ? "<a:endParaRPr lang=\"en-GB\"/>" : "") + "</a:p>"
    }

    private func properties(_ format: RunFormat) -> String {
        let attributes = [(RunFormat.bold, " b=\"1\""), (.italic, " i=\"1\""), (.underline, " u=\"sng\""), (.strike, " strike=\"sngStrike\"")]
        return "<a:rPr lang=\"en-GB\"" + attributes.filter { format.contains($0.0) }.map(\.1).joined() + " dirty=\"0\"/>"
    }

    private func notesSlide(_ notes: [String]) -> String {
        let image = "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Slide Image Placeholder 1\"/><p:cNvSpPr><a:spLocks noGrp=\"1\" noRot=\"1\""
            + " noChangeAspect=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"sldImg\"/></p:nvPr></p:nvSpPr><p:spPr/></p:sp>"
        let text = "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Notes Placeholder 2\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr>"
            + "<p:ph type=\"body\" idx=\"1\"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>"
            + notes.map { "<a:p><a:r><a:rPr lang=\"en-GB\" dirty=\"0\"/><a:t>\(escaped($0))</a:t></a:r></a:p>" }.joined() + "</p:txBody></p:sp>"
        return declaration + "<p:notes\(Self.namespaces)><p:cSld>" + tree(image + text) + "</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>"
    }
}
