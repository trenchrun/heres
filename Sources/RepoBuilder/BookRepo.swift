import Foundation

/// The repo the `book` web fixtures are recorded from: a writer's short book, edited by its author and by Claude, with images, notes and uncommitted changes.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum BookRepo {
    private static let you = "Mira Okafor <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"

    /// Builds the history in a new temporary repo, on branch `main`, with uncommitted edits and an untracked image.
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
        try repo.write("chapters/01-arrival.md", """
            # Arrival

            The ferry came in under a low sky, and Ada stood at the rail with her one bag.

            The town was smaller than her mother had described it, a row of grey houses
            leaning toward the water as if they were listening for something.

            She had not been back in twenty years. The harbour master's hut was gone, and in its
            place stood a café with blue shutters and a chalkboard promising soup.

            She had brought three things, and she was *still* not sure about the last one:

            - a notebook with a green cover
            - her mother's letters, tied with string
            - a key she had never used

            A dog ran the length of the quay and back, barking at the gulls as if they owed it money.

            > The sea keeps what it is given, and returns it when it likes.

            She walked up the hill with the wind at her back, and did not look round.

            """)
        try repo.write("notes.txt", """
            Ada's mother left the island in 1998.
            She wrote every month until the letters stopped.

            The harbour has two piers: the old stone one
            and the ferry pier built in 1974.

            Remember: the key opens the boathouse,
            not the house.

            """)
        try repo.write("images/cover.png", bytes: try image(blueCover))
        try repo.write("images/sketch.jpg", bytes: try image(sketch))
        try repo.write("images/map.svg", map(marker: ##"<circle cx="44" cy="52" r="4" fill="#d22"/>"##))
        try repo.write("fonts/serif.woff2", bytes: font(step: 37))
        try repo.write("build.js", """
            const fs = require('fs');

            for (const file of fs.readdirSync('chapters')) {
              console.log(`Building ${file}`);
            }

            """)
        try repo.commit("Start the book", author: you)

        try tightenTheOpeningChapter(repo)
        try repo.write("chapters/02-the-harbour.md", chapterTwo)
        try repo.commit("Add chapter two" + claudeTrailer, author: you)

        try repo.write("images/cover.png", bytes: try image(redCover))
        try repo.write("images/map.svg", map(marker: ##"<circle cx="78" cy="40" r="4" fill="#1a6"/>"##))
        try repo.delete("images/sketch.jpg")
        try repo.commit("New cover and map", author: you)

        try reviseChapterTwo(repo)
        try repo.move("chapters/02-the-harbour.md", to: "chapters/02-harbour.md")
        try replace("Errands:", with: "Chores:", in: "chapters/02-harbour.md", of: repo)
        try repo.commit("Rename chapter two", author: you)

        try repo.write("appendix.md", "# Appendix\n\n" + (1...120).map { "\(entry($0))\n" }.joined(separator: "\n"))
        try repo.commit("Add the appendix" + claudeTrailer, author: you)
        try replace(entry(80), with: entry(80).replacingOccurrences(of: "on 1 May", with: "on 11 May"), in: "appendix.md", of: repo)
        try repo.commit("Fix a date in the appendix", author: you)

        try repo.write("build.js", """
            const fs = require('fs');

            const files = fs.readdirSync('chapters').filter((file) => file.endsWith('.md'));
            console.log(`Building ${files.length} chapters`);

            """)
        try repo.write("fonts/serif.woff2", bytes: font(step: 53))
        try repo.commit("Speed up the build script", author: you)

        try replace(
            "The ferry came in under a low sky, and Ada stood at the rail with her one bag.",
            with: "The ferry came in under a low, bruised sky, and Ada stood at the rail with her one bag and her mother's address.",
            in: "chapters/01-arrival.md", of: repo
        )
        try replace("until the letters stopped", with: "until the spring the letters stopped", in: "notes.txt", of: repo)
        try repo.write("images/harbour.png", bytes: try image(greenHarbour))
    }

    private static func tightenTheOpeningChapter(_ repo: RepoBuilder) throws {
        let chapter = "chapters/01-arrival.md"
        try replace("described it, a row of grey houses", with: "promised, a row of slate-grey houses", in: chapter, of: repo)
        try replace("""
            The harbour master's hut was gone, and in its
            place stood a café with blue shutters and a chalkboard promising soup.
            """, with: """
            The harbour master's hut
            was gone, and in its place stood a café with blue shutters and a
            chalkboard promising soup.
            """, in: chapter, of: repo)
        try replace("not sure about the last one", with: "not sure about the **last** one", in: chapter, of: repo)
        try replace("- a key she had never used", with: "- a brass key she had never once used", in: chapter, of: repo)
        try replace("A dog ran the length of the quay and back, barking at the gulls as if they owed it money.\n\n", with: "", in: chapter, of: repo)
        try replace("and did not look round.\n", with: """
            and did not look round.

            At the top, the house was waiting, its windows dark and its door unlocked.

            """, in: chapter, of: repo)
        try replace("built in 1974.", with: "rebuilt in 1981.", in: "notes.txt", of: repo)
        try replace("not the house.\n", with: "not the house.\n\nAsk the café owner about the lighthouse keeper\nand the winter of the storm.\n", in: "notes.txt", of: repo)
        try repo.commit("Tighten the opening chapter" + claudeTrailer, author: you)
    }

    private static func reviseChapterTwo(_ repo: RepoBuilder) throws {
        let chapter = "chapters/02-the-harbour.md"
        try replace("| Gull's Rest | 11:15 |", with: "| Gull's Rest | 11:45 |", in: chapter, of: repo)
        try replace("| Evening Ferry | 18:30 | Ferry pier |\n", with: "| Evening Ferry | 18:30 | Ferry pier |\n| Night Mail | 22:05 | North |\n", in: chapter, of: repo)
        try replace("- [ ] post the letter to Ruth", with: "- [x] post the letter to Ruth", in: chapter, of: repo)
        try replace("High: 05:12, 17:40", with: "High: 05:30, 17:58", in: chapter, of: repo)
        try replace("  - when it was last opened\n", with: "  - when it was last opened\n  - whether the roof still leaks\n", in: chapter, of: repo)
        try replace("Things to ask about:", with: "## Things to ask about", in: chapter, of: repo)
        try replace("The harbour woke before the town did.", with: "The harbour woke long before the town did.", in: chapter, of: repo)
        try replace("a song Ada half remembered", with: "a song Ada only half remembered", in: chapter, of: repo)
        try replace(
            "By evening the wind had dropped. Ada sat on the sea wall and read the first letter again.",
            with: "When the light went, Ada climbed onto the sea wall, unfolded the first letter, and found she already knew it by heart.",
            in: chapter, of: repo
        )
        try repo.commit("Revise chapter two" + claudeTrailer, author: you)
    }

    private static let chapterTwo = """
        ---
        title: The Harbour
        draft: 2
        ---

        # The Harbour

        The harbour woke before the town did. Boats knocked against the pier, and
        somewhere a radio was playing a song Ada half remembered.

        She found the timetable pinned inside the café window:

        | Ship | Arrives | Berth |
        | --- | --- | --- |
        | Morning Star | 06:40 | North |
        | Gull's Rest | 11:15 | Stone pier |
        | Evening Ferry | 18:30 | Ferry pier |

        ```text
        Tides, week 12
        High: 05:12, 17:40
        Low:  11:25, 23:51
        ```

        Things to ask about:

        - the boathouse
          - who has the other key
          - when it was last opened
        - the lighthouse

        Errands:

        - [ ] post the letter to Ruth
        - [ ] buy bread before noon
        - [x] find the café

        The [harbour office](https://example.com/harbour) keeps the old ledgers, and
        the [museum][museum] has photographs from before the new pier.

        ![Map of the harbour](../images/map.svg)

        ![Gull](https://example.com/gull.jpg)

        The café owner called the storm <span class="name">the Long Night</span>, and said nothing more.

        ---

        By evening the wind had dropped. Ada sat on the sea wall and read the first letter again.

        The second letter she kept for the morning.

        [museum]: https://example.com/museum

        """

    private static func entry(_ number: Int) -> String {
        let months = ["March", "April", "May", "June"], winds = ["north", "north-east", "east", "south", "west"]
        let events = ["two boats out", "the ferry late", "nets mended on the stone pier", "fog until noon", "a letter for Ada at the café"]
        return "Entry \(number): Logged on \((number * 7) % 28 + 1) \(months[min(number / 30, 3)]), wind from the \(winds[number % 5]), "
            + "\(events[number % 5])."
    }

    private static func map(marker: String) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="120" height="80" viewBox="0 0 120 80">
          <rect width="120" height="80" fill="#dbeef7"/>
          <path d="M0 50 C 20 40, 40 60, 60 48 S 100 30, 120 42 L 120 80 L 0 80 Z" fill="#c8b98a" stroke="#7a6a3a"/>
          \(marker)
        </svg>

        """
    }

    // a WOFF2 signature and NUL bytes, so git reads it as binary, then a pattern that depends on the step
    private static func font(step: Int) -> Data {
        Data([0x77, 0x4f, 0x46, 0x32, 0x00, 0x01, 0x00, 0x00] + (8..<200).map { UInt8(($0 * step + 11) % 256) })
    }

    private static func image(_ base64: String) throws -> Data {
        guard let data = Data(base64Encoded: base64) else {
            throw RepoBuilderError(arguments: ["write image"], exitCode: 1, output: "an image constant isn't valid base64")
        }
        return data
    }

    // 48×64, blue with a white stripe
    private static let blueCover = """
        iVBORw0KGgoAAAANSUhEUgAAADAAAABACAIAAADTQmMRAAAATElEQVR42u3UQREAMAgDQeRUDmLxRzXwo9PNnIB9JU7WqgIICAgICAgICAgICAgICGgE6mUD\
        AgL6D+SpgYCAgICAgICAgICAgICeBl1q8Mpx6JrLCgAAAABJRU5ErkJggg==
        """
    // 60×80, red with a transparent corner
    private static let redCover = """
        iVBORw0KGgoAAAANSUhEUgAAADwAAABQCAYAAABFyhZTAAAAcElEQVR42u3QQQ0AAAgDMeTgXwDWQAQvSJecgC4qs68VmwEDAwMDAwMDAwMDAwN/Aa/OAgYG\
        BgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgZ+0wDlA6hwaJJ7swAAAABJRU5ErkJggg==
        """
    // 40×30, green
    private static let greenHarbour = """
        iVBORw0KGgoAAAANSUhEUgAAACgAAAAeCAIAAADRv8uKAAAAK0lEQVR42u3NMQ0AAAgDsGlCBBLRiww4mvRvavpExGKxWCwWi8VisVj8N17ToPHd2TNYbgAA\
        AABJRU5ErkJggg==
        """
    // 32×32, a checkerboard of two browns
    private static let sketch = """
        /9j/4AAQSkZJRgABAQAASABIAAD/wAARCAAgACADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQA\
        AAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4\
        eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEB\
        AQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygp\
        KjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX\
        2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9sAQwAEBAQEBAQGBAQGCQYGBgkMCQkJCQwPDAwMDAwPEg8PDw8PDxISEhISEhISFRUVFRUVGRkZGRkcHBwcHBwcHBwc\
        /9sAQwEEBQUHBwcMBwcMHRQQFB0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0d/90ABAAC/9oADAMBAAIRAxEAPwD6\
        6r4jor7crxzuCviOivtygD//0PrqviOivtyvHO4K+I6K+3KAP//Z
        """

    private static func text(of path: String, in repo: RepoBuilder) throws -> String {
        try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
    }

    private static func replace(_ old: String, with new: String, in path: String, of repo: RepoBuilder) throws {
        let current = try text(of: path, in: repo)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try repo.write(path, current.replacingOccurrences(of: old, with: new))
    }
}
