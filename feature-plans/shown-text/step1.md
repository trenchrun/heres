# Step 1 — JavaScript's shown text and the `app` set

## Goal

The pure decisions that find the text a JavaScript, TypeScript or JSX file shows, tested under node. Also the `app` fixture set the next steps read: a pet insurance app's code and translation files, recorded with their whole-file patches.

No view shows shown text yet. Step 4 does.

## Files affected

| File | Change |
|---|---|
| `Sources/RepoBuilder/AppRepo.swift` | New: the `app` repo's history |
| `Sources/make-fixtures/main.swift` | Adds `FileKind`'s `code` and `translations`, read by whole-file patches, `recordApp()`, `appNotes(hash:)` and the usage text |
| `web/test/fixtures/app.json`, `web/test/fixtures/app-notes.json` | New, written by `make-fixtures` |
| `web/test/fixtures/book.json` | Rewritten by `make-fixtures`; it gains `build.js`'s whole-file patches |
| `web/js/lex-javascript.js` | New: JavaScript, TypeScript and JSX literals |
| `web/js/shown-text.js` | New: a path's language, the shown-text rules, a text's runs and a side's leaves |
| `web/test/lex-javascript.test.js` | New |
| `web/test/shown-text.test.js` | New |
| `docs/development.md` | The `app` set, and code and translation files among what each set records |

## Change surface

### The `app` repo

```swift
/// The repo the `app` web fixtures are recorded from: a pet insurance app's iOS, Android, web and server code, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum AppRepo {
    public static func make() throws -> RepoBuilder
}
```

It's built as `DataRepo` is:

- on `main`, with `user.email` set to the owner's;
- the owner is "Jordan Lee <you@example.com>";
- Claude's commits carry `DataRepo`'s trailer.

The subjects, and what each commit changes, are the contract. The files' wording is the implementer's.

| Commit | Author | Changes |
|---|---|---|
| Start the app | you | Adds every file below |
| Friendlier renewal reminder | Claude | `RenewalView.swift`: the reminder text and the alert's message reworded, `.bold()` added on a line whose text stays, a `logger` message changed. `RenewalScreen.kt`: a `Text` reworded, a `Log.d` message changed. `reminders.py`: the email's subject and f-string body reworded, a docstring and a `logger.info` message changed. `reminders.js`: the `alert` template reworded |
| Add German translations | Claude | Adds `ios/PetCover/de.lproj/Localizable.strings` and `android/app/src/main/res/values-de/strings.xml`. `Localizable.xcstrings` gains `de` for each key, the plural's `one` and `other` included |
| Rename the quote button | you | `Pricing.tsx`: the button's text goes from "Get a quote" to "See my price", and its `aria-label` and `className` change. `Localizable.xcstrings`: the key "Get a quote" is replaced by "See my price", with its `de`. Both `strings.xml` files' `quote_button` and `en.lproj`'s matching value change |
| Refactor the price calculation | Claude | `web/src/api.ts` and `server/prices.py`: code only, every string unchanged |

After the last commit, uncommitted:

- `RenewalView.swift`'s button text is edited;
- an untracked `android/app/src/main/java/com/petcover/ReminderWorker.kt` holds a notification's title and text.

Each file at "Start the app" holds the cases its language's rules need. Steps 1 to 3 name the texts they expect from these files.

| File | Holds |
|---|---|
| `ios/PetCover/RenewalView.swift` | Every Swift case below |
| `ios/PetCover/en.lproj/Localizable.strings` | Every strings-file case below |
| `ios/PetCover/Localizable.xcstrings` | Every String Catalog case below |
| `android/app/src/main/java/com/petcover/RenewalScreen.kt` | Every Kotlin case below |
| `android/app/src/main/res/values/strings.xml` | Every Android-resources case below |
| `android/app/src/main/res/values/colors.xml` | Colors: not a translation file |
| `web/src/Pricing.tsx` | Every TSX case below |
| `web/src/api.ts` | Every TypeScript case below |
| `web/src/reminders.js` | Every JavaScript case below |
| `server/reminders.py` | Every Python case below |
| `server/prices.py` | Price code with one error message |
| `README.md` | A short description of the app |

The cases each file holds:

- **Swift:**
  - SwiftUI `Text` with an interpolation that has a `style:` argument;
  - `Button`, and an `.alert` with a title and a message;
  - a multi-line `"""` terms blurb, and a raw string;
  - `NSLocalizedString` with `comment:`;
  - `Image(systemName:)` and `Image("logo")`;
  - `print` and `logger.debug` calls;
  - a URL constant and `UserDefaults…forKey:`;
  - a dictionary literal with string keys, and a `case "active":`.
- **Strings file:** quoted and bare keys, both comment styles, `\"` and `\n`, a `%@`, and a key alone.
- **String Catalog:**
  - `sourceLanguage` `en`;
  - keys with an `en` `stringUnit`, and a key without one;
  - a plural key with `variations.plural.one` and `other`, and a key with `substitutions`;
  - `de` for one key only.
