# Heres' MCP tools

When the Heres MCP server's tools are connected, use them in place of the commands:

| Command | Tool |
|---|---|
| `heres link`, `heres link diff` | `link`: up to 100 `targets` in one call, one URL each, in order |
| `heres`, `heres diff` | `open`, with a note's place fields: `commit`, `uncommitted`, `base`, `mergeBase` |
| `heres notes` | `show_notes` |
| `heres notes --keep` | `keep_notes`, with each `image` an absolute path; listed only while the repository's mode asks for version notes |
| `heres selection [--all]` | `read_selection` |
| `heres selection --wait` | `wait_for_selection` |
| `heres review [--all]` | `read_reviews` |
| `heres review --wait` | `wait_for_review` |
| `heres review reply` | `reply_to_review` |
| `heres worktrees [--all]` | `read_worktrees` |

Before a tool's first use, read its command's file in this folder: the arguments mean what the command's options and input do, and the output is the same JSON. The differences:

- `repo`, a folder in the repository, stands for the current directory; without it the tools use the session's project folder.
- `file` is relative to the repository's top level, as in a note, not to the current directory.
- A place without `commit` or `uncommitted` is the repository itself.
- Errors are tool results with the commands' messages, without `heres:`. A mistake names the argument to fix, such as `targets[1].lines`. A wait's timeout is one: ask the user rather than waiting again.

## A channel notice from Heres

In a Claude Code session that loaded Heres as a channel, the user's Send (⌘↩) or Send Review (⇧⌘↩) arrives as a `<channel>` message, with `source="heres"` from a server added by hand or `source="plugin:heres:heres"` from the plugin's, when it comes from the worktree the session works in, or from a worktree of the repository where no session works. It names the Send by its `kind`, `selection` or `review`, and its `id`, without what was sent.

1. Call `take_send` with its `id` right away.
2. When it says another session, a wait or a prompt already took the Send, do nothing more.
3. Otherwise handle what it returns as a Send that came with the prompt: a selection as the one the user means, as `selection.md` describes; a review by fixing what each comment asks and replying to each with `reply_to_review`, as `reviews.md` describes.
