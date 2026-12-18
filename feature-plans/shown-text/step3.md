# Step 3 — Translation files and the prose model

## Goal

Apple strings files, String Catalogs and Android string resources read as rows of key and text, tested under node. `proseDiff` reads code files through `shown-text.js` and translation files through `translations.js`, and compares their leaves by what they show. After this step, the prose model of every code and translation file in the `app` set is what steps 4 and 5 draw.

## Files affected

| File | Change |
|---|---|
| `web/js/translations.js` | New: a path's format, a file's rows, and `TranslationError` |
| `web/js/xml.js` | Every token carries `start`, its offset in the text |
| `web/js/prose-diff.js` | `proseDiff` takes a path, reads the `code` and `translations` kinds, reports a translation file's read error, and compares those kinds' leaves by their keys |
| `web/test/translations.test.js` | New |
| `web/test/xml.test.js` | Tokens' offsets |
| `web/test/prose-diff.test.js` | The `app` set's code and translation files |

## Change surface

### Translation rows (`translations.js`)

```js
/** A translation file's format by its path: an Apple strings file, a String Catalog, or Android string resources; null for other files. */
export function translationFormat(path) // → 'strings' | 'catalog' | 'android' | null

/** An error reading a translation file: `reason` names what was expected, `line` where. */
export class TranslationError extends Error {
  constructor(reason, message, line)
}

/** A translation file's texts as table rows, one per text, in source order; throws TranslationError. */
export function translationLeaves(text, path) // → Leaf[]

const rows = translationLeaves(text, 'ios/PetCover/de.lproj/Localizable.strings');
```

- **`translationFormat`** reads the path, ignoring case for extensions:
  - `.strings` is `strings`;
  - `.xcstrings` is `catalog`;
  - a file named `strings.xml` is `android`, when its folder is `values` or starts with `values-` and that folder's own folder is named `res`.
- **The rows** follow the summary's "Translation rows":
  - text cells use step 1's `textRuns`;
  - key cells are one code run;
  - labels are one plain run.

  A row is `{ type: 'row', header: false, cells, containers: [{ type: 'table', align }], lines }`. `align` holds one null per cell: two cells, or three for a catalog.
- **A row's lines:**
  - **Strings file:** its key's first line to its `;`.
  - **Catalog:** its `stringUnit.value`'s lines, from the settings reader, or its key's `keyLines` for a key's own row.
  - **Android resources:** its element's start tag to its end tag, from the tokens' offsets.
- **Rows sharing a line,** in hand-written files such as `"a" = "A"; "b" = "B";`, both keep that line. `proseDiff` links context by the line's last row, which can only change how their changes pair.
- **Reasons:**

  | Format | Reason | When |
  |---|---|---|
  | `strings` | `expectedKey`, `expectedEquals`, `expectedValue`, `expectedSemicolon` | That part of an entry is missing |
  | `strings` | `unterminatedString`, `unterminatedComment` | The text ends inside one |
  | `catalog` | `invalidJson` | `parseJsonDocument` threw, at its line |
  | `catalog` | `noStrings` | There's no top-level `strings` object, at line 1 |
  | `android` | `invalidXml` | `xmlTokens` threw, at its line |
  | `android` | `notResources` | The root isn't `<resources>`, at its line |

- **A String Catalog's labels** skip `stringUnit`, `variations` and `substitutions`, and keep every other name from the language down. So a plural in a substitution reads "en · arg1 · plural · one".
- **Android's text** is the element's text, its child elements' text in place, with the summary's escapes and quoting. A text that is only a reference such as `@string/other` is a row like any.

### XML tokens (`xml.js`)

Every `XmlToken` gains `start`: the offset of its first character, the `<` of a tag or the first character of a text, before references are decoded. The docx and pptx readers ignore it.

### The prose model (`prose-diff.js`)

```js
/** Merges a prose file's old and new blocks from its whole-file patch; code and translation files are read by their path. */
export function proseDiff(file, kind, path = null)
// → { whole: false } | { whole: true, status, items } | { whole: true, error: { side: 'old' | 'new', reason, line } }

const prose = proseDiff(shown.file, 'translations', shown.change.path);
```

- **`code`** reads each side with `shownTextLeaves(text, path)`. **`translations`** reads with `translationLeaves(text, path)`. A `TranslationError` on a side gives `error`, for the first side that fails, old first.
- **For these two kinds,** a pair of leaves whose `leafKey`s are equal is `unchanged`, whatever their source lines, and a changed pair never has `formatting`. So `.bold()` added beside an unchanged text leaves it unchanged.
- `markdown` and `text` read and compare as now.
- `status` is as now. A file without leaves on either side is `changed` with no items, which step 4 draws as an empty state.

## Verification

`node --test 'web/test/**/*.test.js'`:

- **`translations.test.js`:**
  - **Strings files:**
    - quoted and bare keys and values;
    - each escape, `\U00E9`, and octal;
    - both comment styles;
    - a key alone;
    - two entries on one line;
    - each reason, with its line.
  - **Catalogs:**
    - a key with an `en` unit, a key without a source unit, a plural, a device variation nested over a plural, and a substitution;
    - labels and lines;
    - `noStrings`, and `invalidJson` with its line.
  - **Android:**
    - `string`, `plurals` and `string-array` keys;
    - escapes, quoted text keeping its spaces, and collapsed whitespace;
    - a `<b>` child and `<xliff:g>` in place;
    - lines across a multi-line element;
    - `notResources`, and `invalidXml`.
  - **`translationFormat`:** `res/values/strings.xml`, `res/values-de/strings.xml`, `res/values/colors.xml` (null), a `strings.xml` outside `res` (null), and `.XCSTRINGS`.
  - **On the `app` set at "Start the app":** the rows of `en.lproj/Localizable.strings`, `Localizable.xcstrings` and `values/strings.xml`.
- **`xml.test.js`:**
  - each token kind's `start`, across lines and references;
  - the existing tokens' other fields unchanged.

  `docx.test.js` and `pptx.test.js` pass unchanged.
- **`prose-diff.test.js`,** on the `app` set's whole-file patches:
  - **"Friendlier renewal reminder":**
    - `RenewalView.swift`: the reminder and the alert's message are `changed`, with word segments, and the `.bold()` line's text is `unchanged`. The logger's message isn't an item.
    - `reminders.py`: the subject and the body are `changed`, and the docstring isn't an item.
  - **"Add German translations":** `de.lproj/Localizable.strings` and `values-de/strings.xml` are `added`, and `Localizable.xcstrings` has `added` rows for `de`.
  - **"Rename the quote button":**
    - `Localizable.xcstrings`: the key's `removed` and `added` rows;
    - `values/strings.xml`: `quote_button` `changed`, its text cell's segments;
    - `Pricing.tsx`: the button's text and `aria-label` `changed`.
  - **"Refactor the price calculation":** `api.ts` and `prices.py` have every item `unchanged`.
  - **`build.js`** in the `book` set has no items.
  - **Errors:** a translation side that fails gives `error` with its side, reason and line.
  - Markdown and text files' existing cases are unchanged.

## Left for later

- The tools, kinds, chooser and views that show these models: step 4.
