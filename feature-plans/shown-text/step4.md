# Step 4 — Shown text and translations in the window

## Goal

The two tools reach the window. Shown text and Translations view join the catalog, on in Product mode and off in Engineering mode. Code and translation files get their kinds and their chooser, the page reads them through `proseDiff`, and the prose view draws them with the code line, the empty states and the unreadable line. Comments, Undo this and Keep this, screenshots and newer versions work through the prose view, by its rules. Step 5 adds the exact placement for notes and line comments.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | `shownText` and `translationsView` in File views, after `slidesView` |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog's order and each mode's defaults |
| `web/js/tools.js` | `TOOL_NAMES`: "Shown text", "Translations view" |
| `web/test/tools.test.js` | Product's fixture reply |
| `web/test/bridge.test.js` | The mode replies' tool lists |
| `web/js/modes-model.js` | The two tools' descriptions |
| `web/js/file-kinds.js` | The `code` and `translations` kinds, their switches and choosers, as text kinds |
| `web/test/file-kinds.test.js` | Kinds by path, the offer, and the choosers in both vocabularies |
| `web/js/words.js` | The views' new words, in both vocabularies |
| `web/js/main.js` | Code and translation files read as whole-file kinds through `proseDiff` |
| `web/js/prose-view.js` | Draws the `code` and `translations` documents: their classes and fold label |
| `web/js/diff-view.js` | The code line and its Show the code, the empty states, and the unreadable line |
| `web/css/app.css` | The two documents, the code line, and the key column |
| `web/test/fixtures/modes.json`, `web/test/fixtures/settings.json` | Rewritten by `make-fixtures` |

## Change surface

### The catalog

`ToolCatalog.tools` gains `Tool(id: "shownText", region: .fileViews)` and `Tool(id: "translationsView", region: .fileViews)`, after `slidesView` and before `sitePreview`. Product's defaults turn on every File views tool and Engineering's none, so both follow with no other change. `modes.json` stores only values that differ from the defaults, so nothing stored changes.

### Names and descriptions

- `TOOL_NAMES`: `shownText: 'Shown text'`, `translationsView: 'Translations view'`.
- `modes-model.js`:
  - `shownText`: "Code files as the text people see in them, such as messages, labels and buttons, with changes marked."
  - `translationsView`: "Translation files as their texts beside their keys, with changes marked."

### Kinds (`file-kinds.js`)

- **`Kind`** gains `'code'` and `'translations'`. `fileKind(change)` returns:
  - `code` when `languageOf(path)` gives a language;
  - `translations` when `translationFormat(path)` gives a format;
  - else by extension, as now.

  The path is the new one, or the old one for a deletion, as now. The two pure modules are the one source of these paths.
- **Switches:** `code` → `shownText`, `translations` → `translationsView`.
- **Text kinds:** both join them, so a file git reads as binary isn't offered either view.
- **Choosers:** `code: { off: 'code', on: 'text', title: 'codeTitle' }` and `translations: { off: 'lines', on: 'text', title: 'translationsTitle' }`.

### Words (`words.js`, both vocabularies)

| Key | Git terms | Plain words |
|---|---|---|
| `views.text` | Text | Text |
| `views.codeTitle` | Code files show this way in {mode} mode. | the same |
| `views.translationsTitle` | Translation files show this way in {mode} mode. | the same |
| `views.foldTexts` | {count} unchanged text / texts | the same |
| `shownText.codeLine` | {count} line / lines of code changed | the same |
| `shownText.showCode` | Show the diff | Show the code |
| `shownText.none` | No shown text in this file. | No text people see in this file. |
| `shownText.unchanged` | No shown text changed. | The text people see didn't change. |
| `translations.none` | No texts in this file. | the same |
| `translations.unchanged` | No text changed. | the same |
| `translations.unreadable` | This file can't be read as translations: {reason} in {side}, line {line}. Its diff shows. | the same |
| `translations.oldSide`, `translations.newSide` | as the Settings view's | the same |
| `translationReasons.<reason>` | each reason of step 3, such as `expectedSemicolon`: "a missing ; after an entry" | the same |

### Reading (`main.js`)

- **Whole-file kinds:** `WHOLE_FILE` gains `code` and `translations`, so their `fileDiff` and `uncommittedDiff` requests ask for `full`.
- **Size limits:** a code file renders when its whole-file patch is at most 1 MiB (`MAX_PROSE_SIZE`), and a translation file at most 4 MiB (`MAX_TABLE_SIZE`). Over the limit, its patch shows with hunks and the `tooLong` line, as documents do.
- **The view:**
  - `viewedDiff` gives `{ kind: 'prose', prose, docKind }`, with `docKind` `'code'` or `'translations'`, from `proseDiff(shown.file, kind, shown.change.path)`.
  - A translation file's `error` gives `{ kind: 'lines', unreadableTranslations: error }`, with its hunks loaded.
  - Neither kind has `loadImage`.
