# Agent commits

A commit is an agent commit when its author, or a `Co-authored-by` trailer in its message, matches a known agent or one of your patterns. The log shows the agent icon before its author's name, and hovering the icon names each agent and the identity it matched. The details pane lists them in an Agent row. The Agents toggle, beside the search field, shows only agent commits, combined with any search text; it shows while the log has an agent commit.

Heres knows these agents, ignoring case:

| Agent | Matches |
|---|---|
| Claude | email `noreply@anthropic.com` |
| Codex | email `noreply@openai.com` |
| Copilot | name `copilot-swe-agent[bot]`, or an email ending in `+copilot@users.noreply.github.com` |
| Cursor | name `Cursor Agent`, or name `Cursor` with an email ending in `@cursor.com` |
| Aider | an author name ending in ` (aider)`, or a co-author name starting with `aider (` |
| Jules | name `google-labs-jules[bot]`, or an email containing `google-labs-jules[bot]@` |
| Devin | name `devin-ai-integration[bot]`, or an email containing `devin-ai-integration[bot]@` |

Each rule applies to the author and to the co-authors, unless it names one of them.

The multi-valued git config key `heres.agent` adds agents, from any config file git reads for the repo. A value containing `@` matches the email, and any other value the name. `*` matches any run of characters, the value must match the whole email or name, and case is ignored. Such an agent is named after the matched identity's name, or its email when the name is empty. A value that would match everyone, such as `*`, is ignored, and the footer says so.

```sh
git config --global --add heres.agent '*@agents.corp.example'
git config --add heres.agent 'Corp Bot*'
```

A change to `heres.agent` shows after ⌘R, or after the next change to the repo's refs.
