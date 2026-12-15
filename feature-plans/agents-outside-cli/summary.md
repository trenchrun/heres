# Agents outside the CLI — plan summary

## Goal

Comments reach agents other than the Claude Code CLI, and their replies come back. When the user says "Check my Heres comments", any MCP agent reads the review, screenshots included. Heres offers that sentence to copy after each Send. The Claude desktop app's chat gets Heres' tools from `Heres.mcpb`, which Settings opens in the Claude app. An agent Heres can't reach gets the comments as a message to paste, with its screenshots. Without Claude Code's hooks, Plain status says when the folder last changed.

This is step 4, `agents-outside-cli`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`mcp-server`](../mcp-server/summary.md): the server, its tools, groups and instructions;
- [`review-comments`](../review-comments/summary.md) and [`rendered-comments`](../rendered-comments/summary.md): the review, its numbering and Sends, the comments' fields and screenshots;
- [`agent-commits`](../agent-commits/summary.md): the review instructions, and the server's rule by `clientInfo`;
- [`timeline`](../timeline/summary.md): Plain status;
- [`setup-without-terminal`](../setup-without-terminal/summary.md): Settings' Setup section, the assistant, and where Heres runs from.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Reviews without a project folder.** Claude's desktop app starts MCP servers with no project folder. Which repository `read_reviews` and `wait_for_review` use without `repo`:
  1. the default folder's repository, when the client isn't Claude's desktop app and that folder is in a repository or a history;
  2. otherwise, for `read_reviews`, the repository of the most recently focused Heres window whose review has the comments asked for: those without a reply, or any with `all`;
  3. otherwise, for `wait_for_review`, the next Send Review from any window.

  `heres review` and the other tools are unchanged.
- **"Check my Heres comments".** `read_reviews`' description says to call it when the user asks to check their Heres comments. The server's instructions say the same. The description carries it because Claude's desktop app is reported not to pass server instructions to the model ([anthropics/claude-code#43749](https://github.com/anthropics/claude-code/issues/43749)).
- **Claude's desktop app as a client,** known by `clientInfo.name` `claude-ai`:
  - It ends a tool call after 240 seconds, so its sessions get neither wait tool (`wait_for_selection`, `wait_for_review`). They read reviews when the user says so.
  - It has no channels, so its sessions get no push group (`take_send`) and no channel capability.
  - The review tools ignore its default folder, as rule 1 above says.
- **`read_screenshot`,** a new tool in the reviews group, for agents that can't read Heres' Application Support folder.
  - It takes a review's id and a comment's number, and returns that comment's screenshot as an MCP `image` block: a JPEG of at most 100,000 bytes (`AgentCosts.mcpScreenshotBytes`), under Claude's result cap of about 150,000 characters.
  - It reads only the path stored on that comment, and only when that path is a `<UUID>.png` file directly in the `screenshots` folder beside the state file.
  - Results gain content blocks: text, or text and an image.
- **Tell Claude.** After Send Review, the notice offers the sentence to copy:

  | Words | Notice | Action |
  |---|---|---|
  | Plain words | Comments sent. Tell Claude: “Check my Heres comments” | Copy |
  | Git terms | Review sent. Without Heres' hook, tell your agent: “Check my Heres comments” | Copy |

  Copy puts `Check my Heres comments` on the clipboard.
- **Copy as message,** a control on the review bar and Edit ▸ Copy Review as Message, while Reviews is on:
  - **What it copies:**
    - With drafts, it numbers them as Send does and keeps them as sent comments, without a Send. Neither the hook nor a wait delivers them. `read_reviews` lists them, so an MCP agent can reply by number.
    - Without drafts, it copies the sent comments that have no reply.
    - With an editor holding text, it refuses, as Send does.
  - **The message:** Markdown, built by a pure module. It opens with a request to make each change and say by number what was done, then the repository's review instructions when its mode turns any on. Each comment follows by number, with:
    - its place: the commit and its subject, a range, or the uncommitted changes;
    - its file, lines and side, page, quote and element;
    - at most 20 of its diff lines, in a fenced block;
    - "Screenshot <k>", counted in message order;
    - its text.
  - **Copy Screenshots.** When the message names screenshots, the notice offers Copy Screenshots. It puts their PNG files on the clipboard as file URLs, in message order, as Finder copies files, to paste as attachments. The app copies only paths in the window's screenshot ledger.
  - **The review instructions in the page.** The review sentences move from the CLI to GitCore. The window's `mode` reply carries the repository's `reviewInstructions`, so the message and the agents' JSON share one text.
