---
name: tdd
description: Test-driven development and the testing policy - what is tested, at which level and at what cost, and how to write tests before the code. Use when writing or changing tests.
---

# Test-Driven Development

Tests come before the code, one behavior at a time. The policy decides what must be covered, what isn't, the levels, the cost rules and the retirement rule; the method applies it.

## Policy

### Levels

A test lives at the lowest level that can observe its behavior.
- **JS unit tests** (`web/test/*.test.js`, `node --test`) cover the pure modules in `web/js/`: parsers, graph layout, diff, word diff, filtering, formatting rules. They import no DOM, run no git and read only `web/test/fixtures/`.
- **Swift unit tests** (`Tests/GitCoreTests/`, Swift Testing) cover GitCore's request validation and argument building, and other pure Swift logic. They start no processes.
- **Swift integration tests** run GitCore against real git on temporary repos the test builds.
- **Views and the app shell** have no automated tests. They are reviewed in mock mode (`scripts/dev.sh`) and in the app.

### Must be covered

1. Parsers: every output shape the recorded fixtures hold (root commit, merges, octopus merge, renames, copies, deletions, binary and LFS-pointer files, mode changes, non-ASCII paths and messages, empty messages), and an error naming what was expected for malformed input.
2. Graph layout: linear history, fork, merge, octopus merge, criss-cross merges, parents outside the loaded set, lane reuse, colour inheritance along the first parent.
3. Diffs: hunk parsing, pairing of removed and added lines, word-level change ranges, side-by-side alignment, and the binary, LFS, mode-only and large-diff classifications.
4. The read-only boundary: each request kind builds only read-only subcommands and runs with transports disallowed, and only the Fetch, Pull and Download actions build writing commands; requests on the working tree leave `.git/index` untouched, and their diffs never run Git LFS's filter; invalid hashes, unknown refs, and paths or refs that git could read as options are rejected.
5. GitCore on real git: each request kind on a temporary repo.
6. Regressions: a fixed bug gets a test at the lowest level that reproduces it.
7. Performance budgets a plan states, such as the layout benchmark.

### Not covered

- **Look:** colours, sizes, positions, CSS, layout. They are judged by eye.
- **Plumbing:** pass-throughs, view wiring without logic, menu and window construction.
- **Text formatting,** except rules with cases (date buckets) and contracts (git formats, bridge payloads).
- **A behavior already covered at a lower level.**

### Cost

- A JS unit test takes about 50 ms or less; `node --test 'web/test/**/*.test.js'` stays under 5 s.
- `swift test` stays under 30 s. An integration suite shares one temporary repo when its tests don't change it.
- No test depends on the clock, the locale or the user's git config: repos get fixed identities and dates, and "now" is passed in.

### Retiring tests

- A test may be removed or merged when:
  - the behavior it covers is removed or redesigned, and the plan step names it;
  - it falls under Not covered;
  - another test covers the same behavior at a lower level.
- The change that retires tests lists each retired or merged test with its reason, for the user to approve.
- No test is weakened, skipped or deleted to make a change pass. A new behavior that conflicts with an existing test stops the work for the user's decision, unless the plan step names that test for retirement.

## Method

### What a good test is

Tests verify behavior through public interfaces, not implementation details. Code can change entirely; tests shouldn't. A good test reads like a specification: "a merge's second parent takes the first free lane" tells you exactly what capability exists, and it survives refactors because it doesn't care about internal structure.

- Tests behavior callers care about, through the public API only
- Name describes WHAT, not HOW
- One logical assertion per test

### Choosing the seams

Test only from the public API. When the plan step names the contracts and the tests to add, those are the seams: test them without re-confirming. When it doesn't, or the shape of the interface is itself in question, propose the seams and confirm them with the user using `AskUserQuestion` before writing tests.

Before writing a test, check its behavior against Must be covered and Not covered. Write it only if it falls under the first and not the second.

### Choosing the level

1. A rule, a parser or a calculation: a JS unit test on its pure module, or a Swift unit test. When the logic sits in a view or in AppKit code, move it into a pure module first (`CLAUDE.md`, Architecture) and test it there.
2. What exists only against real git: a Swift integration test.
3. A view state: no test; make sure a mock-mode fixture shows it.

### Keeping tests cheap

- JS tests take git output from `web/test/fixtures/` or build small values inline. Fixtures are re-recorded with `swift run make-fixtures`, never edited by hand.
- Swift integration tests build repos with the shared helper in `Tests/GitCoreTests/`, which isolates git from the user's config and sets fixed identities and dates. Extend it when a test needs a shape it can't build.
- Shared setup that tests leave unchanged is built once per suite; a test builds only what it changes.

### Anti-patterns

- **Implementation-coupled**: mocks internal collaborators, tests private helpers, or verifies through a side channel (reading a temp file the code wrote instead of its return value). The tell: the test breaks when you refactor but behavior hasn't changed.
- **Tautological**: the assertion recomputes the expected value the way the code does (a lane index derived with the same algorithm, a golden value computed by hand the same way, a constant asserted equal to itself), so it passes by construction. Expected values come from an independent source of truth: a known-good literal, a worked example, git's documentation.
- **Horizontal slicing**: writing every test for the step before any implementation. Tests written that far ahead verify imagined behavior and lock in structure before the implementation is understood. Work in vertical slices instead.

### The loop

A slice is one behavior: a public function or a coherent rule, with its test cases (the main case plus each boundary that changes the outcome).

1. Write the slice's tests.
2. Write only the code those tests need. No speculative features.
3. Run the slice's test file once (`node --test web/test/<file>.test.js`, `swift test --filter <suite>`), and fix until green.

- Run the tests red first only when they target existing code and could pass by accident, or reproduce a bug. For new code, skip the red run.
- If a new behavior conflicts with an existing test, stop and ask the user using `AskUserQuestion`, unless the plan step names that test for retirement. Never edit the existing test just to make it pass.
