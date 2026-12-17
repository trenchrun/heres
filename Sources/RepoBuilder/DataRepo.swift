import Foundation
import GitCore

/// The repo the `data` web fixtures are recorded from: a pet insurance team's data folder, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum DataRepo {
    private static let you = "Priya Nair <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit, so the worktree overview's last activity is the same on every run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)

    /// Builds the history in a new temporary repo, on branch `main`, with uncommitted edits and an untracked CSV.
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
        var claims = firstClaims
        try repo.write("data/claims.csv", csv(claims, regions: false))
        try repo.write("site/prices.json", prices)
        try repo.write(".vscode/settings.json", editorSettings)
        try repo.write("config/site.yaml", site)
        try repo.write("reports/budget.xlsx", bytes: try Zip.archive(Workbook.parts(budgetV1)))
        try repo.write("analysis/claims.ipynb", notebook(rerun: false))
        try repo.commit("Start the data folder", author: you)

        try edit(&claims, "C-1004") { $0.amount = "321.75" }
        try edit(&claims, "C-1019") { $0.amount = "807.00" }
        claims.removeAll { $0.id == "C-1026" }
        let fig = try position(of: "C-1028", in: claims) + 1
        claims.insert(contentsOf: [
            Claim("C-1031", "Benny", "Dog", "East", "410.00", "2024-02-21", "Paid"),
            Claim("C-1032", "Kiwi", "Cat", "West", "95.00", "2024-02-22", "Pending"),
        ], at: fig)
        try repo.write("data/claims.csv", csv(claims, regions: false))
        try repo.commit("Fix two claim amounts" + claudeTrailer, author: you)

        try edit(&claims, "C-1008") { $0.status = "Paid" }
        try repo.write("data/claims.csv", csv(claims, regions: true))
        try repo.commit("Add a region column", author: you)

        try replace("\"cats\": 12,", with: "\"cats\": 14,", in: "site/prices.json", of: repo)
        try replace("\"brand\": \"#ff6600\"", with: "\"brand\": \"#00aa66\"", in: "site/prices.json", of: repo)
        try replace("""
                  "monthly": 15
                }
              ],
              "launchDiscount": 0.1
            }
            """, with: """
                  "monthly": 15
                },
                {
                  "id": "premium",
                  "name": "Premium",
                  "monthly": 24
                }
              ]
            }
            """, in: "site/prices.json", of: repo)
        try repo.commit("Raise cat prices and add Premium" + claudeTrailer, author: you)

        try repo.write("reports/budget.xlsx", bytes: try Zip.archive(Workbook.parts(budgetV2)))
        try repo.commit("Update the budget" + claudeTrailer, author: you)

        try replace("title: Paws & Claws Insurance", with: "title: Paws & Claws Pet Insurance", in: "config/site.yaml", of: repo)
        try replace("- name: Prices", with: "- name: Plans and prices", in: "config/site.yaml", of: repo)
        try replace("with claims paid in days.", with: "with most claims paid within three days.", in: "config/site.yaml", of: repo)
        try replace("layout: page", with: "layout: article", in: "config/site.yaml", of: repo)
        try replace("\"editor.tabSize\": 2,", with: "\"editor.tabSize\": 4,", in: ".vscode/settings.json", of: repo)
        try replace("// Two spaces, as the notebooks use", with: "// Four spaces, as the analysis scripts use", in: ".vscode/settings.json", of: repo)
        try replace("\"files.trimTrailingWhitespace\": true\n", with: "\"files.trimTrailingWhitespace\": true,\n", in: ".vscode/settings.json", of: repo)
        try repo.commit("Retitle the site and tidy settings", author: you)

        try repo.write("analysis/claims.ipynb", notebook(rerun: true))
        try repo.commit("Rerun the claims analysis" + claudeTrailer, author: you)

        try repo.write("data/breeds.tsv", breeds)
        try repo.write("deploy/app.yaml", deploy)
        try repo.commit("Add breeds and a deploy file", author: you)

        try replace("Siamse\t", with: "Siamese\t", in: "data/breeds.tsv", of: repo)
        try replace("replicas: 2", with: "replicas: 3", in: "deploy/app.yaml", of: repo)
        try repo.commit("Fix a breed and scale the deploy" + claudeTrailer, author: you)

        try edit(&claims, "C-1025") { $0.status = "Paid" }
        try repo.write("data/claims.csv", csv(claims, regions: true))
        try replace("\"dogs\": 18,", with: "\"dogs\": 19,", in: "site/prices.json", of: repo)
        try repo.write("data/new-signups.csv", """
            Pet,Species,Plan,Started
            Poppy,Dog,Basic,2024-03-02
            Mango,Cat,Premium,2024-03-04
            Thistle,Rabbit,Plus,2024-03-05

            """)
        for path in ["data/claims.csv", "site/prices.json", "data/new-signups.csv"] { try repo.touch(path, at: changedAt) }
    }

    private struct Claim {
        var id, pet, species, region, amount, date, status: String

        init(_ id: String, _ pet: String, _ species: String, _ region: String, _ amount: String, _ date: String, _ status: String) {
            (self.id, self.pet, self.species, self.region, self.amount, self.date, self.status) = (id, pet, species, region, amount, date, status)
        }
    }

    private static let firstClaims = [
        Claim("C-1001", "Biscuit", "Dog", "North", "240.00", "2024-01-03", "Paid"),
        Claim("C-1002", "Miso", "Cat", "South", "85.50", "2024-01-04", "Paid"),
        Claim("C-1003", "Pepper", "Dog", "East", "1120.00", "2024-01-06", "Paid"),
        Claim("C-1004", "Luna", "Cat", "West", "312.75", "2024-01-09", "Pending"),
        Claim("C-1005", "Bean, the second", "Rabbit", "North", "64.00", "2024-01-11", "Paid"),
        Claim("C-1006", "Otis", "Dog", "South", "450.00", "2024-01-12", "Denied"),
        Claim("C-1007", "Nori", "Cat", "East", "129.99", "2024-01-15", "Paid"),
        Claim("C-1008", "Maple", "Dog", "West", "2380.00", "2024-01-17", "Pending"),
        Claim("C-1009", "Ziggy", "Cat", "North", "98.00", "2024-01-18", "Paid"),
        Claim("C-1010", "Clover", "Rabbit", "South", "175.25", "2024-01-20", "Paid"),
        Claim("C-1011", "Rufus", "Dog", "East", "610.00", "2024-01-22", "Paid"),
        Claim("C-1012", "Hazel", "Dog", "West", "780.00", "2024-01-24", "Pending\nawaiting vet notes"),
        Claim("C-1013", "Tofu", "Cat", "North", "56.40", "2024-01-25", "Paid"),
        Claim("C-1014", "Bruno", "Dog", "South", "1340.00", "2024-01-27", "Denied"),
        Claim("C-1015", "Willow", "Cat", "East", "220.00", "2024-01-29", "Paid"),
        Claim("C-1016", "Pip", "Rabbit", "West", "47.80", "2024-01-30", "Paid"),
        Claim("C-1017", "Scout", "Dog", "North", "395.00", "2024-02-01", "Paid"),
        Claim("C-1018", "Mochi", "Cat", "South", "142.60", "2024-02-03", "Pending"),
        Claim("C-1019", "Jasper", "Dog", "East", "870.00", "2024-02-05", "Paid"),
        Claim("C-1020", "Poppy", "Cat", "West", "199.99", "2024-02-06", "Paid"),
        Claim("C-1021", "Archie", "Dog", "North", "515.00", "2024-02-08", "Paid"),
        Claim("C-1022", "Juniper", "Rabbit", "South", "88.00", "2024-02-10", "Denied"),
        Claim("C-1023", "Teddy", "Dog", "East", "1675.50", "2024-02-12", "Paid"),
        Claim("C-1024", "Olive", "Cat", "West", "310.00", "2024-02-13", "Paid"),
        Claim("C-1025", "Murphy", "Dog", "North", "725.00", "2024-02-15", "Pending"),
        Claim("C-1026", "Saffron", "Cat", "South", "64.90", "2024-02-17", "Paid"),
        Claim("C-1027", "Ollie", "Dog", "East", "455.00", "2024-02-19", "Paid"),
        Claim("C-1028", "Fig", "Rabbit", "West", "132.00", "2024-02-21", "Paid"),
        Claim("C-1029", "Rocco", "Dog", "North", "990.00", "2024-02-23", "Pending"),
        Claim("C-1030", "Sesame", "Cat", "South", "178.35", "2024-02-26", "Paid"),
    ]

    private static func csv(_ claims: [Claim], regions: Bool) -> String {
        func field(_ text: String) -> String {
            text.contains(where: { ",\"\n".contains($0) }) ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
        }
        let header = ["Claim", "Pet", "Species"] + (regions ? ["Region"] : []) + ["Amount", "Date", "Status"]
        let records = claims.map { [$0.id, $0.pet, $0.species] + (regions ? [$0.region] : []) + [$0.amount, $0.date, $0.status] }
        return ([header] + records).map { $0.map(field).joined(separator: ",") + "\n" }.joined()
    }

    private static func position(of id: String, in claims: [Claim]) throws -> Int {
        guard let index = claims.firstIndex(where: { $0.id == id }) else {
            throw RepoBuilderError(arguments: ["edit", "data/claims.csv"], exitCode: 1, output: "no claim \(id)")
        }
        return index
    }

    private static func edit(_ claims: inout [Claim], _ id: String, _ change: (inout Claim) -> Void) throws {
        change(&claims[try position(of: id, in: claims)])
    }

    private static let breeds = """
        Breed\tSpecies\tSize\tLifespan
        Labrador Retriever\tDog\tLarge\t10–12
        Border Collie\tDog\tMedium\t12–15
        French Bulldog\tDog\tSmall\t10–12
        Dachshund\tDog\tSmall\t12–16
        Maine Coon\tCat\tLarge\t13–14
        Siamse\tCat\tMedium\t15–20
        British Shorthair\tCat\tMedium\t12–17
        Holland Lop\tRabbit\tSmall\t7–12

        """

    private static let prices = """
        {
          "currency": "EUR",
          "prices": {
            "cats": 12,
            "dogs": 18,
            "rabbits": 7.5
          },
          "colors": {
            "brand": "#ff6600",
            "accent": "rgb(42, 157, 143)"
          },
          "plans": [
            {
              "id": "basic",
              "name": "Basic",
              "monthly": 9
            },
            {
              "id": "plus",
              "name": "Plus",
              "monthly": 15
            }
          ],
          "launchDiscount": 0.1
        }

        """

    private static let editorSettings = """
        {
          // Two spaces, as the notebooks use
          "editor.tabSize": 2,
          "editor.formatOnSave": true,
          /* Generated files the team never
             edits by hand */
          "files.exclude": {
            "**/.ipynb_checkpoints": true,
            "**/__pycache__": true
          },
          "files.trimTrailingWhitespace": true
        }

        """

    private static let site = #"""
        # Settings for the public site
        title: Paws & Claws Insurance
        language: en
        tagline: "Cover for every \"good boy\" and \"good girl\""
        description: >
          Simple pet insurance for cats, dogs and rabbits,
          with claims paid in days.
        tags: [pets, insurance]
        nav:
          - name: Home
            url: /
          - name: Prices
            url: /prices
          - name: Claims
            url: /claims
        defaults: &defaults
          layout: page
          sidebar: false
        blog:
          <<: *defaults
          sidebar: true
        help:
          <<: *defaults
          title: Help centre

        """#

    private static let deploy = """
        apiVersion: v1
        kind: Service
        metadata:
          name: claims-api
        spec:
          ports:
            - port: 80
        ---
        apiVersion: apps/v1
        kind: Deployment
        metadata:
          name: claims-api
        spec:
          replicas: 2

        """

    private static let budgetItems: [(String, String)] = [
        ("Vet partners", "42000"), ("Claims reserve", "118000"), ("Customer support", "36500"), ("Marketing", "24000"),
        ("Website & app", "9800"), ("Office", "15600"), ("Licences", "7200"), ("Software", "11250.5"), ("Training", "4300"), ("Travel", "6100"),
    ]

    private static let budgetV1 = [
        Workbook.Sheet(name: "Budget", id: 1, rows: [[.text("Item"), .text("Amount")]] + budgetItems.map { [.text($0.0), .number($0.1)] } + [
            [.text("Review date"), .date("45306")],
            [.text("Growth target"), .percent("0.08")],
            [.text("Total"), .formula("SUM(B2:B11)", value: "274750.5")],
            [.text("Largest line"), .formula("MAX(B2:B11)", value: "118000")],
        ]),
        Workbook.Sheet(name: "Notes", id: 2, rows: [[.text("Amounts are in euros.")], [.text("Review with finance each quarter.")]]),
    ]

    private static let budgetV2 = [
        Workbook.Sheet(
            name: "Budget", id: 1,
            rows: [[.text("Item"), .text("Amount")]] + budgetItems.map { [.text($0.0), .number($0.0 == "Marketing" ? "26500" : $0.1)] } + [
                [.text("Pet food samples"), .number("3200")],
                [.text("Review date"), .date("45397")],
                [.text("Growth target"), .percent("0.1")],
                [.text("Total"), .formula("SUM(B2:B12)", value: "280450.5")],
                [.text("Largest line"), .formula("MAX(B2:B12)", value: "118000")],
            ]
        ),
        Workbook.Sheet(name: "Assumptions", id: 2, rows: [[.text("Amounts are in euros.")], [.text("Review with finance each quarter.")]]),
        Workbook.Sheet(name: "Q3", id: 3, rows: [
            [.text("Month"), .text("Claims"), .text("Paid")],
            [.text("July"), .number("41"), .number("38")],
            [.text("August"), .number("37"), .number("35")],
            [.text("September"), .number("44"), .number("40")],
        ]),
    ]

    private static func notebook(rerun: Bool) -> String {
        func lines(_ text: String) -> JSONValue {
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) + "\n" }
            lines[lines.count - 1].removeLast()
            if lines.last == "" { lines.removeLast() }
            return .array(lines.map(JSONValue.string))
        }
        func markdown(_ id: String, _ source: String, attachments: [String: JSONValue]? = nil) -> JSONValue {
            var cell: [String: JSONValue] = ["cell_type": .string("markdown"), "id": .string(id), "metadata": .object([:]), "source": lines(source)]
            if let attachments { cell["attachments"] = .object(attachments) }
            return .object(cell)
        }
        func code(_ id: String, _ count: Int, _ source: String, _ outputs: [JSONValue]) -> JSONValue {
            .object([
                "cell_type": .string("code"), "execution_count": .number(Double(count)), "id": .string(id), "metadata": .object([:]),
                "outputs": .array(outputs), "source": lines(source),
            ])
        }
        func stream(_ text: String) -> JSONValue {
            .object(["name": .string("stdout"), "output_type": .string("stream"), "text": lines(text)])
        }
        func result(_ count: Int, _ data: [String: JSONValue]) -> JSONValue {
            .object(["data": .object(data), "execution_count": .number(Double(count)), "metadata": .object([:]), "output_type": .string("execute_result")])
        }
        let counts = rerun ? (load: 1, totals: 2, regions: 3, chart: 4, vets: 5) : (load: 3, totals: 4, regions: 0, chart: 6, vets: 7)
        let red = "\u{1b}[0;31m", green = "\u{1b}[0;32m", reset = "\u{1b}[0m"
        let chart = rerun
            ? "colors = [\"#3465a4\", \"#e67828\", \"#3ca05a\"]\nax = claims.groupby(\"Species\")[\"Amount\"].sum().plot.bar(color=colors)\n"
                + "ax.set_ylabel(\"Amount (EUR)\")"
            : "ax = claims.groupby(\"Species\")[\"Amount\"].sum().plot.bar()\nax.set_ylabel(\"Amount (EUR)\")"

        var cells = [
            markdown("title", "# Claims analysis\n\nClaim amounts from `data/claims.csv`, by species" + (rerun ? " and region." : ".")),
            code(
                "load", counts.load, "import pandas as pd\n\nclaims = pd.read_csv(\"../data/claims.csv\")\nprint(len(claims), \"claims\")",
                [stream(rerun ? "31 claims\n" : "30 claims\n")]
            ),
            code("totals", counts.totals, "claims.groupby(\"Species\")[\"Amount\"].sum()", [result(counts.totals, [
                "text/html": lines(
                    "<div>\n<table border=\"1\" class=\"dataframe\">\n  <thead>\n    <tr><th>Species</th><th>Amount</th></tr>\n  </thead>\n"
                        + "  <tbody>\n    <tr><td>Cat</td><td>1922.88</td></tr>\n    <tr><td>Dog</td><td>12255.50</td></tr>\n"
                        + "    <tr><td>Rabbit</td><td>507.05</td></tr>\n  </tbody>\n</table>\n</div>"
                ),
                "text/plain": lines("Species\nCat        1922.88\nDog       12255.50\nRabbit      507.05\nName: Amount, dtype: float64"),
            ])]),
        ]
        if rerun {
            cells.append(code("regions", counts.regions, "claims.groupby(\"Region\")[\"Amount\"].sum()", [result(counts.regions, [
                "text/plain": lines("Region\nEast     4813.49\nNorth    3497.40\nSouth    2302.85\nWest     4426.54\nName: Amount, dtype: float64"),
            ])]))
        }
        cells += [
            code("chart", counts.chart, chart, [.object([
                "data": .object([
                    "image/png": .string((rerun ? chartV2 : chartV1) + "\n"), "text/plain": lines("<Figure size 640x400 with 1 Axes>"),
                ]),
                "metadata": .object([:]), "output_type": .string("display_data"),
            ])]),
            markdown(
                "logo", "![Paw](attachment:paw.png)\n\nCharts use the team's colors.",
                attachments: ["paw.png": .object(["image/png": .string(paw)])]
            ),
        ]
        if !rerun { cells.append(markdown("next-steps", "## Next steps\n\n- split the totals by region once the column lands")) }
        cells.append(code("vets", counts.vets, "claims[\"Vet\"].value_counts()", [.object([
            "ename": .string("KeyError"), "evalue": .string("'Vet'"), "output_type": .string("error"),
            "traceback": .array([
                .string(red + String(repeating: "-", count: 75) + reset),
                .string(red + "KeyError" + reset + String(repeating: " ", count: 34) + "Traceback (most recent call last)"),
                .string("Cell " + green + "In[\(counts.vets)], line 1" + reset + "\n" + green + "----> 1" + reset + " claims[\"Vet\"].value_counts()\n"),
                .string(red + "KeyError" + reset + ": 'Vet'"),
            ]),
        ])]))

        let notebook = JSONValue.object([
            "cells": .array(cells),
            "metadata": .object([
                "kernelspec": .object(["display_name": .string("Python 3"), "language": .string("python"), "name": .string("python3")]),
                "language_info": .object(["name": .string("python"), "version": .string(rerun ? "3.12.4" : "3.12.2")]),
            ]),
            "nbformat": .number(4), "nbformat_minor": .number(5),
        ])
        return nbformatJSON(notebook) + "\n"
    }

    // as nbformat writes a notebook: sorted keys, one space of indentation per level, non-ASCII text as is
    private static func nbformatJSON(_ value: JSONValue, depth: Int = 0) -> String {
        let inner = String(repeating: " ", count: depth + 1), outer = String(repeating: " ", count: depth)
        func block(_ open: String, _ items: [String], _ close: String) -> String {
            items.isEmpty ? open + close : open + "\n" + items.map { inner + $0 }.joined(separator: ",\n") + "\n" + outer + close
        }
        switch value {
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .number(let value): return value == value.rounded() ? String(Int(value)) : String(value)
        case .string(let text): return quoted(text)
        case .array(let items): return block("[", items.map { nbformatJSON($0, depth: depth + 1) }, "]")
        case .object(let object):
            return block("{", object.sorted { $0.key < $1.key }.map { quoted($0.key) + ": " + nbformatJSON($0.value, depth: depth + 1) }, "}")
        }
    }

    private static func quoted(_ text: String) -> String {
        "\"" + text.unicodeScalars.map { scalar -> String in
            switch scalar {
            case "\"": "\\\""
            case "\\": "\\\\"
            case "\n": "\\n"
            case "\r": "\\r"
            case "\t": "\\t"
            case _ where scalar.value < 0x20: String(format: "\\u%04x", scalar.value)
            default: String(scalar)
            }
        }.joined() + "\""
    }

    // 64×40 bar charts of three species, blue, then blue, orange and green
    private static let chartV1 = """
        iVBORw0KGgoAAAANSUhEUgAAAEAAAAAoCAIAAADBrGu+AAAATklEQVR42u3ZQQ0AIAwEwYpCCCZwhk+QwIekbTKbMzDvi9O8AAAAAKgJGGs/BwAAAAAAkM0GAAAAAAAAAAAA\
        yGMDAAAAAHwCzFY5OMp0Ac58gHcQxom7AAAAAElFTkSuQmCC
        """
    private static let chartV2 = """
        iVBORw0KGgoAAAANSUhEUgAAAEAAAAAoCAIAAADBrGu+AAAAXElEQVR42u3ZMRmAIBSFUeIYwJEQzu52IA4D2aihEd7AAnL+7xY4803v4iUAgKkAvRzhAAAA\
        ALYAnE8LBwAAAAAAAAAAAAAAMArI9Q4HAAAAAADwc8C1VC6mafoAPxkxGwtfyesAAAAASUVORK5CYII=
        """
    // 16×16, an orange paw print
    private static let paw = """
        iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAATklEQVR42mP4TyJgwCXxrEKDBA1A1RBEQANEBVw1XA+yTgaspuJiIzTgMhVTnAGXu5EZWGwg\
        xw9Y3YYZVpRpwKoaTQ+dnYQrTmiQ+PAAAPvHfDcA6KBTAAAAAElFTkSuQmCC
        """

    private static func replace(_ old: String, with new: String, in path: String, of repo: RepoBuilder) throws {
        let current = try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try repo.write(path, current.replacingOccurrences(of: old, with: new))
    }
}

private enum Workbook {
    enum Cell {
        case text(String), number(String), date(String), percent(String), formula(String, value: String)
    }

    struct Sheet {
        let name: String, id: Int, rows: [[Cell]]
    }

    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let packageRelationships = "http://schemas.openxmlformats.org/package/2006/relationships"
    private static let contentTypes = "application/vnd.openxmlformats-officedocument.spreadsheetml"
    private static let declaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"
    // cellXfs' indexes: General, a custom date format, and the built-in percent format 10 (0.00%)
    private static let dateStyle = 1, percentStyle = 2

    static func parts(_ sheets: [Sheet]) -> [(name: String, data: Data)] {
        var strings: [String] = []
        func shared(_ text: String) -> Int {
            if let index = strings.firstIndex(of: text) { return index }
            strings.append(text)
            return strings.count - 1
        }
        let worksheets = sheets.map { sheet in
            let rows = sheet.rows.enumerated().map { row, cells in
                "<row r=\"\(row + 1)\">" + cells.enumerated().map { column, cell in
                    let reference = "\(columnName(column))\(row + 1)"
                    switch cell {
                    case .text(let text): return "<c r=\"\(reference)\" t=\"s\"><v>\(shared(text))</v></c>"
                    case .number(let value): return "<c r=\"\(reference)\"><v>\(value)</v></c>"
                    case .date(let value): return "<c r=\"\(reference)\" s=\"\(dateStyle)\"><v>\(value)</v></c>"
                    case .percent(let value): return "<c r=\"\(reference)\" s=\"\(percentStyle)\"><v>\(value)</v></c>"
                    case .formula(let formula, let value): return "<c r=\"\(reference)\"><f>\(escaped(formula))</f><v>\(value)</v></c>"
                    }
                }.joined() + "</row>"
            }
            let width = sheet.rows.map(\.count).max() ?? 1
            return declaration + "<worksheet xmlns=\"\(main)\" xmlns:r=\"\(relationships)\"><dimension ref=\"A1:\(columnName(width - 1))\(sheet.rows.count)\"/>"
                + "<sheetData>" + rows.joined() + "</sheetData></worksheet>"
        }
        let count = sheets.reduce(0) { total, sheet in
            total + sheet.rows.joined().filter { if case .text = $0 { true } else { false } }.count
        }

        let types = declaration + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + "<Override PartName=\"/xl/workbook.xml\" ContentType=\"\(contentTypes).sheet.main+xml\"/>"
            + sheets.indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0 + 1).xml\" ContentType=\"\(contentTypes).worksheet+xml\"/>" }.joined()
            + "<Override PartName=\"/xl/styles.xml\" ContentType=\"\(contentTypes).styles+xml\"/>"
            + "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"\(contentTypes).sharedStrings+xml\"/></Types>"
        let rootRelationships = declaration + "<Relationships xmlns=\"\(packageRelationships)\">"
            + "<Relationship Id=\"rId1\" Type=\"\(relationships)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"
        let workbook = declaration + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(relationships)\"><workbookPr/><sheets>"
            + sheets.enumerated().map { "<sheet name=\"\(escaped($1.name))\" sheetId=\"\($1.id)\" r:id=\"rId\($0 + 1)\"/>" }.joined()
            + "</sheets></workbook>"
        let workbookRelationships = declaration + "<Relationships xmlns=\"\(packageRelationships)\">"
            + sheets.indices.map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"\(relationships)/worksheet\" Target=\"worksheets/sheet\($0 + 1).xml\"/>" }.joined()
            + "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(relationships)/styles\" Target=\"styles.xml\"/>"
            + "<Relationship Id=\"rId\(sheets.count + 2)\" Type=\"\(relationships)/sharedStrings\" Target=\"sharedStrings.xml\"/></Relationships>"
        let sharedStrings = declaration + "<sst xmlns=\"\(main)\" count=\"\(count)\" uniqueCount=\"\(strings.count)\">"
            + strings.map { "<si><t>\(escaped($0))</t></si>" }.joined() + "</sst>"
        let format = " fontId=\"0\" fillId=\"0\" borderId=\"0\""
        let styles = declaration + "<styleSheet xmlns=\"\(main)\">"
            + "<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"d mmm yyyy\"/></numFmts>"
            + "<fonts count=\"1\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>"
            + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
            + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
            + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\"\(format)/></cellStyleXfs>"
            + "<cellXfs count=\"3\"><xf numFmtId=\"0\"\(format) xfId=\"0\"/><xf numFmtId=\"164\"\(format) xfId=\"0\" applyNumberFormat=\"1\"/>"
            + "<xf numFmtId=\"10\"\(format) xfId=\"0\" applyNumberFormat=\"1\"/></cellXfs></styleSheet>"

        return [
            ("[Content_Types].xml", types), ("_rels/.rels", rootRelationships), ("xl/workbook.xml", workbook),
            ("xl/_rels/workbook.xml.rels", workbookRelationships), ("xl/sharedStrings.xml", sharedStrings), ("xl/styles.xml", styles),
        ].map { (name: $0.0, data: Data($0.1.utf8)) } + worksheets.enumerated().map { (name: "xl/worksheets/sheet\($0 + 1).xml", data: Data($1.utf8)) }
    }

    private static func columnName(_ index: Int) -> String {
        let letter = String(UnicodeScalar(UInt8(65 + index % 26)))
        return index < 26 ? letter : columnName(index / 26 - 1) + letter
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
