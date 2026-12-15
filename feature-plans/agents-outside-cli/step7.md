# Step 7 — The tests with Claude's desktop app

## Goal

Settle what works outside the Claude Code CLI by running it in Claude's desktop app:

- the roadmap's Open tests 1, 2 and 3;
- whether `Heres.mcpb` reaches Cowork;
- the desktop app's client name;
- pasting the message and its screenshots.

The roadmap and the docs then say what works, and claim nothing a test didn't show. A failed test is recorded, not redesigned here.

## Files affected

- `docs/modes-roadmap.md`:
  - Agents outside the Claude Code CLI: the table's Code tab, Cowork and Claude chat rows, from the results and from the facts in the summary's Dependencies;
  - the sentence on putting a message into a session, which gains the deep links;
  - Open: the tests that passed leave the list, and a failed one stays with its result;
  - Order: step 8, `draft-status`, gains "the setup message for cloud sessions";
  - Order: if test 2 passes, a new step to ship a Cowork plugin.
- `docs/settings.md`: the Code tab sentence under Setup, from test 1.
- `docs/claude-code.md`: the Code tab, from test 1.
- `docs/mcp.md`: the Claude app section, with Settings' Add to Claude App…, and what works in Claude chat and Cowork.
- README: Works with Claude Code becomes Works with Claude: the Code tab as test 1 found, the Claude app's chat, and Copy as message for any other agent.
- Only when a test shows the default was wrong, with their tests:
  - `Sources/heres-cli/MCPServer.swift`: `claudeDesktopClient`;
  - `Sources/Heres/SetupChecks.swift`: `ClaudeAppState.bundleIdentifier`;
  - `mcpb/manifest.json`: the command becomes `${__dirname}/server/heres-mcp`.

## Change surface

No new code. The session below is the step's work. Each item is asked first, and each records what was seen.

**Before:**

- The user installs Claude's desktop app and signs in.
- Asked first: install this branch's build with `scripts/install.sh`, which replaces `~/Applications/Heres.app`.
- A scratch copy of the website repository, with Product mode, Website preview and Screenshots on.

**1. Test 3: `Heres.mcpb` in Claude chat.**

1. In Heres, use Settings ▸ Setup ▸ Add to Claude App… and install from Claude's window.
2. From the server's log in `~/Library/Logs/Claude`, record:
   - the `initialize` request's `clientInfo.name`;
   - whether the server started with `/bin/bash`;
   - that `tools/list` has no wait tools.
3. In the scratch repository, pin an element, comment on it, and use Send Review. Then in a new Claude chat, write "Check my Heres comments". Record:
   - whether Claude calls `read_reviews` without `repo`, and gets the review;
   - whether it calls `read_screenshot` and describes the image;
   - whether a reply it gives with `reply_to_review` shows on the card.

**2. Cowork and `Heres.mcpb`.**

- Start a Cowork task with the scratch folder, and write "Check my Heres comments".
- Record whether Heres' tools are listed, and whether the task ran on the Mac or in the cloud.
- If the task can edit the files, record whether Plain status shows the folder's activity.

**3. Test 2: a Cowork plugin.**

1. Build a scratch plugin zip in the scratchpad from `plugin/`. Its `scripts/heres.sh` runs `heres` from `~/Applications/Heres.app`, else `/Applications/Heres.app`, as the bundle's script does.
2. Asked first, since it changes the user's claude.ai account: upload it in Customize ▸ Plugins ▸ Upload.
3. In a Cowork task with the scratch folder, record:
   - whether Heres shows the session's status, which needs the hooks;
   - whether a Send Review arrives with the next prompt;
   - whether its MCP tools load.
4. Remove the plugin from the account.

**4. Test 1: the plugin in the Code tab.**

1. With the plugin connected through Settings' Connect…, start a local Code tab session in the scratch folder. Record:
   - whether Heres shows its status;
   - whether a Send Review arrives with the next prompt;
   - whether "Check my Heres comments" reads it.
2. Record the Code tab's Claude Code version.

**5. Pastes.**

Use Copy as Message on a review with a screenshot, then Copy Screenshots. Paste both into:

- a Claude chat;
- a Code tab session;
- claude.ai in a browser.

Record whether the text arrives as text, and the screenshot as an attachment.

**6. After:**

- Remove the scratch repository.
- Ask whether to keep or remove the Claude extension.
- Ask whether to restore the user's previous Heres.

## Verification

- Each item above has its observation written into `docs/modes-roadmap.md`: Open, or the table.
- `docs/settings.md`, `docs/claude-code.md`, `docs/mcp.md` and README claim support only where an item passed.
- When a default changed, `swift test` passes with its test updated, and `scripts/build.sh debug` builds.
- `git diff` touches no code beyond the three defaults above.
