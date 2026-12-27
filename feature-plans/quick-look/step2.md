# Step 2: the `media` fixture set

## Goal

A scripted repository holds files that macOS previews: a pet insurance team's launch material, edited by its owner and by Claude. `make-fixtures` records it as `?mock=media`, with macOS's picture of every version. Nothing renders differently yet: binary files show their sizes, and RTF its line diff.

## Files affected

| File | Change |
|---|---|
| `Sources/RepoBuilder/MediaParts.swift` | New: writes small RTF, Photoshop, WAV and STL files |
| `Sources/RepoBuilder/MediaRepo.swift` | New: the `media` history and its uncommitted changes |
| `Sources/make-fixtures/main.swift` | `FileKind` gains `preview`; `recordMedia()`; `mediaNotes(hash:)`; the run records the set |
| `web/test/fixtures/media.json`, `media-notes.json` | New, generated |
| `docs/development.md` | The `media` set, and that its pictures come from macOS |

## Change surface

### `MediaParts.swift`

Internal to `RepoBuilder`. Each writer holds no dates or ids, so the same description gives the same bytes.

| Writer | Writes |
|---|---|
| RTF | paragraphs in Helvetica, as ASCII text |
| Photoshop | a flat 480 × 320 RGB image of one circle on a plain background, uncompressed, with an optional caption in its metadata |
| WAV | mono 8-bit silence at 8 kHz, by its length |
| STL | a binary solid of a few triangles |

Git reads the last three as binary, from the NUL bytes in their headers.

### `MediaRepo.swift`

```swift
/// The repo the `media` web fixtures are recorded from: a pet insurance team's launch material, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum MediaRepo {
    public static func make() throws -> RepoBuilder
}
```

The author, the Claude trailer and the working files' fixed modification time are as `OfficeRepo`'s.

**History:**

| Subject | Author | Changes | Shows |
|---|---|---|---|
| Add the launch material | owner | adds `launch/brief.rtf`, `launch/terms.rtf`, `art/badge.psd`, `art/logo.sketch`, `sound/jingle.wav`, `print/tag.stl` | added files |
| Cover cats up to 15 | Claude | `launch/brief.rtf` | a changed first page |
| Pay claims within 5 days | Claude | the last clause of `launch/terms.rtf`, past its first page | first pages that look the same |
| Bigger badge | owner | `art/badge.psd`, `art/logo.sketch` | changed artwork, and a file macOS can't draw |
| Credit the badge's artist | Claude | the caption of `art/badge.psd` | pictures that look the same |
| Shorter jingle | owner | `sound/jingle.wav` | a changed sound |
| Drop the pet tag | owner | deletes `print/tag.stl` | a removed file |

- **Uncommitted:** an edit to `launch/brief.rtf`, and a new `art/badge-dog.psd`.
- `launch/terms.rtf` has 60 clauses, over two pages.
- `art/logo.sketch` is a few bytes that no app reads.

### `make-fixtures`

- `FileKind` gains `preview`, for the summary's extensions except sound's, and its `Read` gains `picture`: a `filePreview` for each side the change has, uncommitted files included.
- The recorder's reader draws within 600 × 600 pixels, which keeps the set small. Mock mode replays the pictures as recorded.
- `mediaNotes(hash:)`: one note on the brief's changed line and one on the badge's file, for `?notes`.

## Verification

- `swift run make-fixtures`, twice:
  - `media.json` is the same both times, and under 500 KB;
  - the earlier sets are unchanged;
  - both sides of "Pay claims within 5 days" and of "Credit the badge's artist" have equal pictures, and both sides of "Bigger badge"'s `art/badge.psd` have different ones;
  - `art/logo.sketch` is `noPicture`.
- `node --test 'web/test/**/*.test.js'`.
- Mock-mode review of `?mock=media` and `?mock=media&notes`: the history and changes show, with sizes for binary files.
