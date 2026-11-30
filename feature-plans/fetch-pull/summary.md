# Fetch and pull — plan summary

## Goal

Bring in remote changes without leaving gitview: a Fetch action that updates remote-tracking branches and tags, and a Pull action that fast-forwards the checked-out branch to its upstream. The toolbar shows where the checked-out branch stands against its upstream. Everything else stays read-only.

Names below are today's. If `public-release` lands first, its rename table applies.

## Scope

- **Tracking state.** The toolbar shows the checked-out branch's upstream and how far ahead and behind it is (for example `origin/main ↑1 ↓3`), as of the last fetch by anyone. It has states for a detached HEAD, a branch without an upstream, and an upstream that no longer exists. It updates on every refresh.
- **Fetch.** A toolbar button and Repository › Fetch (⇧⌘F).
  - Fetches all remotes, prunes remote-tracking branches deleted on their remote, and follows tags.
  - Disabled with a reason when the repo has no remotes.
  - Afterwards a notice sums up what changed (new, updated and removed remote branches, new tags) or says everything was up to date.
- **Pull.** A toolbar button and Repository › Pull (⇧⌘P).
  - Fetches the checked-out branch's remote, then fast-forwards the branch to its upstream.
  - Never merges, rebases, autostashes or overwrites local changes: git refuses, and its message shows.
  - Labelled `Pull ↓N` when the branch is behind.
  - Disabled with a reason when HEAD is detached, when the branch has no upstream or its upstream is gone, and when the branch has diverged from its upstream.
  - Afterwards a notice says which commit the branch moved from and to, or that it was already up to date.
- **While an action runs.** One action at a time per window. Both buttons are disabled, and the running one reads "Fetching…" or "Pulling…". The log reloads when the action ends.
- **Errors.** Git's message in full, which can span lines (the files local changes would overwrite, an authentication failure), shown until dismissed or until the next action.
- **Docs.** The read-only rule is restated to name exactly what writes: `CLAUDE.md`, the README, the `tdd` skill, the `gitview` skill, GitCore's doc comments, and the product description in the `public-release` plan while that plan hasn't run. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Push, merge, rebase, pull with a merge or rebase, stash, checkout, creating or deleting branches.
- Fetching automatically: on a timer, on refresh, on focus or on FSEvents.
- Fetch and pull from the CLI or the skill: agents run git.
- Choosing which remote to fetch; fast-forwarding branches other than the checked-out one.
- Entering credentials in gitview. Fetch relies on the ssh agent, the macOS Keychain or a credential helper; a prompt fails with git's error.
- Cancelling a running action (a 5-minute timeout ends it) and progress percentages.
- `gitview diff`: the `working-tree` and `range-review` entries in `feature-plans/backlog.md`.

## Approach

1. **The boundary.** Read requests stay read-only: no writes, no locks, no network. Two typed actions, `RepoAction.fetch` and `RepoAction.pull`, are the only ways the app writes, and only the user starts them, from a button or a menu command. Refresh, focus, FSEvents, the CLI and `make-fixtures` never run them. GitCore's subcommand set gains `fetch` and `merge`, marked as writing, used only by the action builders; tests pin which builders write. It also gains the read-only `remote`.
2. **Git commands.** All were verified on Apple git 2.39.5 in a scratch repo.
   - Fetch: `fetch --all --prune --no-auto-maintenance --no-write-fetch-head --recurse-submodules=no --no-progress`.
   - Pull: the same `fetch` without `--all`, then `-c submodule.recurse=false merge --ff-only --no-autostash --no-stat --end-of-options @{upstream}`.
     - Without `--all`, git fetches the branch's own remote (`branch.<name>.remote`), so an unreachable extra remote doesn't block pulling. `fetch --all` exits 1 when any remote fails.
     - `--ff-only`: a diverged branch fails with "Not possible to fast-forward, aborting." and exit 128.
     - Local changes to files the fast-forward touches fail with "Your local changes to the following files would be overwritten by merge" and exit 1. Other local changes, staged or not, are kept.
     - `--no-autostash`: with `merge.autoStash=true` in the user's config, a plain `--ff-only` merge stashed the local edits, fast-forwarded, and left the files conflicted (`UU`).
   - The other flags: no background `gc`/`maintenance`, no `FETCH_HEAD` that nothing reads, no submodule fetches or checkouts.
   - Hooks run as git runs them: `post-merge` after a fast-forward, `reference-transaction` if configured.
   - Tracking:
     - `for-each-ref --format=%(refname)%00%(upstream) refs/heads` and `remote` join the `refs` request as two more outputs.
     - `rev-list --left-right --count --end-of-options HEAD...<upstream> --` is a new `aheadBehind` request, with the upstream as a validated ref name.
     - The counts are plain numbers. `%(upstream:track)` would be a translated "ahead N, behind M".
3. **Runner.**
   - The action commands carry a 5-minute timeout; read requests keep 20 s.
   - Apps opened from the Finder or the Dock inherit launchd's PATH, `/usr/bin:/bin:/usr/sbin:/sbin`. So the git-lfs smudge filter that runs during a fast-forward in an LFS repo, hooks, and credential helpers configured without a path wouldn't be found. Every command's PATH therefore starts with git's own directory, `/opt/homebrew/bin` and `/usr/local/bin`, followed by the inherited PATH.
   - Credentials:
     - The environment otherwise stays as it is: `GIT_TERMINAL_PROMPT=0`, and the app has no terminal, so a credential prompt fails with git's error instead of hanging.
     - `HOME` and `SSH_AUTH_SOCK` come from launchd, so `~/.ssh/config` host aliases, the ssh agent and the `osxkeychain` helper work.
     - Inherited `GIT_*` variables, `GIT_SSH_COMMAND` among them, are still dropped. `core.sshCommand` in git config still applies.
