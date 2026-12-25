# Step 7: The setup message

## Goal

Settings offers a message to paste into a cloud session, which has the agent add Heres' section to the repository's `CLAUDE.md`. A real cloud session then checks the whole path.

## Files affected

- `Sources/GitCore/CloudSetup.swift`, new: the section and the message.
- `Sources/GitCore/AgentSettings.swift`: the cap, `AgentCosts.cloudSection`, 600 characters.
- `Sources/Heres/SettingsBridge.swift`: `cloud` in the `setup` reply.
- `web/js/setup-model.js`, `web/js/words.js`, `web/js/settings.js`: the row and its copy.
- `web/js/bridge.js`: the mock's `setup` reply.
- Tests: `CloudSetupTests` (new), `SettingsBridgeTests`, `setup-model.test.js`, `bridge.test.js`.
- `docs/settings.md`, `docs/claude-code.md`, `docs/modes-roadmap.md`, README.

## Change surface

**The message,** a decision:

> Add the section below to this repository's CLAUDE.md, creating the file if there is none and leaving the rest of it as it is. If it already has a "Cloud sessions" section, replace that one. Change nothing else, then commit and push it.

The section follows, as the summary's Texts gives it, in a fenced `markdown` block.

```swift
public enum CloudSetup {
    public static let section: String
    public static let message: String
}
```

**Reply.** `setup` gains `cloud: {message: string, tokens: number}`. `tokens` is the cap divided by `charactersPerToken`. `parseSetupReply` checks both.

**The row,** `cloud`, after the Claude app row in Settings. The assistant doesn't show it. It has one state:

- Title: Claude in the cloud.
- Detail: "Paste this message into a cloud session, once per repository. Claude then saves a version after each task there, described in plain words. It works for new sessions once that draft is combined into the main version." In git terms: "Paste this message into a cloud session, once per repository, to add a section to its CLAUDE.md. New sessions follow it once that branch is merged."
- Cost: "Costs about 150 tokens in every Claude Code session in that repository, for everyone who uses it.", from `tokens`.
- Button: Copy Setup Message, which reads Copied for the time other copies do. A failure shows under the row, as the others' do.

**The roadmap.** Setup, Cloud sessions and Agents outside the CLI say what the message adds. The hooks, and the script the claude.ai environment runs, move to `mailbox-relay`'s row. The trailer example gains its review code. The cloud facts in the summary's Dependencies replace what they correct. The run marks the step's status as earlier steps' runs did.

## Verified by

- `swift test --filter CloudSetupTests` and `SettingsBridgeTests`: the section within its cap and inside the message, and the reply.
- `node --test` on `setup-model.test.js` and `bridge.test.js`: the reply's check, the row in both vocabularies, the assistant without it.
- `scripts/build.sh debug`.
- Mock-mode review of `settings.html?mock` in both default modes.
- **The cloud test,** asked first. It needs one launch of the app, the user's Claude account, and a private scratch GitHub repository holding a small static site, which the user creates or approves. No project data goes into it.
  1. Paste the setup message into a cloud session. Check that only `CLAUDE.md` changed, then merge it.
  2. Start a new session and ask for a page. Record the branch's name, the commit's author and message, and whether it pushed unasked.
  3. Fetch in Heres. Check the draft's name, its status and its preview.
  4. Comment twice, Copy as Message, and paste it into the session. Fetch, and check both replies on their comments and on the version's card.
  5. Merge on GitHub by squash, fetch, and check that the draft's track goes and New online shows.

  Results go into the roadmap's table. A text that a session doesn't follow is reworded within its cap and tried once more; if it still fails, the docs claim no support for it and the run reports it.
