# Partial clones

Make reads never contact a remote, including in partial clones, and add a Download action that fetches a commit's missing file contents when the user asks.

In a partial clone (`git clone --filter=blob:none` or `--filter=tree:0`), git lazily fetches missing objects from the promisor remote whenever a command needs them, and writes them into `.git`. Today the `changes`, `fileDiff`, `blobs` and `commit` requests all do this, so browsing a partial clone silently downloads data. That breaks the rule "Requests only read: no git command that writes, takes a lock or contacts a remote" (`CLAUDE.md:37`).

## Scope

- **Reads block every transport.** Every command that doesn't write runs with `GIT_ALLOW_PROTOCOL` set to an empty list, so a lazy fetch fails before it connects, on any supported git. Verified on Apple git 2.39.5 with `file`, local-path, `https`, `ssh` (URL and scp form) and `git` remotes: exit 128, `fatal: transport '<name>' not allowed`, then `fatal: could not fetch <oid> from promisor remote`, and nothing under `.git` changed.
- **Commit details need no contents.** The `commit` request runs `log --no-walk` instead of `show -s`. `show` runs a diff with rename detection even with `-s`, which needs blobs in a blobless clone and trees in a treeless one. `log --no-walk` with the same format printed byte-identical output for a plain commit, a merge and a tagged commit, and succeeded in both kinds of partial clone with transports blocked.
- **A typed error.** A read that fails because a lazy fetch was blocked throws `contentsNotDownloaded`, and the page gets that error code.
- **Download.** A third user action, `RepoAction.download(commit, parent)`, runs the `changes` command for that commit and parent with transports allowed. That fetches exactly what the changes, the file diffs and the blob checks of that pair need, in one batch for blobs. Verified: after it, the blocked `fileDiff` and `cat-file` commands succeed. It disables git's automatic maintenance, as Fetch does.
- **The changed-files pane.** When the changes fail with `contentsNotDownloaded`, the pane says so and offers a Download button. While the download runs the button is disabled and the pane reads "Downloading…". Afterwards the changes load; on failure git's message shows with the button again.
- **One action at a time.** Download shares the window's action gate with Fetch and Pull: each is disabled with a reason while another runs.
- **Submodules.** The page stops sending submodule commit ids (mode `160000`) to the `blobs` request. In a partial clone `cat-file` would try to fetch them, and with transports blocked it dies; in other repos they only ever came back `missing`.
- **Docs.** `CLAUDE.md`'s GitCore line and boundary rules, the `tdd` skill's boundary item, GitCore's doc comments, the README and the `heres` skill name the Download action and the transport block. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Downloading for several commits at once, or a setting that allows automatic downloads.
- A Download button in the diff pane. Once a commit's changes have loaded, its diffs and blobs need no other objects, so the diff pane only hits `contentsNotDownloaded` if objects vanish afterwards; it then shows the error message.
- Download from a menu command or the CLI.
- Cancelling a download (the 5-minute action timeout ends it) and progress.
- Pull's automatic maintenance: it stays as it is.
- Showing a partial file list (without line counts or renames) before contents are downloaded.
- Recognising a translated git message (see Risk).

## Approach

