# Step 4: The squash check and the fixtures

## Goal

GitCore can say which drafts a main branch already holds, and the fixture sets hold the online drafts the next steps lay out.

## Files affected

- `Sources/GitCore/CleanupCandidates.swift`: the content check shared, unchanged in behavior.
- `Sources/GitCore/BridgeRequest.swift`, `BridgeReply.swift`, `Sources/Heres/Bridge.swift`: `combinedDrafts`.
- `Sources/RepoBuilder/WebsiteRepo.swift`, `AppRepo.swift`, `Sources/make-fixtures/main.swift`: the sets below.
- Tests: `BridgeRequestTests`, `CleanupCandidatesTests`; the re-recorded fixtures, and the web tests that count their commits.
- `docs/development.md`, `CLAUDE.md` (GitCore's line: it finds which drafts a main branch holds).

## Change surface

**Request.** `combinedDrafts {bases, tips}` → `{combined}`.

- `bases`: 1 or 2 full hashes. `tips`: 1 to 100 full hashes. Neither holds duplicates.
- `combined` has a key per base, with the tips it holds in the order asked: those that are its ancestors, and those whose changed paths all match one of its first-parent commits, by Clean Up's check and limits.
- A tip unrelated to a base isn't held. A git failure fails the whole request.

```swift
public func combinedDrafts(bases: [CommitHash], tips: [CommitHash]) async throws(GitError) -> [CommitHash: [CommitHash]]
```

**Fixtures.** Existing subjects stay, since tests find commits by them.

| Set | Gains |
|---|---|
| `website` | `origin/claude/gallery-page-b306uy`: two commits by `Claude <noreply@anthropic.com>` from the online main's tip, the newest with a body and two reply lines |
| `website` | `origin/spring-menu`: one of Ana's commits, from `main` |
| `website` | `origin/opening-hours`: one of Ana's commits, whose changes a later single commit on the online main holds |
| `app` | an `origin/main` two commits behind `main`, as its upstream |

Recorded for both: `combinedDrafts` for each main branch and online main branch as `bases`, and as `tips` the drafts step 5's `draftTips` lists, and `entries` at the main branch's tip for site detection. The `website` set's `main` is now three commits behind its upstream.

## Verified by

- `swift test --filter` the suites above: the request's limits; on a real repository, a merged, a squashed, an open, an unrelated and a squashed-then-edited draft, against one base and two; Clean Up's tests unchanged.
- `swift run make-fixtures`, then the whole web suite. Tests that count the `website` set's commits or its upstream's follow the new recording.
- Mock-mode review of `?mock=website&mode=product`: the timeline as today, with Get Latest counting 3 versions.
