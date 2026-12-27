# Step 5: the Quick Look button and window

## Goal

A Quick Look button in a file's header opens its versions side by side in macOS's own previews, where documents page, and video and sound play. The listed files have it, and so do Word documents, PowerPoint decks and Excel workbooks. Sound gets its view: its sizes, with a line pointing to the button.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | The `openQuickLook` request |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Its decoding |
| `Sources/Heres/QuickLookWindowController.swift` | New: the window |
| `Sources/Heres/Bridge.swift` | Copies the versions, and opens, replaces and closes the windows |
| `Sources/make-fixtures/main.swift` | Lists `openQuickLook` among the requests it doesn't record |
| `web/js/file-kinds.js`, `web/test/file-kinds.test.js` | Which files get the button; sound's switch and chooser |
| `web/js/diff-view.js`, `web/js/changes-scroll-view.js` | The button in the header |
| `web/js/main.js` | Sends the request; sound's view |
| `web/js/bridge.js` | The mock's answer |
| `web/js/words.js` | The button and the lines pointing to it |
| `docs/settings.md`, `docs/development.md` | The button and window; the mock's answer |
| `docs/modes-roadmap.md` | Quick Look's rows and rules |
| `CLAUDE.md` | The Heres line gains the window |

## Change surface

### The request

| Request | Params | Decoded as |
|---|---|---|
| `openQuickLook` | `{old, new}`, each null or `{hash?, path}` | `.openQuickLook(old: PreviewSource?, new: PreviewSource?)` |

```swift
/// A version of a file to preview: at a commit, or in the working tree when `commit` is nil.
public struct PreviewSource: Sendable, Equatable { public let commit: CommitHash?, path: RepoPath }
```

- Both null is refused. So is an old side without a `hash`, since only the new side can be the working file.
- The reply is `{}` once the window shows. A side that can't be copied fails with `previewUnavailable`:

  | Side | Message |
  |---|---|
  | absent | "“{name}” isn't there any more." |
  | too large | "“{name}” is over 100 MiB, too large for Quick Look." |
  | not a regular file | "“{name}” isn't a regular file." |

### The window

```swift
/// A version the window shows: its label, its copy and its size in bytes.
struct QuickLookPane { let label: String, copy: URL, size: Int }

/// A window with a file's versions side by side in macOS's Quick Look views.
@MainActor final class QuickLookWindowController: NSWindowController, NSWindowDelegate {
    /// `onClose` runs once the window has closed, with the copies it showed.
    init(name: String, panes: [QuickLookPane], onClose: @escaping ([URL]) -> Void)
    /// Shows other versions of the file in place of these, and returns the copies it stops showing.
    func replace(_ panes: [QuickLookPane]) -> [URL]
}
```

**States:**

| Panes | Shows |
|---|---|
| two | Before and After, in halves, with a divider that moves |
| one | Added or Removed, the whole width |

- Each pane has its label and size above a `QLPreviewView`. What macOS can't preview shows its icon, as in the Finder.
- `autostarts` is off, so video and sound wait for Play.
- The window is titled, resizable, 1000 × 700 at first, and has no restored state. Esc and ⌘W close it.
- `QLPreviewView.close()` runs before its copy is deleted.

**In `Bridge`:**

- One window per file, by the new side's path, or the old one's for a removed file. Pressing the button again replaces what it shows and brings it forward.
- Copies come from `PreviewCopies` and `copyFile`. When one side fails, the other's copy is deleted and no window opens.
- Each copy is deleted once no window shows it. The page's close closes its windows, and a copy finished after that opens none.

### The button

```js
/** Whether a file's header offers Quick Look, by `classify`'s result, in the window's tools. */
export function offersQuickLook(change, result, tools);
```

| Condition | Rule |
|---|---|
| The tool | on |
| The file | a new kind that `offersView` accepts, or `word`, `slides` or `spreadsheet` read as binary |

- It sits after the chooser, before Comment: "Quick Look", with the tooltip "Open both versions side by side", or "Open this file" for an added or removed one. The words are the same in both vocabularies.
- It shows whichever view the chooser has on, in the diff pane and in the one scroll's sections, and follows the tools as the chooser does.
- It's disabled until the reply. A failure shows its message as a notice.
- `main.js` sends the sides `imageSides` gives.

### Sound

- `sound` joins the other binary kinds: its switch is `quickLook`, and its chooser is Info or Details, and Preview.
- With the view on, no `filePreview` is requested. The file's sizes show with the line "Press Quick Look to hear this file."

### Words

- `noPicture`: "macOS has no picture of this file. Quick Look may still show it."
- `firstPage`: "The picture shows the first page only. Quick Look shows the others."

### Mock mode

`openQuickLook` answers `{}` and keeps its params in `heres.lastQuickLook`.

### `docs/modes-roadmap.md`

- **What changed:** the "Anything else, later" row becomes the listed files, as pictures macOS draws, with both versions in a Quick Look window.
- **Comments:** the Quick Look row loses "(later)".
- **Open:** the Quick Look entry goes.

## Verification

- `swift test --filter BridgeRequestTests`: both sides, one side, the working file as the new side, and each refusal.
- `node --test web/test/file-kinds.test.js`: the button for every kind above, with the tool on and off, with each view on and off, and never for a text `.key`, submodules, LFS pointers and nested repositories; sound's chooser.
- `scripts/build.sh debug` without new warnings.
- Mock-mode review:
  - `?mock=media&mode=product`: the button on every file, sound's view, the updated lines, and `heres.lastQuickLook` after a press;
  - `?mock=office&mode=product`: the button on Word documents and decks, not on PDFs;
  - `?mock=data&mode=product`: the button on the workbook only.
- A launch of the debug build, asked first, on a scratch repository in Product mode. It holds `MediaRepo`'s files, a Pages document of several pages, a Keynote deck and a video, each with two versions:
  - pictures show in the scroll, side by side and blended;
  - each file's window shows both versions; the Pages document pages, and the video and the jingle wait for Play;
  - a second press after an edit replaces the working side;
  - Esc closes the window, and closing the repository window closes the others;
  - `heres-previews-<process id>` is empty once every window is closed, and gone after quitting.