- Sections of the one scroll read the same way, through `loadSection`.

### The prose view (`prose-view.js`)

- **`show`** takes `docKind` `'code'` and `'translations'`.
- **Classes:** the code document's class is `prose-shown-text`, since a code block already uses `prose-code`. The translations document's is `prose-translations`.
- **Folds** read `views.foldTexts` for these two kinds, and `views.fold` for the others.

### The diff view (`diff-view.js`)

- **The code line:** a prose view of `docKind` `'code'` shows it first in its top area, before notes and comments.
  - It holds `shownText.codeLine`, counting the change's `added` plus `deleted` lines. The count is left out when either is null.
  - Its button, `shownText.showCode`, does what the chooser's other option does: `onChooseView(choice.tool, false)`, disabled while a choice is pending.
- **Empty states,** in place of the document, after the top area:
  - no items: `shownText.none`, or `translations.none`;
  - items, none `changed`, `added` or `removed`: `shownText.unchanged`, or `translations.unchanged`.

  Notes and comments placed at the top still show, as do the code line and the fallback lines.
- **Unreadable:** `view.unreadableTranslations` adds a fallback line, `translations.unreadable` filled with the side's word, the reason's text and the line, as `unreadableSettings` does.

### Styles (`app.css`)

- **The shown-text document:** each text block is set apart from the next, and code runs show as inline code.
- **The code line** sits as the Settings view's counts line does.
- **The translations table:** its first column is the key, in a code style, and the catalog's second column, the label, is muted.

## Verification

- **`swift test`:** `ModesTests` covers the catalog's order with the two tools after `slidesView`, Product's defaults holding them, Engineering's not, and the Settings reply's File views region listing them.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change. `app.json`, `app-notes.json` and every other set don't.
- **`node --test 'web/test/**/*.test.js'`:**
  - `file-kinds.test.js`:
    - `fileKind` for each code extension, `.strings`, `.xcstrings`, `res/values-de/strings.xml`, `res/values/colors.xml` (`other`), and a deleted file by its old path;
    - `viewTool` for both kinds;
    - `offersView` refusing binary for both;
    - `chooserState` for both kinds, in both vocabularies, with the tool on and off.
  - `tools.test.js` and `bridge.test.js`: the replies' tool lists with the two tools.
  - The rest pass unchanged.
- **Mock-mode review of `?mock=app&mode=product`,** at each commit of the `app` set:
  - **"Friendlier renewal reminder":**
    - `RenewalView.swift` shows the reminder and the alert's message with their words marked, the code line counting its lines, and no change on the `.bold()` line's text;
    - `RenewalScreen.kt`, `reminders.py` and `reminders.js` show their changed texts;
    - interpolations and `%@` show as code.
  - **"Add German translations":**
    - the added `de.lproj/Localizable.strings` and `values-de/strings.xml` show as plain tables of key and text;
    - `Localizable.xcstrings` shows its added `de` rows, with labels such as "de · plural · one", and its unchanged rows folded into "N unchanged texts".
  - **"Rename the quote button":** `Pricing.tsx` shows "Get a quote" changed to "See my price", and no class name. The catalog shows the key's removed and added rows.
  - **"Refactor the price calculation":** `api.ts` and `prices.py` say "The text people see didn't change." under their code lines.
  - **Show the code:** turns every code section into its line diff. The header's chooser shows Code, and choosing Text brings the texts back.
  - **Unchanged:** `colors.xml` and `README.md` show as before.
  - **Uncommitted changes:** the edited button text, and the untracked `ReminderWorker.kt` as added texts.
  - **Comments:**
    - selecting text in a code section and pressing Comment opens the editor with the quote;
    - pointing at a changed text shows Undo this and Keep this;
    - with Screenshots on, a comment shows Screenshot.
- **Mock-mode review of `?mock=app&on=shownText,translationsView`:** Engineering mode in git terms, in the diff pane. The chooser reads Diff and Text, Show the diff and the git-terms empty states show, and choosing Diff shows the line diff.
- **Mock-mode review of `?mock=book&mode=product`:** at "Speed up the build script", `build.js` says "No text people see in this file." The chapters show as before.

## Left for later

- **Placement:** notes and line comments under the text holding their line, else at the top. Until then, the prose view's nearest-block rule places them.
- The version summary's code and translation groups.
- The skill, `docs/settings.md`, README and the roadmap: step 5.