- **Plain status from file activity.** With Plain status on and no session status for the shown folder, the toolbar says "Website changed 2 min ago" (or "just now"), from the folder's last activity: the later of HEAD's commit time and its changed files' newest modification time. The sentence shows only for activity within the last hour. A new read-only bridge request, `activity`, gives it, with the overview's existing reads.
- **`Heres.mcpb`,** built into `Contents/Resources` from a new `mcpb/` folder:
  - `manifest.json`, manifest version 0.3, `binary` server, macOS only. Its command is `/bin/bash` with the bundled script, so it doesn't depend on Claude keeping the script's executable bit.
  - `server/heres-mcp` runs `heres mcp` from `~/Applications/Heres.app`, else `/Applications/Heres.app`. With neither, it prints an error naming both.
  - Its version is the app's, which `scripts/bump-version.sh` sets.
- **Add to Claude App.** Settings' Setup section, and the assistant's Claude Code step, gain a Claude app row:

  | State | Shows |
  |---|---|
  | The Claude app isn't installed | "Install the Claude app to use Heres in its chat." |
  | Heres runs from outside `~/Applications` and `/Applications` | Move Heres to Applications to add it |
  | Otherwise | Add to Claude App…, which opens `Heres.mcpb` with the Claude app. Claude's own window asks before installing it |

  Heres doesn't track whether the extension is installed: Claude's extensions folder isn't documented.
- **The tests with Claude's desktop app,** in the last step, asked first, once the user has installed the app:
  - the roadmap's test 3: `Heres.mcpb` in Claude chat, end to end;
  - test 2: a scratch plugin uploaded on claude.ai, in a Cowork task;
  - whether `Heres.mcpb`'s tools reach a Cowork task;
  - test 1: the plugin in the Code tab;
  - the desktop app's `clientInfo.name`;
  - pasting the message and the screenshots into the Claude app's chat, the Code tab and claude.ai in a browser.

  The results go into the roadmap's table and Open, `docs/settings.md`, `docs/claude-code.md`, `docs/mcp.md` and README. A failed test is recorded, and the docs claim no support for it.
- **Docs:**
  - `docs/mcp.md`: reviews without a project folder, the desktop app's rules, `read_screenshot`, and the Claude app;
  - `docs/cli.md`: Copy as message, Copy Screenshots and Tell Claude;
  - `docs/settings.md`: Plain status from activity, and the Claude app row;
  - `docs/development.md`: `mcpb/`, and the mock parameters;
  - `docs/claude-code.md`: the Code tab, from test 1;
  - README: Works with Claude Code becomes Works with Claude;
  - `docs/modes-roadmap.md`: the tests' results, the facts below, and the cloud setup message moved to `draft-status`;
  - `CLAUDE.md`: the build command, Architecture's GitCore, Heres, heres-cli and `mcpb/` lines, and the rule on what the app runs, which gains opening `Heres.mcpb` with the Claude app.

  Approving this plan approves the `CLAUDE.md` edits.

## Out of scope

- Shipping a Cowork plugin: a claude.ai upload, or a marketplace claude.ai can read. If test 2 passes, the roadmap gains a step for it.
- The instructions in a cloud repository's CLAUDE.md, the setup message for cloud sessions, and replies by commit trailer: `draft-status`.
- Deep links (`claude://code/new?q=…`, `claude://cowork/new?q=…`) that start a new desktop session with the message filled in.
- One paste of the text and the images together.
- File activity on the timeline's track headers and in the drafts popover.
- Changing files from Claude chat, which needs file tools of its own.
- Knowing whether the extension is installed in Claude, and signing `Heres.mcpb`.
- `heres review` without a repository, and the other MCP tools without `repo`.
- Comments on a whole version, and the mailbox relay.

## Approach

- **heres-cli.**
  - The server records the client at `initialize` and gives it to each call. The review tools pick their repository by the rule above.
  - `read_screenshot` reads the comment's PNG and encodes the JPEG with ImageIO.
  - `MCPCallOutcome` carries content blocks.
- **GitCore** holds the review sentences, which the CLI and the window's `mode` reply share, and the `activity` read.
- **Pure modules:**
  - `review-message.js`: which comments a copy takes, and the message;
  - `agent-status.js`: the activity sentence.
