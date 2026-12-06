# Contributing to Heres

Pull requests are welcome, the maintainer's own included: every change reaches `main` through one. For a large change or a new feature, opening an issue first is recommended, to agree on the approach before you build it, but not required.

Report bugs, request features and ask questions through the [issue forms](https://github.com/trenchrun/heres/issues/new/choose). Report a vulnerability privately, as [SECURITY.md](SECURITY.md) describes.

## Setup

Heres builds on macOS 14 or later on Apple Silicon, with Command Line Tools 16 or Xcode 16, or later. The web tests need Node 22 or later.

```sh
scripts/build.sh debug               # build build/Heres.app
swift test                           # the Swift tests
node --test 'web/test/**/*.test.js'  # the web tests
scripts/dev.sh                       # the web UI in a browser on recorded fixtures
```

[Development](docs/development.md) covers the fixtures and loading the built plugin, and [Install](docs/install.md) installing your build.

## Project rules

[`CLAUDE.md`](CLAUDE.md) records the architecture and all its rules. These are the ones a change meets most often:

- **Never write to a repo unasked:** only GitCore builds git arguments, from typed requests, for the subcommands it allows. Reads never write, lock or contact a remote. The user actions that do run only from a button or a menu command, and Fetch also once when a window opens. ([Architecture](CLAUDE.md#architecture))
- **Parsing lives in JS:** Swift returns git's raw output, and the pure modules in `web/js/` parse it. ([Architecture](CLAUDE.md#architecture))
- **No dependencies:** no Swift packages, npm packages, vendored libraries or CDN files, and no build step for `web/`. ([Architecture](CLAUDE.md#architecture))
- **Tests first:** write the failing test, then the code. Never weaken, skip or delete a test to make a change pass. ([Guidelines](CLAUDE.md#guidelines))
- **Swift 6 strict concurrency:** never lower the language mode, or silence a diagnostic with `@preconcurrency`, `nonisolated(unsafe)` or `@unchecked Sendable`. ([Guidelines](CLAUDE.md#guidelines))
- **No silent failures:** git errors reach the UI as a visible error state, and parsers reject malformed input with an error naming what was expected. ([Guidelines](CLAUDE.md#guidelines))

## Review and merge

- CI builds and tests every pull request on macOS, except one that changes only docs, and must be green.
- The maintainer reviews and squash-merges, so the pull request's title becomes the commit's subject.
- The maintainer decides what fits the project's scope.

## AI-assisted contributions

They're welcome. You understand and stand behind every line you submit, and the pull request says which tool helped. [`CLAUDE.md`](CLAUDE.md) gives Claude Code the project's rules.

## Plans

[`feature-plans/`](feature-plans/README.md) holds the maintainer's design records. A pull request doesn't need one.

## Licensing

Contributions are licensed under the project's [MIT license](LICENSE). There is no CLA and no sign-off.

## Releases

A pull request made with `scripts/bump-version.sh <version>` bumps the version: the script sets `CFBundleShortVersionString` and `CFBundleVersion` in `resources/Info.plist` and the `version` in `plugin/.claude-plugin/plugin.json`, and refuses a version that isn't higher. Versions follow semver, `0.x` while the CLI, MCP tools and settings may still change incompatibly. After it merges, the maintainer tags `v<version>` on `main` and pushes the tag. The release workflow tests, signs, notarizes, packages and publishes the GitHub release, and the maintainer updates the cask in [trenchrun/homebrew-tap](https://github.com/trenchrun/homebrew-tap) from its notes.

## Roles

Heres has one maintainer, [@trenchrun](https://github.com/trenchrun), who triages issues, reviews and merges pull requests, and publishes releases. Others may be invited to triage or maintain later.

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).
