### Operating mode

- Out of bounds besides code and scripts: `web/`, `Package.swift` and the bundle's resources.
- `swift build`, `swift test` and `scripts/build.sh` write `.build/` and `build/`, so they are out. Experiments with git run on throwaway repos in the scratchpad.

### Phase 1: Clarification & understanding

- The decision doc is `CLAUDE.md`'s Architecture.

### Phase 2: Research

- Questions: what git, AppKit or WebKit guarantees.
- Constraints: the read-only boundary, the bridge contract, the pure-module split, the minimum macOS version.
- Sources: Apple frameworks, git commands and formats the project doesn't use yet, from developer.apple.com and git-scm.com/docs.
- Versions: from `Package.swift` and the installed toolchain (`swift --version`, `xcodebuild -version`, `git --version`).
- Prior art: how other git clients present it.

### Phase 4: Write the plan summary

- Risk & rollback includes stored preferences and the read-only guarantee.

### Phase 5: Write the plan steps

- View states are verified in mock mode, and the step names the fixture that shows them.
- Change surface: a bridge request or event is an interface between components; a git command is a command the code runs (the subcommand, the flags that are decisions, and the output format the parser relies on); stored preferences (`UserDefaults`, `localStorage`) are persisted data; the bundle and `Info.plist` are build settings, where the minimum macOS version is a value that is the decision.
