import Foundation

/// The repo the `office` web fixtures are recorded from: a pet insurance team's office files, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum OfficeRepo {
    private static let you = "Priya Nair <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit, so the worktree overview's last activity is the same on every run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)

    /// Builds the history in a new temporary repo, on branch `main`, with an uncommitted edit and an untracked PDF.
    public static func make() throws -> RepoBuilder {
        let repo = try RepoBuilder()
        do {
            try build(repo)
        } catch {
            try? repo.remove()
            throw error
        }
        return repo
    }

    private static func build(_ repo: RepoBuilder) throws {
        try repo.config("user.email", "you@example.com")
        try repo.write("policy/wording.docx", bytes: try Zip.archive(Docx.parts(wording(.first), lists: lists)))
        try repo.write("sales/pitch.pptx", bytes: try Zip.archive(Pptx.parts(pitch(refreshed: false))))
        try repo.write("marketing/brochure.pdf", bytes: brochurePDF(updated: false, title: "Brochure"))
        try repo.commit("Start the office files", author: you)

        try repo.write("policy/wording.docx", bytes: try Zip.archive(Docx.parts(wording(.tightened), lists: lists)))
        try repo.commit("Tighten the dental cover wording" + claudeTrailer, author: you)

        try repo.write("policy/wording.docx", bytes: try Zip.archive(Docx.parts(wording(.tracked), lists: lists)))
        try repo.commit("Add the vet's suggested edits", author: you)

        try repo.write("sales/pitch.pptx", bytes: try Zip.archive(Pptx.parts(pitch(refreshed: true))))
        try repo.commit("Refresh the pitch" + claudeTrailer, author: you)

        try repo.write("marketing/brochure.pdf", bytes: brochurePDF(updated: true, title: "Brochure"))
        try repo.commit("Update the brochure prices" + claudeTrailer, author: you)

        try repo.write("claims/claim-form.pdf", bytes: claimFormPDF(office: "12 King Street, Manchester M2 4WU"))
        try repo.write("policy/wording-2019.docx", bytes: wordDocument97)
        try repo.write("scans/damaged.pdf", bytes: damagedPDF)
        try repo.commit("Add the claim form and old files", author: you)

        try repo.write("marketing/brochure.pdf", bytes: brochurePDF(updated: true, title: "Brochure 2024"))
        try repo.commit("Re-export the brochure", author: you)

        try repo.write("claims/claim-form.pdf", bytes: claimFormPDF(office: "1 Park Row, Leeds LS1 5AB"))
        try repo.commit("Fix the claim form's address" + claudeTrailer, author: you)

        try repo.write("policy/wording.docx", bytes: try Zip.archive(Docx.parts(wording(.edited), lists: lists)))
        try repo.write("marketing/flyer.pdf", bytes: flyerPDF)
        for path in ["policy/wording.docx", "marketing/flyer.pdf"] { try repo.touch(path, at: changedAt) }
    }

    private enum Stage: Int, Comparable {
        case first, tightened, tracked, edited

        static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    // bullets; numbers with letters and roman numerals below them; capital letters from C
    private static let lists = [
        Docx.List(formats: ["bullet", "bullet"]),
        Docx.List(formats: ["decimal", "lowerLetter", "lowerRoman"]),
        Docx.List(formats: ["upperLetter"], startOverride: 3),
    ]

    private static func wording(_ stage: Stage) -> [Docx.Block] {
        let tightened = stage >= .tightened, tracked = stage >= .tracked
        func paragraph(_ text: String) -> Docx.Block { .paragraph([.text(text)]) }
        func item(_ list: Int, _ level: Int, _ text: String) -> Docx.Block { .item(list: list, level: level, [.text(text)]) }

        var blocks: [Docx.Block] = [
            .title([.text("Paws & Claws Policy Wording")]),
            .paragraph([
                .text("This wording explains what your policy covers, what it doesn't, and how to claim. Read it with your "),
                .text("policy schedule", .bold), .text("."),
            ]),
            .heading(1, [.bookmark("about", [.text("1. About this policy")])]),
            .paragraph([
                .text("We are Paws & Claws Pet Insurance Ltd, "), .text("authorised and regulated", .italic), .text(" by the Financial Conduct Authority."),
                .footnote("Firm reference number 123456."),
            ]),
            .paragraph([
                .text("Your policy runs for 12 months from the start date on your schedule."), .lineBreak,
                .text("It renews each year unless you tell us otherwise."),
            ]),
            .paragraph([.text("Policy number:"), .tab, .text("PC-2024-0042")]),
            .contentControl([paragraph("Issued by the Leeds office for Priya Nair.")]),
            .paragraph([.text("Issued on "), .field("4 March 2024", instruction: " DATE \\@ \"d MMMM yyyy\" "), .text(".")]),
            .heading(1, [.text("2. What we cover")]),
            .heading(2, [.text("2.1 Vet fees")]),
            .paragraph(tracked
                ? [.text("We pay vet fees for treating an accident or illness, "), .restyled("up to the limit on your schedule", .italic, was: []), .text(".")]
                : [.text("We pay vet fees for treating an accident or illness, up to the limit on your schedule.")]),
            item(0, 0, "Consultations and examinations"),
            item(0, 0, "Diagnostic tests and scans"),
        ]
        if tightened { blocks.append(item(0, 1, "Including MRI and CT scans")) }
        blocks += [
            item(0, 0, "Surgery and hospital stays"),
            item(0, 1, "Overnight stays of up to 10 nights"),
            item(0, 0, "Prescribed medicines"),
            .heading(2, [.text(tightened ? "2.2 Dental accidents and illness" : "2.2 Dental cover")]),
            paragraph("We cover dental treatment after an accident, or for gum disease " + (tightened ? "or a broken tooth " : "") + "your vet diagnosed."),
            .paragraph([.text("Routine cleaning is not covered.", tightened ? .bold : []), .text(" Ask your vet about a dental plan.")]),
            item(1, 0, "Your pet must have a dental check every 12 months."),
            item(1, 1, "The check must be with a registered vet."),
            item(1, 2, "Keep the vet's report."),
            item(1, 2, "Send it with any dental claim."),
        ]
        if !tightened { blocks.append(item(1, 1, "Missed checks pause dental cover until the next check.")) }
        blocks += [
            item(1, 0, "Treatment must start within 30 days of diagnosis."),
            .heading(1, [.text("3. What we don't cover")]),
            paragraph("We don't pay for anything your schedule lists as excluded, or for the conditions below."),
            .exclusionHeading([.text("Pre-existing conditions")]),
            paragraph("A condition is pre-existing when it showed signs, or your vet treated it, before your policy started."),
            paragraph("We don't cover pre-existing conditions unless your schedule names them."),
            .paragraph([
                .text("Hereditary conditions are covered from the first day, "), .text("including", .underline), .text(" hip dysplasia. The "),
                .text("12-month waiting period", .strike), .text(" no longer applies."),
            ]),
            .heading(2, [.text("Other exclusions")]),
            item(2, 0, "Cosmetic treatment"),
            item(2, 0, "Pregnancy and giving birth"),
            item(2, 0, "Food, unless your vet prescribes it"),
            paragraph("Exclusions A and B are on your schedule."),
            .heading(1, [.text("4. Making a claim")]),
            .paragraph([
                .text("Claim online at "), .link("pawsandclaws.example/claims", url: "https://pawsandclaws.example/claims"), .text(" or call us. See "),
                .anchorLink("About this policy", anchor: "about"), .text(" for who we are."),
            ]),
            .paragraph(tracked
                ? [
                    .text("Send your vet's invoice and treatment notes within "), .deleted("90"), .inserted("120"), .text(" days of treatment."),
                    .movedTo(" Keep copies of what you send.", move: "copies"),
                ]
                : [.text("Send your vet's invoice and treatment notes within 90 days of treatment.")]),
            .paragraph([.textBox("Tip: online claims are paid fastest.")]),
            .paragraph([
                .text("We aim to pay within \(stage == .edited ? "four" : "five") working days of receiving everything we need."),
                tracked ? .movedFrom(" Keep copies of what you send.", move: "copies") : .text(" Keep copies of what you send."),
            ]),
            .heading(1, [.text("5. Limits and excess")]),
            paragraph("Each claim has an excess, the part you pay. The table shows the limits for each kind of cover."),
            .table([
                Docx.Row(header: true, cells: [.text([.text("Cover", .bold)]), .text([.text("Limit", .bold)]), .text([.text("Excess", .bold)])]),
                Docx.Row(cells: [.text([.text("Vet fees")]), .text([.text("£4,000 a year")]), .mergeStart([.text("£99 a claim")])]),
                Docx.Row(cells: [.text([.text("Dental")]), .text([.text(tightened ? "£750 a year" : "£500 a year")]), .merged]),
                Docx.Row(cells: [.text([.text("Third-party liability, dogs only")]), .text([.text("£1,000,000")]), .text([.text("£250 a claim")])]),
            ]),
            paragraph("We work out what we pay as:"),
            .paragraph([.math("payment = vet fees − excess")]),
            .paragraph([.chart("Claims paid by month")]),
            .heading(1, [.text("6. Contact us")]),
            .paragraph([.picture(tightened
                ? OfficePicture(file: "image1.png", data: greenLogo, description: "Paws & Claws logo in the new brand green")
                : OfficePicture(file: "image1.png", data: orangeLogo, description: "Paws & Claws logo"))]),
            paragraph("Paws & Claws Pet Insurance, 1 Park Row, Leeds LS1 5AB."),
            tightened ? paragraph("Chat with us in the app at any time, day or night.") : paragraph("Our phone lines are open 8am to 6pm, Monday to Friday."),
            .paragraph([.picture(OfficePicture(file: "image2.emf", data: signature, description: "Signature of the managing director"))]),
            paragraph("Priya Nair, Managing Director"),
        ]
        return blocks
    }

    private static func pitch(refreshed: Bool) -> [Pptx.Slide] {
        func title(_ text: String) -> Pptx.Shape { .placeholder("title", [.init(.text(text))]) }
        func bullets(_ items: [(level: Int, text: String)]) -> Pptx.Shape { .placeholder(nil, items.map { .init(.text($0.text), level: $0.level) }) }
        let poster = OfficePicture(file: "image2.png", data: orangeLogo, description: "The app's claim screen")

        var slides = [
            Pptx.Slide(id: 256, shapes: [
                .placeholder("ctrTitle", [.init(.text(refreshed ? "Paws & Claws Pet Insurance" : "Paws & Claws"))]),
                .placeholder("subTitle", [.init(.text("Pet insurance that pays in days"))]),
                .picture(refreshed
                    ? OfficePicture(file: "image1.png", data: greenLogo, description: "Paws & Claws logo in the new brand green")
                    : OfficePicture(file: "image1.png", data: orangeLogo, description: "Paws & Claws logo")),
            ]),
            Pptx.Slide(
                id: 257,
                shapes: [title("Why pet owners switch"), bullets(
                    [(0, refreshed ? "Most claims paid in three days" : "Claims paid in five days"), (0, "Cover for dogs, cats and rabbits"),
                     (1, "Exotic pets on request")] + (refreshed ? [(1, "Older pets up to age 12")] : []) + [(0, "No excess on the first claim")]
                )],
                notes: ["Lead with the claims speed: it's what the survey ranked first."]
            ),
            Pptx.Slide(
                id: 258,
                shapes: [title("Plans"), .table(firstRow: true, [
                    ["Plan", "Monthly", "Vet fees"], ["Basic", "£9", "£2,000"], ["Plus", refreshed ? "£16" : "£15", "£4,000"],
                    ["Premium", "£24", "£8,000"],
                ])],
                notes: ["Premium launched in March."]
            ),
            Pptx.Slide(id: 259, shapes: [title("How a claim works"), .textBox([
                .init(.text("Snap the vet's invoice"), bullet: .autoNumber), .init(.text("Send it in the app"), bullet: .autoNumber),
                .init(.text("Get paid in days"), bullet: .autoNumber),
            ])]),
            Pptx.Slide(id: 260, shapes: [title("Claims paid in 2024"), .chart("Chart")]),
            Pptx.Slide(id: 261, shapes: [title("Our claims process"), .diagram("Diagram")]),
            Pptx.Slide(id: 262, shapes: [
                title("See it in action"), .video("tour.mp4", url: "https://pawsandclaws.example/tour.mp4", poster: poster),
            ]),
            Pptx.Slide(
                id: 263,
                shapes: [title("What customers say"), .textBox([
                    .init(.text("“Paid before we got home from the vet.” Sam, Leeds")),
                    .init(.text("Read more reviews at "), .link("pawsandclaws.example/reviews", url: "https://pawsandclaws.example/reviews")),
                ])],
                notes: ["Ask Sam whether we can use the photo too."]
            ),
            Pptx.Slide(id: 264, shapes: [title("Our promise"), .placeholder(nil, [.init(
                .text("Fast", .bold), .text(", "), .text("fair", .italic), .text(" and "), .text("friendly", .underline), .text(", never "),
                .text("cheap", .strike), .text("."), bullet: .off
            )])]),
            Pptx.Slide(id: 265, shapes: [
                title("Who we cover"), .placeholder(nil, ["Dogs", "Cats", "Rabbits"].map { .init(.text($0), bullet: .character("•")) }),
            ]),
            Pptx.Slide(id: 266, shapes: [title("The team"), .textBox([
                .init(.text("Priya Nair, founder"), .lineBreak, .text("Leeds office")), .init(.text("Slide "), .slideNumber("11")),
            ])]),
            Pptx.Slide(id: 267, shapes: [title("Roadmap"), bullets([(0, "Dental add-on"), (0, "Multi-pet discount")])]),
            Pptx.Slide(id: 268, shapes: [title("Partners"), bullets([(0, "120 partner vets"), (0, "Direct billing at partner vets")])]),
            Pptx.Slide(
                id: 269, shapes: [title("Next steps"), bullets([(0, "Pilot with two vet chains"), (0, "Launch in Scotland")])],
                notes: [refreshed ? "Mention the Edinburgh and Glasgow pilots." : "Mention the Edinburgh pilot."]
            ),
            Pptx.Slide(id: 270, shapes: [title("Appendix: survey"), bullets([(0, "1,200 owners surveyed in January")])]),
            Pptx.Slide(id: 271, shapes: [title("Results"), bullets([(0, "Q2 claims paid: 1,840")])], hidden: refreshed),
        ]
        guard refreshed else { return slides }
        slides.swapAt(11, 12)
        slides.remove(at: 14)
        slides.append(Pptx.Slide(id: 272, shapes: [title("Thank you"), .textBox([.init(.text("hello@pawsandclaws.example"))])]))
        return slides
    }

    private static func textPage(_ heading: String, _ lines: [String], width: Double = 612, height: Double = 792) -> PDFWriter.Page {
        PDFWriter.Page(width: width, height: height, items: [.text(heading, x: 72, y: height - 92, size: 24)] + lines.enumerated().map { index, line in
            .text(line, x: 72, y: height - 132 - 20 * Double(index), size: 12)
        })
    }

    /// The brochure: six US Letter pages, the last turned landscape, and a dental cover page second once `updated`, with new prices and cover color.
    public static func brochurePDF(updated: Bool, title: String) -> Data {
        PDFWriter.document(brochure(updated: updated), title: title)
    }

    /// The claim form: two A4 pages, the second naming the claims office's address.
    public static func claimFormPDF(office: String) -> Data {
        PDFWriter.document(claimForm(office: office), title: "Claim form")
    }

    /// The flyer: one A5 page.
    public static let flyerPDF = PDFWriter.document([flyer], title: "Dental cover flyer")

    private static func brochure(updated: Bool) -> [PDFWriter.Page] {
        let cover = PDFWriter.Page(width: 612, height: 792, items: [
            .rectangle(x: 0, y: 612, width: 612, height: 180, rgb: updated ? 0x2A9D8F : 0xE67828),
            .logo(x: 72, y: 480, width: 96),
            .text("Paws & Claws", x: 72, y: 400, size: 40),
            .text("Pet insurance plans for 2024", x: 72, y: 360, size: 18),
        ])
        let rows = [
            ["Cover", "Basic", "Plus", "Premium"], ["Vet fees", "£2,000", "£4,000", "£8,000"], ["Dental", "No", "£500", "£750"],
            ["Third-party liability", "No", "£1m", "£2m"], ["Overseas travel", "No", "No", "30 days"],
        ]
        // landscape as shown: 792 points wide and 612 high
        let table = PDFWriter.Page(width: 612, height: 792, rotation: 90, items: [.text("Cover by plan", x: 72, y: 520, size: 24)]
            + rows.enumerated().flatMap { row, cells in
                let y = 460 - 40 * Double(row)
                return [PDFWriter.Item.rectangle(x: 72, y: y - 12, width: 648, height: 34, rgb: row == 0 ? 0xF6D8C2 : row % 2 == 0 ? 0xF3EDE4 : 0xFFFFFF)]
                    + cells.enumerated().map { .text($1, x: 84 + 162 * Double($0), y: y, size: 14) }
            })
        var pages = [
            cover,
            textPage("Why Paws & Claws", [
                "Most claims are paid within five days.", "We cover dogs, cats and rabbits.", "Our vets' helpline is open day and night.",
            ]),
            textPage("Our plans", [
                "Basic: accidents, up to £2,000 a year.", "Plus: accidents and illness, up to £4,000 a year.",
                "Premium: everything in Plus, up to £8,000 a year.",
            ]),
            textPage("Prices", ["Dogs from £18 a month.", "Cats from £\(updated ? 14 : 12) a month.", "Rabbits from £7.50 a month."]),
            textPage("How to claim", ["1. Pay your vet.", "2. Send us the invoice in the app.", "3. We pay you back, usually within five days."]),
            table,
        ]
        if updated {
            let dental = ["Dental accidents and gum disease are now covered.", "Add dental cover to any plan for £3 a month."]
            pages.insert(textPage("New: dental cover", dental), at: 1)
        }
        return pages
    }

    private static func claimForm(office: String) -> [PDFWriter.Page] {
        func field(_ label: String, _ index: Int) -> [PDFWriter.Item] {
            let y = 700 - 50 * Double(index)
            return [.text(label, x: 72, y: y, size: 12), .rectangle(x: 220, y: y - 8, width: 300, height: 26, rgb: 0xEEEEEE)]
        }
        let (width, height) = (595.0, 842.0)
        let details = PDFWriter.Page(width: width, height: height, items: [.text("Claim form", x: 72, y: 760, size: 24)]
            + ["Policy number", "Pet's name", "Date of treatment", "Vet practice", "Amount claimed"].enumerated().flatMap { field($1, $0) })
        let declaration = PDFWriter.Page(width: width, height: height, items: [
            .text("Declaration", x: 72, y: 760, size: 24), .text("I confirm the details on this form are true.", x: 72, y: 730, size: 12),
        ] + field("Signed", 1) + field("Date", 2) + [
            .text("Send this form to:", x: 72, y: 500, size: 12), .text("Paws & Claws Claims, \(office)", x: 72, y: 480, size: 12),
        ])
        return [details, declaration]
    }

    private static let flyer = PDFWriter.Page(width: 420, height: 595, items: [
        .rectangle(x: 0, y: 475, width: 420, height: 120, rgb: 0x2A9D8F),
        .logo(x: 36, y: 395, width: 64),
        .text("Dental cover is here", x: 36, y: 340, size: 24),
        .text("From £3 a month on any plan.", x: 36, y: 310, size: 14),
    ])

    // a Word 97 document's first bytes: the OLE compound file signature and the start of its header
    private static let wordDocument97 = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 16)
        + [0x3E, 0x00, 0x03, 0x00, 0xFE, 0xFF, 0x09, 0x00, 0x06, 0x00] + [UInt8](repeating: 0, count: 486))

    /// A PDF header, then a scan's bytes cut short: no objects, cross-reference table or trailer.
    public static let damagedPDF = Data("%PDF-1.4\n%".utf8) + Data([0xE2, 0xE3, 0xCF, 0xD3, 0x0A])
        + Data((0..<512).map { UInt8($0 * 37 % 251) }) + Data(repeating: 0, count: 64)

    // 16×16, a black paw on orange, then on green
    private static let orangeLogo = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAMUlEQVR42mN4VqFBEmIgUwMDGCCzMUUGuwbahxKmYzAdRpkGBiLAYNeAGUE4RUjVAADHpueRRytvWQAAAABJRU5ErkJggg==
        """)!
    private static let greenLogo = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAMUlEQVR42mPQmttPEmIgUwMDGCCzMUUGuwbahxKmYzAdRpkGBiLAYNeAGUE4RUjVAACSf8sRwhgLDwAAAABJRU5ErkJggg==
        """)!
    // an EMF of a header and an end record, which the web view can't show
    private static let signature = Data(base64Encoded: """
        AQAAAFgAAAAAAAAAAAAAAGMAAAAdAAAAAAAAAAAAAAA7CgAA/wIAACBFTUYAAAEAbAAAAAIAAAABAAAAAAAAAAAAAAAAAAAAgAcAADgEAAD8AQAAHgEAAA4AAAAUAAAAAAAAABAAAAAUAAAA
        """)!
}
