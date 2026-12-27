# Step 3: the tool, kinds and summaries

## Goal

Heres knows the listed files by kind. The summary line names them by group, such as "badge replaced" or "2 videos added", instead of counting them as other files. The Quick Look switch is in the catalog and in Settings, off in both modes until step 4 gives it a view.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | The `quickLook` tool, off in both modes |
| `Tests/GitCoreTests/ModesTests.swift` | Its id, region and defaults |
| `web/js/file-kinds.js` | The nine kinds |
| `web/js/changes-summary.js` | Their groups, two of them new |
| `web/js/words.js` | The new groups' phrases, in both vocabularies |
| `web/js/tools.js`, `web/js/modes-model.js` | The tool's name and description |
| `web/test/file-kinds.test.js`, `changes-summary.test.js`, `tools.test.js`, `modes-model.test.js` | The rules above |
| `web/test/fixtures/modes.json` | Regenerated |
| `docs/settings.md` | The switch |

## Change surface

### Catalog

- `Tool(id: "quickLook", region: .fileViews)`, after `translationsView`.
- Product's defaults leave it out until step 4.
- **Name:** Quick Look.
- **Description:** "Documents, artwork, video and other files Heres has no view for, as the pictures macOS draws of them, side by side or blended."

### Kinds

`Kind` gains `richText`, `document`, `deck`, `sheet`, `artwork`, `video`, `sound`, `model` and `font`, with the extensions in [the summary's table](summary.md#scope). `viewTool` stays null for them, so no header offers a chooser yet.

### Summaries

| Kinds | Group | Named or counted |
|---|---|---|
| `richText`, `document` | `documents` | as today |
| `deck` | `presentations` | as today |
| `sheet` | `tables` | as today |
| `artwork` | `images` | as today, "replaced" for a single changed one included |
| `video` | `videos`, new, after images | counted: "{count} videos {status}" |
| `sound` | `sounds`, new, after videos | counted: "{count} sounds {status}" |
| `model`, `font` | `otherFiles` | as today, with their extensions |

A single video or sound shows its name without its extension, as an image does: "jingle changed".

## Verification

- `swift test --filter ModesTests`: the id, its region and place, and that it's off in both modes.
- `node --test` on the four test files:
  - every listed extension gives its kind, in upper case too, and earlier extensions keep theirs;
  - no chooser for the new kinds;
  - the two new groups' phrases for one, two and mixed files, in both vocabularies, and their place in a joined line.
- `swift run make-fixtures`: only `modes.json` changes.
- Mock-mode review:
  - `settings.html?mock`: the switch in both modes, off;
  - `?mock=media&mode=product`: the summary line of each version.