- **Kotlin:**
  - Compose `Text("…")` and `Text(text = "…")` with `$days` and `${plan.name}`;
  - a raw string with `.trimIndent()`;
  - `Log.d(TAG, "…")` and `println`;
  - `when (status) { "active" -> … }` and `mapOf("plan" to "basic")`;
  - a character literal.
- **Android resources:**
  - `<string>`s with `\'`, `\"`, `\n`, a double-quoted text, `%1$s` inside `<xliff:g>`, and a `<b>` child;
  - a `<plurals>` with `one` and `other`;
  - a `<string-array>`.
- **TSX:**
  - imports, a `type` union of string literals, and a generic arrow function `<T,>(…)`;
  - a heading, and a button with `className`, `onClick` and `aria-label`;
  - an `img` with `src` and `alt`;
  - `{count} pets covered`, and `<p>Hello <b>there</b>, welcome</p>`;
  - a component child that splits texts, and `&amp;`.
- **TypeScript:**
  - `fetch("/api/quote", { method: "POST" })`, `throw new Error("…")` and `console.error`;
  - a template URL, and a regular expression holding a quote;
  - a division, and a generic `<T>`;
  - a quoted object key, and `=== "paid"`.
- **JavaScript:**
  - `alert` with a template, and `confirm("…")`;
  - `el.className = "…"` and `localStorage.getItem("…")`;
  - a tagged template `` css`…` ``, and `require("./api")`.
- **Python:**
  - a module docstring, and `SUBJECT = "…"`;
  - a triple-quoted f-string email body with `{name}` and `{{`;
  - `logger.info` and `print`;
  - `payload["plan"]` and `if status == "active":`;
  - `b"…"`, `_("…")` and a raw string.

### The app's notes

```swift
/// The mock note set on the app repo's commits, found by subject: notes on texts, on code without text, on a translation and on a whole file.
func appNotes(hash: (String) throws -> String) throws -> NoteSet
```

Titled "The app's changes", with one note per row below. Line numbers are those of the content in `AppRepo`'s files.

| Commit | File and lines | Text |
|---|---|---|
| Friendlier renewal reminder | `RenewalView.swift`, the reminder text's line | The reminder now leads with the good news. |
| Friendlier renewal reminder | `RenewalView.swift`, a line of code without text, such as the date's computation | The date now comes from the plan, not the phone's clock. |
| Add German translations | `values-de/strings.xml`, the `renew_button` line | *Verlängern* matches the German website. |
| Refactor the price calculation | `web/src/api.ts`, the rounding lines | Prices round once, at the end. |
| Rename the quote button | `Localizable.xcstrings`, without lines | The old key stays until the next release. |

### Recording

- **`FileKind`** gains `code` and `translations`, both read by `.patch`, by the paths steps 3 and 4 read:
  - code: `.js`, `.mjs`, `.cjs`, `.jsx`, `.ts`, `.mts`, `.cts`, `.tsx`, `.py`, `.swift`, `.kt`, `.kts`;
  - translations: `.strings`, `.xcstrings`, and a file named `strings.xml` whose folder is `values` or starts with `values-`, inside a folder named `res`.

  `FileKind(path:)` reads the whole path for the last rule.
- **`recordApp()`** records what `recordData()` records, at the root `/fixtures/app`. It writes `app.json` and `app-notes.json`. The main run calls it after `recordOffice()`.
- **The book set:** `build.js` now also records its `fileDiff` with `full: true`.

### Literals (`lex-javascript.js`)

The `Literal` typedef is the summary's ("What a lexer reports"). This module declares it, and the other lexers import it.

```js
/** A JavaScript or TypeScript file's literals in source order; JSX read when `jsx`, TypeScript's generics told from JSX when also `typescript`. */
export function javascriptLiterals(text, { jsx = false, typescript = false } = {}) // → Literal[]; never throws

const literals = javascriptLiterals(text, { jsx: true, typescript: true });
```

It follows the summary's Lexing rules 1 and 2, with these details:

- **Escapes:**
  - `\n`, `\r`, `\t`, `\b`, `\f`, `\v`, `\0`, `\xHH`, `\uHHHH` and `\u{…}` are decoded;
  - a backslash before a line break removes both;
  - any other backslash is dropped, keeping the character after it.
- **A template's parts:** its text, and each `${…}`'s source as `{ expression }`. Literals inside the expression are reported too, after the template.
- **A `jsxText`'s parts:**
  - its text;
  - each `{…}` child as `{ expression }`, except a string-literal child such as `{' '}`, which joins the text;
  - inline elements' text in place.

  Its `start` and `end` span its first and last non-blank characters.
- **HTML entities** in JSX text and quoted attributes: `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;` and numeric references are decoded. Others stay as written.
- **`callee`:** the identifiers before `(`, joined by `.`. `?.` reads as `.`, and a `new` before them is left out. A JSX element isn't a call, so a literal inside one has the callee of the innermost call around the element.
- **`name`:**
  - an object entry's key, quoted or not;
  - an assignment's last identifier before `=` or a compound `+=`, as in `title = "…"` or `el.title = "…"`;
  - a JSX attribute's name;
  - else null.
