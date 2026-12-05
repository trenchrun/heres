# Step 2: CI and contributor files

## Goal

Every push and pull request to `main` builds and tests Heres on macOS, and that check is what step 3's ruleset requires. A contributor finds written rules before opening anything: what's welcome, how to report a bug or a vulnerability, what a pull request needs, how people behave, and who decides.

**Before starting:** the user gives the contact address for conduct reports, or chooses GitHub's "Report content" instead.

## Files affected

- `.github/workflows/ci.yml` (new).
- `.github/dependabot.yml` (new).
- `.github/CODEOWNERS` (new).
- `.github/ISSUE_TEMPLATE/bug_report.yml`, `feature_request.yml`, `question.yml`, `config.yml` (new).
- `.github/pull_request_template.md` (new).
- `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md` (new), at the repo root.
- `README.md`: the Documentation list links `CONTRIBUTING.md` and `SECURITY.md`.
- `CLAUDE.md`, as approved with the plan.

## Change surface

**`ci.yml`:**
- Name `CI`, one job with id and name `test`, the check name step 3 requires.
- Triggers: `push` to `main`, `pull_request` to `main`.
- `permissions: contents: read`.
- `concurrency`: one run per ref, cancelling an older one on pull requests.
- Runs on `macos-15`, with `sudo xcode-select -s /Applications/Xcode_16.4.app`, and a 30-minute timeout.
- Steps, in order:
  1. checkout;
  2. setup-node with Node 24;
  3. `swift test`;
  4. `node --test 'web/test/**/*.test.js'`;
  5. `scripts/build.sh release`.
- Actions are pinned to full commit SHAs with the version in a trailing comment. The SHAs are looked up when the step runs, with `gh api repos/<owner>/<action>/git/ref/tags/<tag>`.
- If a test needs something a runner lacks, such as a window server, it is reported and the user decides. It is never skipped.

**`dependabot.yml`:** the `github-actions` ecosystem only, weekly, grouped into one pull request. The project has no other dependencies.

**`CODEOWNERS`:** `* @trenchrun`. It requests the maintainer's review on every pull request. The ruleset doesn't make that review required.

**Issue forms:**
- **`bug_report.yml`,** labelled `bug`. Required fields:
  - what happened and the steps to reproduce;
  - what was expected;
  - the Heres version, from About Heres;
  - the macOS version;
  - `git --version`;
  - how Heres was installed: Homebrew, `--HEAD` or from source.

  An optional field gives the Claude Code version, for agent features.
- **`feature_request.yml`,** labelled `enhancement`: the problem, the proposed behavior, and the alternatives considered. A note says changes must keep "writes only when you click" and "no dependencies".
- **`question.yml`,** labelled `question`.
- **`config.yml`:**
  - `blank_issues_enabled: false`;
  - contact links: "Report a vulnerability" to the repo's private advisory form (`/security/advisories/new`), and "Documentation" to `docs/`.

**`pull_request_template.md`:**
- What and why, linking the issue if any.
- How it was tested.
- Screenshots for a UI change.
- A checklist:
  - tests added first and passing;
  - `docs/` or `CLAUDE.md` updated when behavior or a recorded decision changes;
  - no new dependency;
  - AI assistance disclosed, with the tool.

**`CONTRIBUTING.md`:**
- Pull requests are welcome, the maintainer's own included: every change goes through one. For a large change or a new feature, opening an issue first is recommended, not required.
- **Setup:** the build, test and mock-mode commands, linking `docs/development.md`.
- **Project rules,** short, each pointing to `CLAUDE.md`:
  - never write to a repo unasked: only GitCore builds git arguments;
  - parsing lives in JS;
  - no dependencies and no build step for `web/`;
  - tests first, and never weakened to pass;
  - Swift 6 strict concurrency;
  - no silent failures.
- **Review and merge:**
  - CI must be green.
  - The maintainer reviews and squash-merges, so the pull request's title becomes the commit subject.
  - The maintainer decides what fits the project's scope.
- **AI-assisted contributions:** welcome. The contributor understands and stands behind every line, and says which tool helped. `CLAUDE.md` gives Claude Code the project's rules.
- **Plans:** `feature-plans/` holds the maintainer's design records. A pull request doesn't need one.
- **Licensing:** contributions are licensed under the project's MIT license. There is no CLA and no sign-off.
- **Roles:** one maintainer, `@trenchrun`, who triages issues, reviews and merges, and publishes releases. Others may be invited to triage or maintain later.

**`CODE_OF_CONDUCT.md`:** Contributor Covenant 2.1, unmodified apart from its enforcement contact.

**`SECURITY.md`:**
- **Supported versions:** the latest release.
- **Reporting:** through GitHub's private vulnerability reporting, never a public issue.
- **What's in scope,** for example:
  - a way to make Heres write to a repo or run a command without the user's action;
  - git argument injection through a ref, path or `heres://` URL;
  - the CLI, the MCP server or the hook reading files beyond what they're given;
  - the Claude Code plugin running anything beyond `heres`.
- **Response:** best effort by one maintainer. An acknowledgement within 7 days, a fix in a release, and credit in the advisory if wanted.

**`CLAUDE.md`:**
- Guidelines: "Every change reaches `main` through a pull request; never push to `main`." This replaces nothing: commits and pushes still happen only when asked.
- Commands: the CI workflow runs `swift test`, the web tests and `scripts/build.sh release` on macOS.

## Verification

1. The step's pull request in the private repo runs `CI`, and the `test` job passes. Its duration goes in the report, for step 3's ruleset.
2. The issue forms follow GitHub's form schema, checked by reading them against its documentation. GitHub's chooser, which rejects invalid forms, is checked on the public repo in step 3.
3. Every link in the new files resolves, checked as in step 1.
4. The user reviews `CONTRIBUTING.md`, `SECURITY.md` and the conduct contact before merging.
