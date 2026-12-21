# Keeping notes with a version

Keep notes only when the session's instructions ask for them: after committing a task that changes what an app's screens, an email, a bot's messages or a server's responses show or do. Heres shows changed web pages of a static site, documents and images itself, so they need none.

Once the task's commit is made, run `heres notes --keep` from the repo's folder. It reads a set as JSON from stdin, or from a file given as its argument. Pass it through a quoted heredoc:

````sh
heres notes --keep <<'EOF'
{
  "title": "Friendlier renewal reminder",
  "notes": [
    {"commit": "HEAD", "image": "/tmp/reminder.png", "text": "The reminder now asks before renewing, with a button to keep the plan."},
    {"commit": "HEAD", "file": "server/reminders.py", "lines": "40-52", "text": "The email a customer gets:\n\n```\nSubject: Your plan renews on 3 May\n\nHi Sam, …\n```"},
    {"commit": "HEAD", "text": "All 48 tests pass, and the reminder shows correctly on a small phone screen."}
  ]
}
EOF
````

- Fields: those of a note on a commit in `notes.md` (`commit`, `file`, `lines`, `side`, `text`, and the set's `title`), plus `image`.
- Every note has `commit`, all naming the same commit. `uncommitted`, `base` and `mergeBase` are refused.
- `image`: a path from the current directory, or absolute.

It prints `Kept 3 notes with a1b2c3d.` and works without Heres running, never opening it.

## Images

- PNG or JPEG, up to 10 MiB each, at most 20 per set.
- The iOS Simulator: `xcrun simctl io booted screenshot <file>.png`.
- An Android emulator: `adb exec-out screencap -p > <file>.png`.
- An HTML email: `qlmanage -t -s 1200 -o <folder> <email>.html`, which writes `<folder>/<email>.html.png`.

## Writing

- Plain words, for someone who doesn't program.
- One point per note, in a sentence or two.
- Examples, such as a request and its response, an email or a short conversation, as fenced code blocks.
- Checks as their results in a sentence, such as "All 48 tests pass."
- The limits and the Markdown subset are those of `notes.md`.

Heres keeps every set beside the version and shows it with the version; keeping one never changes what the window shows. Over MCP, `keep_notes` does the same, with each `image` an absolute path.

## Errors

- Exit 2: a mistake in the input; the message names the place to fix, such as `notes[1].image`.
- Exit 1: a revision that names no commit, a folder without git, or a set that couldn't be written. Fix the revision; relay the others to the user.
