### Levels

- **JS unit tests** (`web/test/*.test.js`, `node --test`) cover the pure modules in `web/js/`: parsers, graph layout, diff, word diff, filtering, formatting rules. They import no DOM, run no git and read only `web/test/fixtures/`.
- **Swift unit tests** (`Tests/GitCoreTests/`, Swift Testing) cover GitCore's request validation and argument building, and other pure Swift logic. They start no processes.
- **Swift integration tests** run GitCore against real git on temporary repos the test builds.
- **Views and the app shell** have no automated tests. They are reviewed in mock mode (`scripts/dev.sh`) and in the app.

### Must be covered

1. Parsers: every output shape the recorded fixtures hold (root commit, merges, octopus merge, renames, copies, deletions, binary and LFS-pointer files, mode changes, non-ASCII paths and messages, empty messages), and an error naming what was expected for malformed input.
2. Graph layout: linear history, fork, merge, octopus merge, criss-cross merges, parents outside the loaded set, lane reuse, colour inheritance along the first parent.
3. Diffs: hunk parsing, pairing of removed and added lines, word-level change ranges, side-by-side alignment, and the binary, LFS, mode-only and large-diff classifications.
4. The read-only boundary: each request kind builds only read-only subcommands and runs with transports disallowed, and only the action builders build writing commands: Fetch, Pull, Download, switching, creating a branch, the stash commands, removing a worktree, deleting a branch, restoring from a commit, saving a version or a file, keeping Heres' versions; requests on the working tree leave `.git/index` untouched, and their diffs never run Git LFS's filter; invalid hashes, unknown refs, and paths or refs that git could read as options are rejected.
5. GitCore on real git: each request kind on a temporary repo.
6. Performance budgets a plan states, such as the layout benchmark.

### Not covered

- **Plumbing:** menu and window construction.
- **Text formatting,** except rules with cases (date buckets) and contracts (git formats, bridge payloads).

### Cost

- A JS unit test takes about 50 ms or less; `node --test 'web/test/**/*.test.js'` stays under 5 s.
- `swift test` stays under 30 s. An integration suite shares one temporary repo when its tests don't change it.
- No test depends on the user's git config: repos get fixed identities and dates.

### Choosing the level

1. A rule, a parser or a calculation: a JS unit test on its pure module, or a Swift unit test. Logic in a view or in AppKit code moves into a pure module first (`CLAUDE.md`, Architecture).
2. What exists only against real git: a Swift integration test.
3. A view state: no test; make sure a mock-mode fixture shows it.

### Keeping tests cheap

- JS tests take git output from `web/test/fixtures/` or build small values inline. Fixtures are re-recorded with `swift run make-fixtures`.
- Swift integration tests build repos with the shared helper in `Tests/GitCoreTests/`.

### The loop

- The narrowest test commands are `node --test web/test/<file>.test.js` and `swift test --filter <suite>`.
