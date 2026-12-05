# Step 1: Product README and docs

## Goal

The README reads as a short product page for a stranger: what Heres is, what it looks like, how to get it and where to read more. The full reference moves into `docs/`, unchanged in substance. Everything that pointed at a README section points at its doc. New screenshots show the app as `main` is now. The plans gain a README that frames them as design records.

**Run** through `run-plan` with `--launch`, or attended: capturing the screenshots launches the app.

## Files affected

- `README.md`: rewritten as the product page.
- `docs/cli.md`, `docs/claude-code.md`, `docs/mcp.md`, `docs/agent-commits.md`, `docs/settings.md`, `docs/install.md`, `docs/development.md` (new).
- `branding/screenshots/`: `light.png` and `dark.png` (hero), plus `notes-{light,dark}.png`, `worktrees-{light,dark}.png` and `review-{light,dark}.png` (new). The current `dark.png` is replaced.
- `branding/README.md`: the screenshots row.
- References to README sections:
  - `Sources/heres-cli/CLI.swift`: the usage text of `heres hook` and `heres mcp`.
  - `web/js/settings-model.js`, `web/test/settings-model.test.js`: the Settings page's "set up by hand from the README".
  - `scripts/install.sh`: the migration link.
  - `plugin/README.md`: the install link.
  - `Tests/CLITests/PluginTests.swift`: reads the hook JSON block from `docs/claude-code.md`.
  - Any CLI test that asserts the changed usage lines.
- `feature-plans/README.md` (new).
- `CLAUDE.md`, as approved with the plan.

## Change surface

**`README.md`,** in this order and about 60 to 90 lines:
1. The wordmark `<picture>` header, as now.
2. One-line pitch, such as "A lightweight Git client for macOS, made for working beside AI coding agents." Then the etymology line.
3. The hero screenshot: a `<picture>` pairing `light.png` and `dark.png`.
4. **Features,** five or six bullets of one line each:
   - the commit graph with branch lanes and merges, and word-level diffs;
   - the uncommitted changes, live;
   - the worktree overview of parallel agents' worktrees, with cleanup;
   - agent commits marked and filterable;
   - an agent walks you through changes with notes in Heres, and takes your review comments;
   - it writes to a repo only when you click.

   The three feature screenshots follow as a row or below their bullets, each a `<picture>` in both appearances.
5. **Install:** requirements (macOS 14 or later, Apple Silicon, git 2.36 or later) and the build-from-source commands, linking `docs/install.md`. Step 4 puts Homebrew first.
6. **Quick start,** three lines: `heres .` in a repo, `heres diff` for uncommitted changes, `heres --commit <rev>`.
7. **Works with Claude Code:** two sentences and the two `/plugin` commands, linking `docs/claude-code.md` and `docs/mcp.md`.
8. **Privacy:** Heres has no telemetry and no accounts. It contacts a remote only through git, when you Fetch or Pull and once when a window opens. Verified in this step: no networking API in `Sources/` beyond the `heres://` scheme handler.
9. **Documentation:** a list linking each doc with a one-line description, and `CONTRIBUTING.md` (step 2).
10. **Support** (Sponsors) and **License,** with the Git trademark line, as now.

**`docs/`.** Each doc is the README's current section, moved with its subsections. The text stays except for what the move needs: headings one level up, links between sections becoming links between docs, and one opening sentence per doc.

| Doc | Current README sections |
|---|---|
| `cli.md` | Usage |
| `claude-code.md` | Claude Code plugin (with Migrating and Uninstalling), Without the plugin, Claude Code hooks, Agent status |
| `mcp.md` | MCP server, Push |
| `agent-commits.md` | Agent commits |
| `settings.md` | Settings |
| `install.md` | Build from source, `install.sh`, and the runtime git requirement |
| `development.md` | Development, with a pointer to `CLAUDE.md` for the architecture and to `feature-plans/README.md` |

Any README sentence not in the new README is in a doc.

**References,** each pointing to the doc and its anchor where it named a section:
- `heres hook`'s usage text says "the events docs/claude-code.md lists" and "docs/claude-code.md shows how to set it up". `heres mcp`'s says "docs/mcp.md shows how to add it". The usage text stays within its current line widths.
- The Settings page says "or those set up by hand from docs/claude-code.md". Its test changes with it.
- `install.sh` prints `$root/docs/claude-code.md#migrating-from-the-hand-added-setup`.
- `plugin/README.md` links `../docs/claude-code.md#claude-code-plugin`.
- `PluginTests` reads `docs/claude-code.md` where it read `README.md`; its assertions don't change.

**Screenshots:**
- Captured from the real app as `feature-plans/rebrand/step3.md` describes:
  - the window alone with `screencapture -o -l <windowID>`;
  - dark through `-AppleInterfaceStyle Dark` or the system appearance.
- **Hero:** the Heres repo itself at `main`, a window of about 1440×900 points, a commit selected with a readable word-level diff. Resized to 1600 px wide.
- **Feature shots,** cropped to the part they show and resized to 1200 px wide:
  - **notes:** a note set walking through a range, posted with `heres notes`, the second note shown;
  - **worktrees:** the worktree overview popover on a scratchpad clone of the Heres repo with two linked worktrees holding work;
  - **review:** review comments on a diff, with a reply shown on one.

  Their scratch repos and note sets are built in the scratchpad. Nothing personal appears beyond the credited name.
- Each file stays under about 1 MB.

**`feature-plans/README.md`,** about ten lines:
- The plans are design records: one folder per feature, with a `summary.md` and one `step<n>.md` per step.
- Each was true when written. The code, `docs/` and `CLAUDE.md` describe the current state.
- They were written and run with Claude Code through the `plan-feature` and `run-plan` skills from `claude-tools` (linked).
- Contributors don't need a plan for a pull request.

**`CLAUDE.md`:**
- Project: plans live in `feature-plans/` as public design records. User docs live in `docs/`, and the README is the product page.
- Commands, `run-plan`: "(claude-tools, github.com/trenchrun/claude-tools; optional for contributors)", or without the link if it is still private.
- Guidelines: "a decision recorded here, in the README or in `docs/`".

## Verification

1. `swift test` and `node --test 'web/test/**/*.test.js'` pass.
2. Coverage: each `##` and `###` heading of the old README maps to a doc heading, listed in the step's report. A sentence-level spot check of each doc against the old README finds nothing dropped.
3. Links: every relative link and image path in `README.md`, `docs/`, `plugin/README.md` and `feature-plans/README.md` resolves, and every `#anchor` matches a heading. Checked with a scratchpad script.
4. `grep -rn "README" Sources web/js scripts plugin` finds no reference to a section that moved.
5. After `scripts/build.sh debug`, bad usage of `build/Heres.app/Contents/Helpers/heres` prints the new usage lines and exits 2, without launching the app.
6. Launch, asked first unless `--launch` approves it: the screenshots are captured. The user reviews them.
7. The user reviews the README and the `docs/` diff before the step's pull request merges.
