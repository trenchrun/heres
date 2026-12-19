# Shown text — plan summary

## Goal

For software that isn't a website, Product mode shows what someone who doesn't program can judge: the text the software shows. A code file's section shows the texts its string literals hold, as prose with their words' changes marked. A translation file's section shows its texts beside their keys. The code itself is one click away. The user comments on that text, or asks the agent to undo or keep a change, as in rendered Markdown, and the version's summary counts the code files changed.

This is step 6.1, `shown-text`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order), the first part of `software-views`. 6.2 `version-notes` brings the agent's screenshots and examples kept with versions. 6.3 `dropped-screenshots` brings screenshots the user drops onto comments. It builds on:

- [`rendered-changes`](../rendered-changes/summary.md): the prose model and view, the one scroll, the view chooser;
- [`rendered-comments`](../rendered-comments/summary.md): prose comments, Undo this and Keep this, screenshots, newer versions;
- [`data-renderers`](../data-renderers/summary.md): the JSON reader;
- [`document-renderers`](../document-renderers/summary.md): the XML reader;
- [`modes`](../modes/summary.md): the catalog and `modes.json`.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Two tools** join the File views region, after Slides view. Like every file view, they're on in Product mode and off in Engineering mode.

  | Tool | Files | Kind |
  |---|---|---|
  | Shown text `shownText` | JavaScript (`.js`, `.mjs`, `.cjs`, `.jsx`), TypeScript (`.ts`, `.mts`, `.cts`, `.tsx`), Python (`.py`), Swift (`.swift`), Kotlin (`.kt`, `.kts`) | `code` |
  | Translations view `translationsView` | Apple strings files (`.strings`), String Catalogs (`.xcstrings`), and Android's `strings.xml` in a `values` or `values-<qualifiers>` folder inside a `res` folder | `translations` |

  - Settings describes them: "Code files as the text people see in them, such as messages, labels and buttons, with changes marked." and "Translation files as their texts beside their keys, with changes marked."
  - **The chooser** offers Diff and Text for both kinds. In plain words, that's Code and Text for code files, as for SVG files, and Lines and Text for translation files. Its titles are "Code files show this way in {mode} mode." and "Translation files show this way in {mode} mode."
  - A file git reads as binary isn't offered either view, as for text files today. A UTF-16 `.strings` file is one.