- **The app:**
  - the `copyScreenshots` and `activity` requests, and the ledger's read without forgetting;
  - the Edit menu item;
  - the Claude app's state and `addToClaudeApp` in the Settings bridge.
- **Build.** `scripts/build.sh` zips `mcpb/` and the plugin's icon into `Heres.mcpb` with `/usr/bin/zip`, before signing.
- **Contracts** are in the steps:
  - the review tools' repository rule, and `read_screenshot`;
  - the `mode` reply's `reviewInstructions`;
  - `copyScreenshots`, `activity`, the `setup` reply's `claudeApp`, and `addToClaudeApp`;
  - the manifest and the script.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime, unchanged. No new git command.

- **System frameworks:**
  - ImageIO in the CLI, for `read_screenshot`'s JPEG;
  - `NSPasteboard.writeObjects` with file URLs;
  - `NSWorkspace.urlForApplication(withBundleIdentifier:)` and `open(_:withApplicationAt:configuration:)`, macOS 10.15.
- **Build:** `/usr/bin/zip`, which ships with macOS.
- **The MCPB format,** manifest version 0.3 ([github.com/modelcontextprotocol/mcpb](https://github.com/modelcontextprotocol/mcpb), `MANIFEST.md`, `src/node/validate.ts`):
  - Required fields: `manifest_version`, `name`, `version`, `description`, `author.name`, and `server` with `type`, `entry_point` and `mcp_config`.
  - `mcpb validate` checks that `entry_point` exists and, for `binary`, is executable, but not `mcp_config.command`.
  - `${__dirname}` is the unpacked folder.
  - A `.mcpb` is a zip with `manifest.json` at its root.
- **Claude's documentation, December 2026** (`claude.com/docs`: `connectors/building`, `connectors/building/mcpb`, `connectors/custom/desktop-extensions`, `plugins/platform-support`, `cowork/safety`; `support.claude.com` 14729294):
  - Claude and its desktop app end a tool call after 240 seconds. They cap a tool result at about 150,000 characters, and take image results.
  - The directory no longer lists `.mcpb` extensions, but a user can still install one by opening it.
  - Chat ignores a plugin's local MCP servers and hooks.
  - Cowork loads a plugin's hooks. It loads its local MCP servers only "when the Cowork session runs on your computer", and new Cowork tasks run in the cloud by default.
  - Plugins reach Cowork only through the claude.ai account: a marketplace added there, or a zip upload.
  - Deep links open a new desktop or Cowork session with a prompt filled in, not sent. Nothing documented puts a message into a running one.
- **The Claude desktop app** is needed for step 7's tests. It isn't installed on the planning Mac.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Claude's desktop app's `clientInfo.name` | `claude-ai`, the name its initialize requests are known to carry. It isn't documented, so step 7 reads it from Claude's MCP log | Another name: the constant changes |
| Does Claude run a `binary` server whose command is `/bin/bash`? | Yes: the validators don't check the command | Claude refusing it: the command becomes the script itself, executable |
| The server process's folder in Claude | Unknown, so the desktop app's default folder is ignored | — |
| Does Claude's desktop app pass server instructions? | Assumed not; the tool's description carries the sentence | — |
| Do progress notifications extend the 240-second limit? | Assumed not; the desktop app gets no wait tools | Documented support: list them again |
| The Claude app's bundle identifier | `com.anthropic.claudefordesktop`; step 7 checks it | Another identifier: the constant changes |
| Where the bundle's script looks | `~/Applications` first, then `/Applications`, so tests can put a fake app first | — |
| Does pasting file URLs into the Claude app attach them? | Yes, as files copied in Finder do; step 7 checks | A target that ignores them: its docs say to drag the files |
| The activity sentence's window | One hour: older changes aren't news | — |
| Size of `read_screenshot`'s image | 100,000 bytes of JPEG: a quarter under the result cap after base64 | — |
| Does Cowork reach the extension or a plugin? | Tested in step 7 and recorded | Test 2 passing: a roadmap step ships a Cowork plugin |

## Risk and rollback

- **Blast radius:**
  - the MCP server's tool list and results for every client;
  - the review bar, the Edit menu, and Send Review's notice;
  - the toolbar's Plain status;
  - the Settings page and the assistant;
  - the build script, the bundle and the version bump.
- **Read-only guarantee:** unchanged. `activity` runs the overview's existing reads, `status` with `GIT_OPTIONAL_LOCKS=0`, for the shown worktree. No git command is added.
- **New writes:**
  - The clipboard, only from Copy as message, Copy Screenshots and Copy.
  - Copy as message writes the numbered comments to the state file through `setReview`, as Send does, without a Send.
  - Add to Claude App opens a file in another app. Claude asks the user before installing.
- **Stored data:** none added. The state file's format is unchanged. No `UserDefaults` key.
- **What could break:**
  - **Claude Code's sessions.** The client rules must leave Claude Code's tools and push as they are. Tests assert its tool list and the read rules with a project folder.
  - **The context budget.** `read_screenshot` and the new sentences must fit the reviews group's cap (`AgentCosts.mcpToolGroup`) and the instructions' cap. Tests check both. When they don't fit, the existing texts get shorter; the caps stay.
  - **Reading files.** A crafted state file could name any path as a screenshot. `read_screenshot` reads only `<UUID>.png` directly in Heres' screenshots folder, not through a link. A test covers each refusal.
  - **A copied review read by a local agent.** Comments copied for a cloud agent show as unreplied to `read_reviews`, so a local agent asked to check comments could act on them too. That is what counting them as sent means.
  - **Engineering parity.** Send Review's notice text changes in both modes. Copy as message is added in both. Nothing else in Engineering changes.
  - **The bundle in the app.** A zip in `Resources` is sealed by the app's signature. Step 5 checks `codesign --verify --deep --strict`.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. An extension already installed in Claude keeps running the script, which runs `heres mcp` from the app. Without a matching app it fails with its message, and the user removes it in Claude's Settings ▸ Extensions.

## Step index

Expected size: about 3,000 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | MCP for agents outside Claude Code: the review tools' repository rule; Claude's desktop app as a client; the "Check my Heres comments" sentence; `read_screenshot` and content blocks; `docs/mcp.md`, `CLAUDE.md`'s heres-cli line | — | `swift test` (the rule's cases, the desktop app's tools and capabilities, Claude Code's unchanged, `read_screenshot`'s image, size and refusals, the caps) |
| 2 | The message model: the review sentences in GitCore; `reviewInstructions` in the `mode` reply; `review-message.js`; the re-recorded `mode` replies | — | `swift test` (the sentences' home, the reply); `node --test` (the copy's comments, the message for each kind of comment, cuts and screenshots); `swift run make-fixtures` |
| 3 | Copy as message, Copy Screenshots and Tell Claude in the window: the review bar, Edit ▸ Copy Review as Message, `copyScreenshots`, the notices; `docs/cli.md`, `CLAUDE.md`'s Heres line | 2 | `swift test` (the request, the ledger's read, the menu's tool); `node --test`; mock-mode review of `?mock=website&mode=product` and `?mock`; launch, asked first: the clipboard after each copy |
| 4 | Plain status from file activity: the `activity` read and request, the sentence, its refresh; `docs/settings.md`, `docs/development.md`, `CLAUDE.md`'s GitCore line | — | `swift test` (activity on scratch repos); `node --test` (the sentence's cases); mock-mode review of `?mock=website&mode=product&activity=120` |
| 5 | `Heres.mcpb`: `mcpb/`, the build and the version bump; `docs/mcp.md`, `docs/development.md`, `CLAUDE.md` | — | `swift test` (the manifest, its version, the script with a fake app and without one); `scripts/build.sh debug`; `zipinfo` and `codesign --verify --deep --strict`; the unpacked script answering `initialize` |
| 6 | Add to Claude App: the `setup` reply's `claudeApp`, `addToClaudeApp`, the row in Settings and the assistant; `docs/settings.md`, `docs/development.md`, `CLAUDE.md`'s Heres line and rule | 5 | `swift test` (the state's cases, the request, the bridge with fake services); `node --test` (the reply's check, the row in each state and vocabulary, the assistant's step); `scripts/build.sh debug`; mock-mode review of `settings.html?mock` and `setup.html?mock` in each Claude app state |
| 7 | The tests with Claude's desktop app: tests 1 to 3, Cowork's reach, the client name, the pastes; their results in the roadmap, `docs/settings.md`, `docs/claude-code.md`, `docs/mcp.md` and README; a default fixed only where a test shows it wrong | 1, 3, 4, 6 | asked first, with the Claude desktop app installed by the user: each observation recorded; `swift test` and `scripts/build.sh debug` when a default changed |
