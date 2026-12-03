# Step 2 — Agent detection and filtering

## Goal

Pure modules decide which commits are agent commits, from the built-in agents and the `heres.agent` patterns, and build the texts the views show. The filter matches co-authors and can keep only agent commits. The scripted repo gains agent commits, so the fixtures show each kind of match.

## Files affected

- `web/js/agents.js` (new): the built-in agents, pattern reading, each commit's agents, and the tooltip, details and notice texts.
- `web/test/agents.test.js` (new).
- `web/js/filter.js`: co-authors in the search, and the agents-only filter.
- `web/test/filter.test.js`.
- `Sources/RepoBuilder/ScriptedRepo.swift`: agent commits and a `heres.agent` pattern.
- `web/test/fixtures/scripted.json`, `scripted-edited.json`, `scripted-notes.json`: regenerated (hashes change from "Add feature A" on).

## Change surface

### `agents.js`

```js
/** @typedef {{ name: string, role: 'author'|'co-author', identity: string }} Agent */
/** @typedef {{ field: 'email'|'name', source: string }} AgentPattern */

/** Reads `config -z --get-all heres.agent` output into patterns, and the values ignored for matching everyone. */
export function parseAgentPatterns({ agentPatterns }) // → { patterns: AgentPattern[], ignored: string[] }
/** Returns the agents a commit's author or co-authors match, deduplicated by name. */
export function commitAgents(commit, patterns) // → Agent[]
/** Returns each commit's agents, in the log's order. */
export function logAgents(commits, patterns) // → Agent[][]
/** The agent icon's tooltip: one line per agent. */
export function agentTitle(agents) // → string
/** One agent as the details pane lists it. */
export function agentLine(agent) // → string
/** The toolbar notice for ignored patterns, or '' for none. */
export function ignoredPatternsNotice(ignored) // → string
```

- **`identity`** is `Name <email>`, or `Name` when the email is empty.
- **Built-in agents:** the table in the summary's Scope, in that order, as data in the module. Comparisons are case-insensitive.
- **`parseAgentPatterns`:**
  - Empty output means no patterns. Output that doesn't end in NUL throws `parseAgentPatterns: expected values each followed by a NUL, got …`.
  - Each value is trimmed. A value that is empty, or holds only `*` and spaces, goes to `ignored` as written.
  - A value containing `@` is an `email` pattern; any other value is a `name` pattern.
  - `*` matches any run of characters, every other character is literal, and the match covers the whole field, ignoring case.
- **Matching** (the order is the decision):
  1. The identities are the author (role `author`), then each co-author in trailer order (role `co-author`).
  2. For each identity, the first built-in rule that matches names the agent with the built-in name.
  3. Otherwise, the first pattern that matches names the agent after the identity's name, or its email when the name is empty.
  4. Agents are deduplicated by name, keeping the first identity.
- **`logAgents`** returns an entry for every commit. Commits without agents share one frozen empty array, so a 50,000-commit log allocates nothing for them.
- **Texts:**
  - `agentTitle`: one line per agent, `<name>, <role>: <identity>`, as in `Claude, co-author: Claude Sonnet 5 <noreply@anthropic.com>`.
  - `agentLine`: `<name> (<role>: <identity>)`.
  - `ignoredPatternsNotice`: `heres.agent "<value>" is ignored: it would match every name or email.` One sentence per value, joined by a space.

```js
const { patterns, ignored } = parseAgentPatterns(refsReply);
const agents = logAgents(commits, patterns);  // agents[i].length > 0 marks an agent commit
```

### `filter.js`

```js
/** Returns the indices of the commits matching the query, and only agent commits when `agents` is given. */
export function filterCommits(commits, query, agents = null)
```

- The query also matches each co-author's name and email: a substring, ignoring case, as for the author.
- `agents`, when given, is `logAgents`' result for the same commits. Only commits with at least one agent pass, combined with the query. An empty query with `agents` returns every agent commit.
- `main.js`'s call doesn't change in this step.

### Scripted repo

Subjects stay as they are. Messages and authors change:

| Commit | Change | Expected agents |
|---|---|---|
| Add feature A | trailer `Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>` | Claude (co-author) |
| Copy main | trailer `Co-authored-by: Jane Doe <jane@example.com>` | none |
| Add b | author `Test Author (aider) <author@example.com>` | Aider (author) |
| Add c | author `Copilot <198982749+Copilot@users.noreply.github.com>` | Copilot (author) |
| Add d | trailer `Co-authored-by: Corp Bot <bot@corp.example>` | Corp Bot (co-author, by pattern) |
| Work on x | trailers `Co-authored-by: Codex <noreply@openai.com>` and `Co-authored-by: Jane Doe <jane@example.com>` | Codex (co-author) |

- Each trailer sits in its own last paragraph, after a body line.
- The repo's local config gets `heres.agent = *@corp.example`.
- An ignored value stays out of the fixture, so mock mode shows no notice. The unit tests cover ignored values.

## Verification

Tests first, per the `tdd` skill. `node --test 'web/test/**/*.test.js'` and `swift run make-fixtures` pass.

**`agents.test.js`**
- Each built-in rule matches its identity, and has a near miss that doesn't match:
  - Claude: `noreply@anthropic.com.evil`.
  - Copilot: `copilot@users.noreply.github.com` without the `+`.
  - Cursor: `Cursor` with a `gmail.com` email.
  - Aider: a co-author named `Someone (aider)`, which only the author rule takes.
  - Jules and Devin: the bot name inside a longer name.
- Patterns:
  - An email pattern and a name pattern match.
  - `*` matches in the middle and at the ends.
  - Case is ignored.
  - Regex metacharacters are literal.
  - The match covers the whole field.
  - Empty and `*`-only values are ignored.
  - Malformed output throws.
- Precedence and output:
  - A built-in wins over a pattern for the same identity.
  - Two Claude co-authors give one agent.
  - The author comes before co-authors.
  - A pattern agent with an empty name takes the email.
- The scripted fixture's commits give the agents the table above, and every other commit gives none.
- `agentTitle`, `agentLine` and `ignoredPatternsNotice` produce the texts above.

**`filter.test.js`**
- New tests:
  - A co-author's name matches, and so does a co-author's email.
  - `agents` keeps only agent commits, with an empty query and combined with a query.
  - Without `agents`, the result is unchanged.
- Updated: the `commits` literal gains `coauthors`, since commits always carry it from step 1.

**Fixtures:** `swift run make-fixtures` regenerates all three files.
- The existing web tests still pass: they find commits by subject.
- `parse.test.js`'s 22-commit count holds.
- The bridge tests' hard-coded hash is only echoed back, so it needs no commit.
