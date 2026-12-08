# Showing notes

Run `heres notes [--background]` from the repo's folder only when the user asks to be walked through changes or history, such as a branch's work or how a feature evolved, or for notes or an explanation in Heres. It reads a note set as JSON from stdin, or from a file given as its argument. Pass the JSON through a quoted heredoc, so the shell leaves the text as written:

```sh
heres notes <<'EOF'
{
  "title": "How renames are parsed",
  "notes": [
    {"commit": "HEAD~2", "text": "This commit adds rename detection."},
    {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Pairs each `R` entry with its old path."},
    {"uncommitted": true, "file": "web/js/main.js", "lines": "12", "side": "old", "text": "This line is replaced below."},
    {"base": "main", "commit": "HEAD", "mergeBase": true, "file": "README.md", "text": "The branch's doc change."}
  ]
}
EOF
```

- `title`: optional, one line.
- `notes`: in the order the user steps through them. Each has:
  - `commit`: any revision, compared with its first parent; or `"uncommitted": true`, the uncommitted changes against HEAD. One of the two, not both.
  - `base`: a revision that makes the note's place a range, as `heres diff <base> <commit>` compares, or `heres diff <base>` with `uncommitted`.
  - `mergeBase`: `true` compares with the merge base of `base` and `commit`, or of `base` and HEAD with `uncommitted`. It needs `base`.
  - `file`: a path relative to the repo's top level, as git prints it, not to the current directory.
  - `lines`: `"<n>[-<m>]"`, one line or a range of lines in the file's diff. It needs `file`.
  - `side`: `"new"`, the default, numbers the lines in the commit, the working tree or a range's head; `"old"` in the parent, HEAD or a range's base. It needs `lines`.
  - `text`: the note, in the Markdown subset below.
- `--background`: updates Heres without bringing it to the front.

Heres shows the first note as `heres` or `heres diff` would show its place, file and lines. The user steps through the set from a bar below the toolbar; each note shows as a card under its lines, at the top of the file's diff, or under the commit's details. A new set replaces the one the window shows. Notes live in the window only: Heres writes nothing to the repo, and a set is gone once the user closes it or the window.

## Writing notes

- One point per note, in a few sentences. For a tour, order the notes as the user should read them.
- Pin notes to lines the diff shows: changed lines and their context. A note on other lines shows at the top of the diff instead.
- A range note shows on the range the user opens with `heres diff` only when its ends are the same: `"base": "main", "commit": "HEAD", "mergeBase": true` matches `heres diff main...HEAD`.
- Notes stay at their line numbers. After editing lines that notes are on, post the set again.
- Limits: 100 notes, 2,000 characters each, and a 200-character title.
- The Markdown subset: paragraphs, bulleted or numbered lists one level deep, fenced code blocks, inline code, bold and italic. Headings, quotes, tables and links show as typed, so write no links.

## Errors

- Exit 1 with "doesn't name a commit" or "have no merge base": a revision in the input to fix, not a message to relay.
- Exit 2: the message names the place in the input to fix, such as `notes[2].lines`.
