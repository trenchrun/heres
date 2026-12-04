# Step 1 — "A Git client for macOS"

## Goal

Every place that describes the product calls Heres a Git client for macOS instead of a (history) viewer. Statements that read requests are read-only describe the boundary and stay.

## Files affected

| File | Change |
|---|---|
| `README.md` | Tagline (line 6): "A Git client for macOS." |
| `Sources/Heres/AboutPanel.swift` | Credits line: "A Git client for macOS" |
| `CLAUDE.md` | Opening sentence: "Heres is a lightweight Git client for macOS: …", keeping the rest of the paragraph |
| `skills/heres/SKILL.md` | Body's first sentence: "Heres is a Git client for macOS: the commit graph, …" |
| `skills/heres-links/SKILL.md` | "open in Heres, a Git client for macOS, unprompted" |
| `Sources/heres-cli/Hook.swift` | Both introductions: "from Heres, their Git client, with their prompt" |
| `Tests/CLITests/HookTests.swift` | The two expected introductions |
| `Sources/heres-cli/MCPTools.swift` | Instructions' opening: "Heres is a Git client for macOS: a commit graph, each commit's changed files and their diffs." |
| `Tests/CLITests/MCPToolsTests.swift` | The expected opening |
| `Sources/RepoBuilder/RepoBuilder.swift` | Type doc: "outside GitCore's typed requests and actions" in place of "outside GitCore's read-only boundary" |
| `feature-plans/public-release/step1.md` | `gh repo edit` description: "A Git client for macOS" |
| `feature-plans/public-release/step2.md` | Formula `desc "Lightweight Git client"`. It starts without an article, leaves out the formula's name and the platform, and has no trailing period, as `brew audit` asks |

## Change surface

- **Kept as they are:**
  - `resources/Info.plist`'s two `CFBundleTypeRole` `Viewer` values. They are the Launch Services role for opening folders and `heres://` links, not a description. `Editor` would claim to edit folders.
  - Doc comments saying read requests are read-only, such as `GitRequest`'s and `GitClient`'s.
- The new strings stay within the existing size checks: the skill caps in `SkillTests`, and the MCP instructions' and hook's limits.

## Verification

- `swift test --filter HookTests`, `swift test --filter MCPToolsTests` and `swift test --filter SkillTests` pass with the updated expectations.
- `git grep -n -i viewer -- . ':!feature-plans'` lists only the two `CFBundleTypeRole` lines and the `activateFileViewerSelecting` call.
- `git grep -n -i viewer -- feature-plans/public-release` lists nothing.
