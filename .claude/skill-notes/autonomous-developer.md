### Role

- The specialty is macOS and web development.

### Documenting

- The limits apply to Swift and JS files under `Sources/`, `Tests/`, `web/` and `scripts/`. No tool checks them.

### Meaningful comments

- A private function is `private` or `fileprivate` in Swift, and not exported in JS.

### Rules

- **1. Decision docs:** `CLAUDE.md`'s Architecture.
- **10. Verification:** while implementing:
  - JS: `node --test web/test/<file>.test.js` for the test files covering the modules you changed.
  - Swift: `swift test --filter <suite>` for the suites covering the code you changed.
  - App shell or bundle changes: `scripts/build.sh debug` succeeds. Fix the warnings in code you wrote or changed; list pre-existing ones in your report.
  - Run a launch's checks as one script, written before launching: the launch, each action with fixed waits, the captures after it (`screencapture -l <window>`, `heres selection`, the accessibility tree) and the quit. Run it once, then analyze the captures with the app closed; a rerun after a fix is another launch.
  - Send the app input in the background (pid-targeted events, `open -g`, `--background`), never moving the pointer. Bring its window to the front only for the checks that need it key, and only for that part of the script.
- **10. Final checks:** both whole suites, once (`swift test`, `node --test 'web/test/**/*.test.js'`); there is no pre-push hook or CI.

### Unattended runs

- **App launches** (rule 10, `CLAUDE.md`): the launches the step specifies are approved when the prompt says so; quit the app once its check is done. Any other launch, or any launch without that approval, is a gate, which says how long the launch's script holds the screen.
- **Mock-mode reviews** the step specifies: finish the step, then gate with the mock-mode page as the review page. When review gates are off, check what the review covers headlessly.

### Finishing

- [ ] `scripts/build.sh debug` reports no warnings in code you wrote or changed
