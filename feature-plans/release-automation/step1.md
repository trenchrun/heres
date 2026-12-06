# Step 1: The bump script

## Goal

`scripts/bump-version.sh <version>` sets the release version in the three places that hold it, and refuses a malformed version or one that isn't higher. The release docs name it.

## Files affected

- `scripts/bump-version.sh` (new): validates the version and writes it to `resources/Info.plist` and `plugin/.claude-plugin/plugin.json`.
- `Tests/CLITests/BumpVersionTests.swift` (new): runs the script on copies of the two files.
- `CLAUDE.md`: Commands › Release says the bump pull request is made with the script.
- `CONTRIBUTING.md`: Releases, the same.
- `docs/development.md`: Releases' first bullet, the same.

## Change surface

**`scripts/bump-version.sh <major>.<minor>.<patch>`**

- **Layout.** Its header has two comment lines, what it does and its usage, as in `scripts/package.sh`. It runs under `set -euo pipefail`.
- **Repo root.** Taken from the script's own path, as in `scripts/package.sh`:7. It runs from any directory, and on any folder with the repo's layout, which the tests rely on.
- **Arguments.** Exactly one, or it prints `Usage: scripts/bump-version.sh <major>.<minor>.<patch>` to stderr and exits 1. The argument must be three dot-separated parts, each `0` or a number without a leading zero. There is no `v` prefix and no prerelease or build suffix, because `CFBundleShortVersionString` takes only three integers.
- **Current version.** `plutil -extract CFBundleShortVersionString raw` on `resources/Info.plist`. The new version must be higher. Compare major, then minor, then patch, each as a number, never as text: `1.10.0` is higher than `1.9.9`.
- **Checks before any write.** No file changes unless all pass:
  - the argument is well formed;
  - it's higher than the current version;
  - the manifest has exactly one line holding its top-level `"version"` key.
- **Writes.**
  - `plutil -replace … -string <version>` for `CFBundleShortVersionString` and `CFBundleVersion`. Checked on a copy: it changes only their two `<string>` lines.
  - In `plugin.json`, it replaces the value on the `"version"` line and leaves every other byte. `plutil` would rewrite the JSON onto one line, so it isn't used for this write.
- **Read-back.** `plutil -extract … raw` reads the two keys and the manifest's `version`, since `plutil` reads JSON. If any isn't the new version, it fails naming the file and the value found.
- **Output.**
  - Success: one line on stdout naming the old and new versions, such as `0.2.0 → 0.3.0`.
  - Failure: `bump-version.sh: <message>` on stderr and exit 1, as `package.sh`'s `fail`. The messages name what was expected: the version's form, or the current version it must exceed.
- **Scope.** It doesn't commit, branch or touch git.

Example:

```sh
scripts/bump-version.sh 0.3.0
```

**Docs.** Each place's first sentence on releases says the bump pull request is made with `scripts/bump-version.sh <version>`. That's `CLAUDE.md` Commands › Release, `CONTRIBUTING.md` Releases and `docs/development.md` Releases. The script sets `CFBundleShortVersionString` and `CFBundleVersion` in `resources/Info.plist` and the plugin manifest's `version`, and refuses a version that isn't higher. The rest of those paragraphs, the tag and the cask, stays as it is until step 2.

## Verification

Write `BumpVersionTests` first and watch it fail, then write the script.

`BumpVersionTests` uses Swift Testing in `CLITests`. These are integration tests: each starts `/bin/bash` and `plutil`.
- **Setup per test:**
  - a temporary folder holding `scripts/bump-version.sh`, copied from the repo, which the test finds through `#filePath` as `PluginTests` does;
  - `resources/Info.plist` and `plugin/.claude-plugin/plugin.json`, copied from the repo with all three values set to `1.10.2`.
- **Running it:** `/bin/bash <folder>/scripts/bump-version.sh <args…>`, started from a different working directory. The test records the exit status, stdout and stderr, then deletes the folder.
- **Accepted, parameterized:** `1.10.3`, `1.10.10` (lower as text, higher as numbers), `1.11.0`, `2.0.0`.
  - It exits 0.
  - The three values equal the argument.
  - Each file equals its starting content with only those values replaced, compared byte for byte.
  - stdout names both versions.
- **Malformed, parameterized:**
  - no argument; two arguments;
  - `""`, `1.11`, `1.11.0.1`, `v1.11.0`, `1.11.0-beta.1`, `1.11.0+1`, `01.11.0`, `1.011.0`, `a.b.c`, ` 1.11.0`.
  - Each exits non-zero, stderr shows the usage or the expected form, and both files are byte-identical to before.
- **Not higher, parameterized:** `1.10.2` (equal), `1.10.1`, `1.9.99` (higher as text, lower as numbers), `0.99.99`. Each exits non-zero, stderr names `1.10.2`, and the files are unchanged.
- **Manifest without a `"version"` line:** it exits non-zero naming the manifest, and `Info.plist` is unchanged.

Commands:
- `swift test --filter BumpVersionTests`.
- `swift test --filter PluginTests`: unchanged, and still passes on the repo's own files.
- `swift test`: the whole suite, still within its 30 s budget.
- `shellcheck scripts/bump-version.sh`: no findings. It's already installed and isn't added to the repo.

## Left to step 2

`release.yml` and the docs' sentences on tagging, publishing and the cask.