- **The Shown text view** shows the texts found by [the rules under Approach](#approach):
  - **What each text shows:**
    - its words as they read, with escapes decoded;
    - each interpolation as its expression, in code style, such as `name` in "Hi `name`!";
    - each printf-style specifier, such as `%@` or `%1$s`, in code style.
  - **Texts sharing a line** show as one block, one text per line.
  - **Changes** show as rendered prose shows a document's:
    - in a changed text, deleted words struck through and inserted words marked;
    - added and removed texts marked;
    - runs of unchanged texts more than two from a change folded into "N unchanged texts".

    A text whose code changed around it, but not its words, is unchanged.
  - **The code line** at the top counts the file's added and removed lines, as the files pane does, with a button: Show the code (Show the diff in git terms). The button chooses the chooser's Diff option, so the mode shows code files as their line diff, as choosing Diff in the header does.
  - **Empty states:**
    - A file without shown text on either side says "No text people see in this file."
    - A file whose texts didn't change says "The text people see didn't change.", without listing them.

    Both keep the code line. Git terms say "No shown text in this file." and "No shown text changed."
  - **Too long:** a whole-file diff over 1 MiB shows its line diff with the line saying it's too long, as documents do.
- **The Translations view** shows a table of the file's texts, one row per text. Each row holds:
  - its key;
  - in a String Catalog, its language and variation, such as "de · one";
  - the text, as the Shown text view shows one.

  Its other states:
  - **Changes** show as a rendered Markdown table's do: words marked in changed cells, added and removed rows marked, unchanged rows folded into "N unchanged texts".
  - **Empty states:** a file without texts says "No texts in this file.", and one whose texts didn't change says "No text changed.", without listing them, in both vocabularies.
  - **Unreadable:** a file that can't be read shows its line diff, with a line naming the version, the reason and the line, as the Settings view does.
  - **Too long:** a whole-file diff over 4 MiB shows its line diff with the too-long line, as tables do.
- **Comments.** In either mode with Reviews on, in the diff pane and in each section of the one scroll, these views take the comments rendered prose takes:

  | The user marks | The comment holds |
  |---|---|
  | text | `quote`, `side`, and the `lines` and `diffLines` of the texts or rows holding it |
  | Undo this or Keep this on a change | the text "Undo this change." or "Keep this change.", and the change's `quote`, `side`, `lines` and `diffLines` |

  - Screenshots, cards in the margin, highlights and newer versions work as in rendered prose.
  - **Notes, and comments without a quote,** sit under the text or row whose lines hold their last line. When no text holds it, they go to the top with their lines' label. Rendered prose puts them under the nearest block before; that rule would put a note on code under an unrelated text.
- **The version's summary** gains two groups:
  - translation files, named as settings files are: "Localizable.strings and 2 other translation files changed";
  - code files, counted as images are: "3 code files changed".

  The order is documents, presentations, tables, notebooks, settings files, translation files, images, code files, then other files.
- **The agent's explanation.** The roadmap's Code row lists it. It already shows on the version's card and in the commit pane, from the commit body that Task commits ask for. No change.
- **Agents.** `rendered.md` says how to find a quote from code or a translation file. No new comment field, request or command.
- **Mock mode.**
  - **A new set, `app`,** shown with `?mock=app&mode=product`. It's a pet insurance app's iOS, Android, web and server code and translation files, edited by its owner and by Claude. It has uncommitted changes, a new file and a note set.
  - **The book set** also records `build.js`'s whole-file patches.
- **Docs:**
  - `docs/settings.md`: the two tools, the chooser's list, and code files in What changed;
  - `docs/development.md`: the `app` set;
  - README: shown text in Product mode;
  - `docs/modes-roadmap.md`: translation files' view in Software that isn't a website.

## Out of scope

- **Other languages:**
  - Java, Objective-C, Dart, C#, Go, Ruby, PHP and Rust;
  - HTML, Vue and Svelte templates;
  - HTML emails, which 6.2's screenshots show.
- **Other translation formats:**
  - `.stringsdict`, gettext `.po` and Flutter's `.arb`;
  - JSON locale files, which the Settings view shows as now;
  - UTF-16 `.strings` files, which git reads as binary.
- Naming what a text is for, as in the roadmap's "The reminder now says: …".
- Settings held in code, such as constants, and `.plist`, `.toml`, `.properties`, `.env` and Gradle files.
- A per-file disclosure of the code under its texts.
- A hover Comment on a whole text without selecting it.
- Following a translation's key to newer versions. Quotes follow as in prose.
- Sending selected shown text with Send Selection (⌘↩), and `heres selection` reporting it.
- The agent's screenshots and examples in notes (6.2). Screenshots dropped onto comments (6.3).

## Approach

- **GitCore** gains the two tools in the catalog. No request, command or comment field is added.
- **Pure modules,** each tested under node:
  - **One lexer per language:** `lex-javascript.js` (JavaScript, TypeScript, JSX), `lex-python.js`, `lex-swift.js` and `lex-kotlin.js`. Each yields a file's literals, with what the rules read.
  - **`shown-text.js`:** a path's language, the rules deciding which literals are shown text, and a side's leaves for the prose model.
  - **`translations.js`:** the three formats' texts as table rows for the prose model, and errors naming their line.
  - **`prose-diff.js`:** `proseDiff` reads code and translation files through those modules, and compares their leaves by what they show, not by their source lines.
  - **`xml.js`:** tokens carry their start offset, which gives `strings.xml` rows their lines.
  - **`prose-comments.js`:** places notes and line comments by the exact rule for code and translations.
  - `file-kinds.js` and `changes-summary.js`: the two kinds.
- **Views.**
  - `prose-view.js` draws the `code` and `translations` documents, with their fold labels.
  - `diff-view.js` draws the code line and the empty states, and passes Show the code to the chooser.
- **The page** (`main.js`) reads code and translation files by their whole-file patches, as documents.

**What a lexer reports.** This is the contract between each lexer and `shown-text.js`:

```js
/** @typedef {{ kind: 'string'|'template'|'tagged'|'jsxText'|'jsxAttribute'|'bytes'|'doc', parts: (string | { expression: string })[],
               start: number, end: number, callee: string|null, name: string|null, role: 'module'|'key'|'compare'|'case'|null }} Literal */
export function javascriptLiterals(text, { jsx, typescript }) // → Literal[], in source order; never throws
```

- `start` and `end` are UTF-16 offsets of the literal in the text, end exclusive.
- `parts` holds the literal's text with escapes decoded, and each interpolation's source text.
- `callee` is the dotted name before the innermost open `(` holding the literal, such as `console.log`, or null.
- `name` is the key, argument label, keyword argument, assigned name or JSX attribute the literal is the value of, such as `title`. It's null when there's none.
- An unterminated literal ends at its line's end for a one-line literal, else at the text's end. No input throws.

**Lexing.** This is a decision. The lexers implement it:

1. **Every language:** comments are skipped, and string literals yield `string`, with escapes decoded. A `(` records its callee for the literals inside it.
2. **JavaScript and TypeScript:**
   1. Template literals yield `template`, with each `${…}` lexed again for the literals inside it. A template right after an identifier, `)` or `]` yields `tagged`.
   2. A `/` starts a regular expression, which is skipped, unless the token before it ends an operand. An operand ends with an identifier other than a keyword such as `return` or `typeof`, a number, a literal, `)` or `]`.
   3. JSX is read in `.js`, `.mjs`, `.cjs`, `.jsx` and `.tsx`, never in `.ts`, `.mts` or `.cts`.
      - **Where it starts:** a `<` where an operand may start, followed by a letter, `_`, `$` or `>`. In `.tsx`, a `<` followed by a name and then `,` or `extends` is a generic, not an element.
      - **Text:** an element's text children, its `{…}` children and its inline HTML children (`a`, `abbr`, `b`, `br`, `code`, `em`, `i`, `mark`, `s`, `small`, `span`, `strong`, `sub`, `sup`, `time`, `u`) yield one `jsxText`. JSX's whitespace rule applies: lines are trimmed and blank lines dropped, and HTML entities are decoded. Other child elements split it.
      - **Attributes:** a quoted attribute value yields `jsxAttribute`, named by its attribute.
   4. **Roles:**
      - `module`: after `import`, `from`, `require(` or `import(`;
      - `key`: an object's key, which starts an entry and is followed by `:`, or alone in a subscript `[…]` after an operand;
      - `compare`: beside `==`, `===`, `!=` or `!==`;
      - `case`: after `case`.
3. **Python:**
   1. String prefixes are any case of `r`, `u`, `b`, `f`, `t`, `rb`, `br`, `fr`, `rf`, `tr` and `rt`, single or triple quoted.
      - `b` yields `bytes`.
      - `f` and `t` split out each `{…}`, with `{{` and `}}` as braces.
      - Raw strings keep their backslashes.
   2. A string that is a whole logical line yields `doc`: a docstring, or a string used as a comment.
   3. **Roles:** `key` for a dict's key at an entry's start, and alone in a subscript. `compare` beside `==`, `!=`, `in`, `not in` or `is`. `case` after `case`.
   4. Keyword arguments and assignment targets give `name`.
4. **Swift:**
   1. Block comments nest.
   2. String forms:
      - `\(…)` interpolates;
      - multi-line `"""` strings drop the closing delimiter's indentation from each line, and a line ending in `\` joins the next;
      - raw strings `#"…"#`, with any number of `#`, interpolate with `\#(…)`;
      - `#/…/#` regular expressions are skipped.
   3. **Roles:** `key` for a dictionary literal's key at an entry's start, and alone in a subscript. `compare` beside `==`, `!=` or `~=`. `case` after `case`.
   4. Argument labels and assignment targets give `name`.
5. **Kotlin:**
   1. Block comments nest. Character literals are skipped.
   2. String forms:
      - `$name` and `${…}` interpolate;
      - raw `"""` strings keep their backslashes and still interpolate;
      - `.trimIndent()` or `.trimMargin()` right after a raw string is applied to it.
   3. **Roles:** `key` alone in a subscript, and before the infix `to`. `compare` beside `==`, `!=` or `===`. `case` for a `when` branch's condition, before `->`.
   4. Named arguments and assignment targets give `name`.

**Which literals are shown text.** This is a decision. `shown-text.js` implements it. A literal is shown text when all of these hold:

1. **Kind:** `string`, `template`, `jsxText` or `jsxAttribute`.
2. **Role:** none.
3. **Callee:** not a log or check, whose callee's first segment is one of:
   - `console`, `logger`, `logging`, `log`, `Log`, `LOG`, `Logger`, `os_log`, `NSLog`, `Timber`;
   - `debugPrint`, `dump`, `assert`, `assertionFailure`, `precondition`, `preconditionFailure`, `fatalError`;
   - in Swift and Kotlin only, `print` and `println`.

   Also not a call that takes a name rather than text, whose callee's last segment is one of:
   - `require`, `Image`, `UIImage`, `NSImage`, `Color`, `UIColor`, `URL`, `fetch`;
   - `querySelector`, `querySelectorAll`, `getElementById`, `getElementsByClassName`, `addEventListener`, `removeEventListener`;
   - `setAttribute`, `getAttribute`, `removeAttribute`, `getItem`, `setItem`, `removeItem`, `getenv`.

   Python's `print` counts as text, since scripts show it.
4. **Name:** not one that holds code. These are `className`, `class`, `style`, `id`, `key`, `ref`, `href`, `src`, `srcSet`, `type`, `name`, `method`, `rel`, `target`, `role`, `as`, `variant`, `size`, `color`, `icon`, `testID`, `testId`, `systemName`, `systemImage`, `named`, `forKey`, `comment`, `identifier`, `accessibilityIdentifier`, `font`, `url`, `path`, `route`, `locale`, `lang` and `encoding`. Names starting with `data-` count too, and so do those starting with `aria-`, except `aria-label`, `aria-description`, `aria-placeholder` and `aria-roledescription`.
5. **Shape.** Take its text parts joined, without interpolations:
   1. It holds a letter.
   2. **Without whitespace,** it's one word, which is one of:
      - letters without case, such as Chinese or Japanese, with marks and punctuation;
      - an uppercase letter, then lowercase letters, apostrophes, and at most one inner hyphen followed by lowercase letters, optionally ending in `.`, `!`, `?`, `…` or `:`;
      - two to four uppercase letters, such as "OK".
   3. **With whitespace,** it isn't one of:
      - SQL: it starts with `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `CREATE`, `ALTER`, `DROP` or `WITH` and a space;
      - a list of code words: every word holds a digit or one of `-_./:#=[]{}()<>$@`.

**A side's leaves.** This is a decision. `shown-text.js` implements it:

1. **A text's lines** run from its `start`'s line to the line of its last character.
2. **A leaf** is the shown texts whose lines overlap, joined transitively, in source order. Its lines run from the first to the last of theirs.
3. **Its content** is a paragraph without containers. Its runs are each text's runs, with a line break between texts.
4. **A text's runs:**
   - its parts as plain runs, with whitespace runs as one space and decoded line breaks kept;
   - each interpolation as a code run of its expression, with whitespace runs as one space, cut at 40 UTF-16 code units with "…";
   - each printf-style specifier as a code run.

   A specifier matches `%`, an optional `<n>$`, at most one flag from `-+#0`, a width, a precision, a length (`hh`, `h`, `ll`, `l`, `q`, `L`, `z`, `t`, `j`), and a conversion from `@dDiuUxXoOfFeEgGcCsSp`, or `%%`. A String Catalog's substitution, `%`, an optional `<n>$`, `#@`, a name and `@`, such as `%#@pets@`, and `%arg` not followed by a letter, digit or `_`, are each one specifier.

**Translation rows.** This is a decision. `translations.js` implements it:

1. **Apple strings files** hold `key = value;` entries.
   - Keys and values are quoted, or bare words of `A–Z a–z 0–9 _ $ + / : . -`.
   - `/* */` and `//` comments are skipped.
   - `\"`, `\\`, `\n`, `\t`, `\r`, `\U` with four hex digits, and `\` with three octal digits are decoded.
   - A key alone, `"key";`, is its own value.
   - Each entry is a row: key, then text.
2. **String Catalogs** are read as JSON with the settings reader. Each row is key, label, then text.
   - Under `strings`, each key's `localizations.<language>` holds a `stringUnit.value`, and its `variations` and `substitutions` nest further `stringUnit.value`s.
   - Each `stringUnit.value` is a row on its line, whose label is its language and then each name between the language and the value, other than `variations`, `substitutions` and `stringUnit`, joined by " · ", such as "de · plural · one".
   - A key without a `stringUnit` in `sourceLanguage` also gets a row on its key's line, labelled with `sourceLanguage`, whose text is the key.
3. **Android string resources** are read with the XML reader. Each row is key, then text.
   - Each `<string name>` is a row. So is each `<item>` of a `<plurals name>`, keyed "name · quantity", and of a `<string-array name>`, keyed "name · position from 1".
   - The text is the element's text, with its child elements' text in place.
   - Android's escapes `\'`, `\"`, `\n`, `\t`, `\@`, `\?`, `\\` and `\u` with four hex digits are decoded.
   - Outside double quotes, whitespace runs are one space. Double quotes that open and close the text are removed.
4. **The text** shows as the Shown text view shows one. The key cell is a code run.
5. **A row** is a `row` leaf with one `table` container, its alignment null for each cell. Its lines are its value's lines.
6. **A file that can't be read** throws `TranslationError` with a reason and a line. So does a String Catalog without a `strings` object, or an Android file whose root isn't `<resources>`.

**Placement in code and translations.** This is a decision. `prose-comments.js` implements it, and `diff-view.js` applies it to notes:

1. A comment with a quote is found as in prose.
2. A note, or a comment without a quote, sits under the item showing its last located row.
3. When no item shows that row, it goes to the top, with its lines' label.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24.9, macOS 14 and git ≥ 2.36 at runtime, all unchanged. No git command, bridge request or Apple framework is added; whole-file `fileDiff` requests exist.

**Formats read:**

- **String Catalogs:** the JSON Xcode writes: `sourceLanguage`, `strings`, `localizations`, `stringUnit`, `variations` and `substitutions`.
- **Apple strings files:** the old-style property list strings format.
- **Android string resources:** as developer.android.com's String resources page describes them: `string`, `plurals`, `string-array`, and their escapes and quoting.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Splitting step 6 | Three parts, this one first (chosen) | — |
| Translation files' view | The prose model as a table of key and text, so comments, Undo/Keep and newer versions work as for code (chosen) | — |
| Show the code | The chooser's Diff option, for every code file in the mode, as choosers work everywhere else | Users wanting one file's code: a disclosure under its texts |
| Which literals count | The rules under Approach, tested on the `app` set and small cases | Misses or code shown in real projects: adjust the lists |
| Interpolations | Their expression in code style, so the agent finds them | Users finding expressions cryptic: a neutral placeholder |
| JSX | Read in `.js`, `.mjs`, `.cjs`, `.jsx` and `.tsx`, where React and React Native apps keep it; never in `.ts`, where `<T>` is a type | — |
| Texts sharing a line | One block, one text per line, so each line's texts read together and a comment's lines are exact | — |
| Notes on code | Under the text holding their line, else at the top | Agents' notes on code getting lost at the top: show the code part |
| Translation formats | `.strings` (UTF-8), `.xcstrings`, Android `strings.xml`; JSON locale files stay in the Settings view | Projects using `.po`, `.arb` or UTF-16 `.strings` |
| Size limits | 1 MiB for code, as documents; 4 MiB for translation files, as tables, since catalogs grow large | — |

## Risk and rollback

- **Blast radius:**
  - the catalog and Product's defaults, which turn on the two tools;
  - `proseDiff`, which reads two new kinds. Markdown, text and Word keep their paths;
  - the prose view's fold labels, and the diff view's code line and empty states;
  - the file kinds, the chooser, and the one scroll's code and translation sections;
  - the version's summary, whose phrase changes for versions with code or translation files;
  - `xml.js`'s tokens, which the Office readers also use.
- **Read-only guarantee:** unchanged. The views read the whole-file `fileDiff` that documents already read.
- **What could break:**
  - **Engineering parity.** Both tools are off in Engineering mode, so its line diffs don't change.
  - **Product mode.** Code files show their texts instead of their line diff. A missed text shows "didn't change". Show the code reaches the line diff.
  - **Performance.** Each code or translation section reads its whole-file patch and lexes both sides, up to 1 MiB or 4 MiB, as documents and tables do.
  - **Lexers.** They must neither throw nor loop on any input: unterminated literals, unbalanced JSX, nested interpolations. Each lexer's tests cover these, and a fuzz test feeds them every fixture file cut at every 97th character.
  - **The Office readers.** `xml.js` adds a field to its tokens and keeps their other fields, so the docx and pptx tests keep passing.
  - **Fixtures.** `book.json` gains `build.js`'s whole-file patches. `?mock=book&mode=product` then shows `build.js` as "The text people see didn't change."
  - **The agent's context.** `rendered.md` stays under the references' cap (`SkillTests`).
- **Stored data.** `modes.json` may store choices of the two tools, which older versions keep and ignore. No preference or file is added.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - A stored choice of either tool is ignored by a version without it.

## Step index

Expected size: about 5,000 lines including tests:

- JavaScript's lexer, the shown-text rules and the `app` set;
- the other three languages;
- translation files and the prose model's two kinds;
- the window;
- notes, comments and the summary.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | JavaScript's shown text and the `app` set: `lex-javascript.js`, the rules and leaves in `shown-text.js`; `AppRepo` and its recording in `make-fixtures` (`app.json`, `app-notes.json`, `build.js` in `book.json`); `docs/development.md` | — | `node --test` (lexing, context and each rule on small cases; the texts found in the set's JavaScript and TypeScript files); `swift run make-fixtures` (only `app.json`, `app-notes.json` and `book.json` change) |
| 2 | Python, Swift and Kotlin: `lex-python.js`, `lex-swift.js`, `lex-kotlin.js`; their languages, and Swift's and Kotlin's `print`, in `shown-text.js` | 1 | `node --test` (each lexer on small cases and unterminated input; the texts found in the set's Python, Swift and Kotlin files) |
| 3 | Translation files and the prose model: `translations.js`; offsets in `xml.js`'s tokens; `proseDiff` reading the `code` and `translations` kinds and comparing their leaves by what they show | 1 | `node --test` (each format's rows, escapes and errors; the Office readers unchanged; the items of the set's code and translation files in each commit) |
| 4 | Shown text and translations in the window: the two tools in the catalog, their names and descriptions; the kinds and the chooser; reading them in `main.js`; the views' fold labels, code line, empty states and unreadable line | 2, 3 | `swift test` (the catalog and defaults); `swift run make-fixtures` (`modes.json`, `settings.json`); `node --test`; mock-mode review of `?mock=app&mode=product`, `?mock=app&on=shownText,translationsView` and `?mock=book&mode=product` |
| 5 | Notes, comments and the summary: the exact placement in `prose-comments.js` and for notes; the summary's two groups; `rendered.md`; `docs/settings.md`; README; the roadmap's translation files | 4 | `node --test` (placement on the set's notes and line comments; the summary's phrases); `swift test` (the skill's caps); mock-mode review of `?mock=app&mode=product&notes` with comments, Undo/Keep and screenshots; launch, asked first, on a scratch repository with a Swift file and a `Localizable.strings`, then `heres review` |