4. **Parsing and decisions in JS.**
   - `parse.js` reads the upstreams, the remotes and the ahead/behind counts.
   - A new pure module decides the tracking state, each action's availability, label and reason, and the result notices:
     - Fetch's notice compares the refs from when the action started with the refs after it.
     - Pull's notice compares HEAD before and after.
5. **Menu.** The Repository menu sends `command` events. The page runs the same code as the buttons, so availability and the busy state live in one place. A menu command for an unavailable action shows the reason as a notice.
6. **Mock mode.**
   - The scripted repo's `main` tracks `origin/main` (↑4 ↓0 in the recorded fixtures). Its `origin` remote is config only and never fetched.
   - The mock bridge answers `fetch` and `pull` with a delayed success. The fixtures are static, so the notice says up to date.
   - `?mock&actionError=fetch|pull` makes that action fail with a multi-line git message.
   - `?mock&aheadBehind=<ahead>,<behind>` overrides the recorded counts, to review `Pull ↓N` and the diverged state.

## Dependencies

None new; the toolchain is the one `log-viewer` set up. `--no-auto-maintenance` and `--no-write-fetch-head` need git 2.29 at runtime, below the app's existing floor of 2.31; both were checked on Apple git 2.39.5.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Prune on fetch | Always `--prune`: remote branches deleted on their remote leave the log | Wanting them kept: drop the flag and let `fetch.prune` decide |
| Pull at ↓0 | Enabled, since Pull fetches first and can find new commits. The button is emphasised when the branch is behind | Preferring Fetch, then Pull, as two steps: disable Pull at ↓0 |
| Hooks during Pull | Run as configured (git-lfs installs a `post-merge` hook) | A hook misbehaving in the app's environment: pass `-c core.hooksPath=/dev/null` |
| Shortcuts | ⇧⌘F Fetch, ⇧⌘P Pull | — |
| Action timeout | 5 minutes | Large first fetches timing out |
| PATH additions | git's directory, `/opt/homebrew/bin`, `/usr/local/bin` | Tools installed elsewhere (MacPorts, Nix): read the login shell's PATH |
| Product description | "a history viewer for Git"; the docs say exactly what writes, rather than "read-only" | — |

## Risk and rollback

- **Read-only guarantee:** narrowed on purpose.
  - Read requests still run only read-only subcommands, pinned by tests.
  - Fetch writes remote-tracking refs, tags and objects; with `--prune` it also deletes remote-tracking refs that are gone from their remote.
  - The fast-forward writes the checked-out branch, the index, and the working-tree files the new commits change.
  - Neither runs without a click or a menu command.
- **Your work:**
  - A fast-forward can't drop commits (`--ff-only`) or local edits: git refuses when they would be overwritten, untracked files included, and nothing is autostashed.
  - Pulling while an agent edits the working tree changes the files the new commits touch underneath it. Accepted, since Pull is explicit.
- **Concurrency:**
  - A terminal git holding `index.lock` or a ref lock makes the action fail with git's lock message; both cases were reproduced. The merge aborts before touching files.
  - A fetch whose `--all` hits one failing remote still updates the others and reports the failure.
- **Hooks and filters** run with the extended PATH. One that waits for input is killed at the timeout.
- **Credentials:** the Keychain can show its own dialog the first time the app's git uses `osxkeychain`. An ssh key with a passphrase that isn't in the agent fails with git's "Permission denied (publickey)".
- **Stored state:** none new.
- **Fixtures:** the scripted repo gains tracking config, and recorded `refs` replies gain two outputs, which the existing parsers ignore.
- **Rollback:** revert the plan's commits. Nothing persists beyond what fetches and pulls already wrote to the repos they ran in.

## Step index

Expected size: about 1,200 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore and bridge: tracking reads (`upstreams`, `remotes`, `aheadBehind`), the `fetch` and `pull` actions, the runner's PATH and action timeout, the scripted repo's tracking config and fixtures, the boundary rule in `CLAUDE.md` and the `tdd` skill | — | `swift test`: argument building, which builders write, request decoding, PATH building, integration on temporary repos with a local remote (fetch, prune, tags, fast-forward, local-change refusal, diverged, `merge.autoStash` ignored, no upstream, unreachable extra remote); fixtures re-recorded; `node --test` still passes |
| 2 | Toolbar: parsing, the pure sync module, the tracking indicator, Fetch and Pull with their busy, result and error states, the page's `fetch`/`pull` commands, mock bridge actions and overrides | 1 | `node --test` (parsers, tracking state, availability, notices, mock bridge); mock-mode review of each state |
| 3 | Repository menu and shortcuts; README, `gitview` skill and `public-release` wording; real-app check | 2 | `swift test`; `scripts/build.sh`; launch (asked first) on a scratch clone: fetch, pull, local-change refusal, diverged and error states; doc review |