1. **The block lives in the runner.** `GitRunner.run` adds `GIT_ALLOW_PROTOCOL=` to the environment of every command whose `writes` is false (`Sources/GitCore/GitRunner.swift:32`). Commands that write (Fetch, Pull, Download) run without it, so Pull's fast-forward can still fetch the blobs it checks out.
2. **`writes` moves from the subcommand to the command.** Download runs `diff-tree`, a subcommand reads also use, so `GitCommand.writes` becomes a stored property set by the builders, replacing `Subcommand.writes` (`Sources/GitCore/GitCommand.swift:10`, `:39`). Tests pin that exactly `fetchAll`, `fetchBranchRemote`, `fastForward` and `downloadContents` write.
3. **Recognising the block.** `GitClient` turns a read's `.failed(exitCode: 128, stderr)` whose stderr matches `transport '<name>' not allowed` into `.contentsNotDownloaded`, as `open` already matches "not a git repository" (`Sources/GitCore/GitClient.swift:28`). Reads use no transport otherwise, so the message only appears for a blocked lazy fetch. It comes from git's protocol check (`transport_check_allowed`), which predates the 2.31 floor; `could not fetch … from promisor remote` is a later addition and isn't relied on.
4. **Download's command.** The `changes` arguments (`-r -z -M -C --raw --numstat --no-ext-diff --no-textconv`) with `-c maintenance.auto=false` and the action timeout. git's lazy fetch runs as a child `git fetch … --no-write-fetch-head --no-tags`; the `-c` reaches it, and without it the child ran `gc --auto` in a test. It writes only promisor packs: no refs, no `FETCH_HEAD`.
5. **The page.** A failed `changes` reply with code `contentsNotDownloaded` puts the files pane in its not-downloaded state. The Download button calls the `download` request through the same gate as Fetch and Pull (`running` in `web/js/main.js`), then reloads the changes if the commit and parent are still selected, keeping a file a navigation asked for. Mock mode gets a `?notDownloaded` override.

## Dependencies

None new. `GIT_ALLOW_PROTOCOL` and the protocol check long predate the app's git 2.31 floor; the behaviour was verified on Apple git 2.39.5. Tests build partial clones over `file://` from a local repo with `uploadpack.allowFilter=true`, without any network.

## Open questions

| Question | Default | Would change it |
|---|---|---|
| The not-downloaded message | "This partial clone doesn't have these files' contents yet. Download them from its remote to show the changes." with a **Download** button | Review in mock mode |
| What a merge commit's Download fetches | Only the selected parent's comparison, the one the pane shows | Users switching parents often and asking for all |
| Treeless clones | Supported as they are: Download also fetches the trees, one round trip per missing tree, so it can be slow on large commits | Reports of slow downloads |

## Risk & rollback

- **Blast radius:** the environment of every read gets one more variable, and the `commit` request changes subcommand. Reads use no transport outside a partial clone, and the `commit` output is byte-identical, so other repos see no change; the recorded fixtures are re-recorded and expected not to change.
- **The guarantee, narrowed and restored:** reads no longer write or touch the network in any repo. The only new write is Download, from its button only: never from refresh, focus, FSEvents, the CLI or `make-fixtures`.
- **Translated git messages:** a git built with gettext, run with `LANG` or `LC_ALL` in the app's environment, prints the transport message translated. The read then fails with git's own message, visible but without a Download button. Apps opened from the Finder, the Dock or `heres` inherit launchd's environment, which normally sets neither variable.
- **Download size and time:** a root commit compares with the empty tree, so its Download fetches its whole tree. A download past 5 minutes is killed and its error shows.
- **Credentials:** as Fetch: the ssh agent, the Keychain or a credential helper; a prompt fails with git's error.
- **Pull in a partial clone:** unchanged; its fast-forward still lazily fetches the blobs it checks out.
- **Stored state:** none.
- **Rollback:** revert the plan's commits. Objects a download fetched stay in the repo as ordinary promisor packs.

## Step index

Expected size: about 700 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore and bridge: the transport block for reads, `writes` per command, `commit` via `log --no-walk`, `contentsNotDownloaded`, the `download` action and request, partial clones in `RepoBuilder`; `CLAUDE.md` rules, the `tdd` skill, GitCore doc comments | — | `swift test`: runner environment per command, which builders write, argument building, request decoding, error mapping, integration on partial clones (blocked reads write nothing, Download then reads succeed, details need no download, Pull still works); fixtures re-recorded unchanged; `node --test` still passes |
| 2 | Page: the files pane's not-downloaded and downloading states, Download through the action gate, submodule ids left out of `blobs`, the mock bridge's `download` and `?notDownloaded`; README and `heres` skill; real-app check | 1 | `node --test` (blob ids, action states, mock bridge); mock-mode review of each state; `scripts/build.sh`; launch (asked first) on a scratch partial clone |