- **Roles** are the summary's: `module`, `key`, `compare` and `case`.
- **Robustness:** an unterminated one-line literal ends at its line's end, and other unterminated forms at the text's end. Unbalanced JSX closes at the text's end. Nesting deeper than 1,000 ends the literal there.

### Shown text (`shown-text.js`)

```js
/** A code path's language by its extension, ignoring case: javascript (JSX read), typescript (no JSX) or tsx; null for other files. */
export function languageOf(path) // → 'javascript' | 'typescript' | 'tsx' | null

/** Whether a literal is shown text in a language, by the summary's rules. */
export function isShownText(literal, language) // → boolean

/** A text's runs: its parts as plain runs, interpolations and printf-style specifiers as code runs. */
export function textRuns(parts) // → Run[]

/** A code file's side as prose leaves: its shown texts joined by shared lines, one paragraph each; [] for a path without a language. */
export function shownTextLeaves(text, path) // → Leaf[]

const leaves = shownTextLeaves(text, 'web/src/Pricing.tsx');
```

- **`languageOf`** maps `.js`, `.mjs`, `.cjs` and `.jsx` to `javascript`, `.ts`, `.mts` and `.cts` to `typescript`, and `.tsx` to `tsx`. Step 2 adds Python, Swift and Kotlin.
- **`isShownText`** applies the summary's "Which literals are shown text" rules 1 to 5. `print` and `println` count as logs only from step 2, in Swift and Kotlin.
- **`textRuns` and `shownTextLeaves`** apply "A side's leaves":
  - runs are `markdown.js`' `Run`;
  - a line break is `{ text: '\n', break: true }`, as in `docx.js`;
  - code runs carry `code: true`.
- **A leaf** is `{ type: 'paragraph', runs, containers: [], lines: [first, last] }`. Lines count from 1 in `text`, which holds no final line break, as `proseDiff`'s parsers receive it.
- `translations.js` (step 3) reuses `textRuns`.

## Verification

`node --test 'web/test/**/*.test.js'`:

- **`lex-javascript.test.js`:**
  - Strings and escapes: each escape, a line continuation, an unknown escape.
  - Templates: text and expressions, nested templates, literals inside an expression, and a tagged template.
  - Regular expressions and division:
    - `a / b / c` is division;
    - `x = /"/g; y = "text"` finds only `"text"`;
    - after `return`, `/…/` is a regular expression.
  - Comments, and a hashbang.
  - JSX:
    - text with its whitespace rule;
    - inline elements merged into one text, and a component splitting texts;
    - `{expression}` and `{' '}` children;
    - quoted attributes with entities;
    - fragments.
  - Mode differences:
    - in `.tsx` mode, `<T,>(x: T) => x` and `<T extends U>` are generics;
    - in `.ts` mode, `<T>` is never JSX.
  - Context: callee paths (`console.log`, `a?.b.c`, `new URL`), names (object keys, assignments, attributes), and each role.
  - Robustness: an unterminated string, template, regular expression and element. Every JavaScript and TypeScript side in `app.json`, cut at every 97th character, returns without throwing.
- **`shown-text.test.js`:**
  - Each rule on literal objects:
    - each kind;
    - each role;
    - a log callee by its first segment, and a name-taking callee by its last;
    - each listed name, `data-…`, and `aria-…` against `aria-label`;
    - each shape case, including "OK", "Sign-in", "Content-Type", "user_id", "続ける", a sentence, SQL, "flex items-center" outside a `className`, and "btn btn-primary".
  - `textRuns`:
    - an interpolation cut at 40 code units with "…";
    - specifiers `%@`, `%1$s`, `%lld` and `%%`, while "50% off" stays plain;
    - whitespace runs, and decoded line breaks.
  - `shownTextLeaves`: texts sharing a line joined with a break, overlapping spans joined transitively, each leaf's lines.
  - On the `app` set, via `recordedDiff(…, { full: true })`: the exact texts of `web/src/Pricing.tsx`, `web/src/api.ts` and `web/src/reminders.js` at "Start the app", in order.
    - Each holds the texts its cases should give.
    - None holds an import, a class name, a URL, `"POST"`, a `console` message, a tagged template, a type literal or `"paid"`.
  - On the `book` set, `build.js` has no shown text on either side at "Speed up the build script".
- `swift run make-fixtures` writes `app.json` and `app-notes.json`, and rewrites `book.json` with only `build.js`'s whole-file patches added. `git status` shows no other fixture changed.
- `swift test`: `make-fixtures` and `RepoBuilder` build, and the existing suites pass.

## Left for later

- Python, Swift and Kotlin literals: step 2.
- Translation files, and `proseDiff` reading code: step 3.
- The tools, kinds and views: step 4.
