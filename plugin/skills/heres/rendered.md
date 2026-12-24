# Rendered comments

Besides diff lines and files, the user comments on what they see in Heres' rendered views: text they select in rendered Markdown, a Reading view, or a code or translation file's text view, text on a website page, or an element they pin on it. Such a comment has the fields `reviews.md` lists, and these, each absent when it doesn't apply. Any comment, not only a rendered one, may carry `picture`:

- `quote`: the text the user selected, or the pinned element's text, as it reads, whitespace runs as one space. A quote ending in "…" was cut: match the words before it.
- `side`: the version the user saw. `new` is the version after the change. `old` is the version before it: the text a change removed, or the website's Before page.
- `page`: the website address the comment was made on, its path and query, such as `/about/?tab=team`; `file` is the HTML file that serves it, absent on a page the project's server built. A comment with `page` but no `quote` or `element` is on the whole page.
- `element`: the pinned element, or the one holding the selected text, with `path`, a CSS selector, and `html`, the start of its HTML, cut with "…". `html` is absent in the compact form, as `diffLines` is.
- `screenshot`: the absolute path of a PNG of what the user saw, cropped around the passage or the element, with its pin drawn.
- `picture`: a picture the user added, such as a screenshot from their phone or the Simulator: `path`, a PNG in Heres' screenshots folder, and `rect`, the area they marked, `{x, y, width, height}` in its pixels, outlined in red on the picture. Absent without a mark.

## Finding the passage

- Search the file for the quote's words, not the quote as a whole: Markdown formatting, links, line breaks or HTML tags may separate them in the source.
- In a code file, the quote holds the text of string literals or JSX text as Heres shows it: escapes decoded, and each interpolation as its expression, such as `name` for `\(name)` or `${name}`. Texts sharing a line show one per line, so a space separates them in the quote. Search the words between interpolations, and the `lines`, which hold the literal.
- In a translation file, the quote is the text of one or more rows, with the key when it was selected. `lines` hold the entry.
- Look on the comment's `side`. Text on `old` is gone from the version after the change: find it in the version before it, and where it stood.
- `lines` and `diffLines` locate the passage when present. On a page comment, `lines` are the lines of the element's tag in `file`, when Heres found it, without `diffLines`. The file may have changed since the comment: trust the quote's words over the numbers.
- Without `lines`, find an element by its `html`, the id and classes in its `path`, or its `quote`. A site's script may have made it, so it may not be in the HTML file.
- With `page` but no `file`, the project's server built the page: search the project for the quote's words, or the element's classes and id, starting from the route's file, such as `app/quotes/page.tsx` for `/quotes`. Don't expect its HTML in one file: components, layouts and data make it.

## Acting on it

- Read `screenshot` before fixing the comment: it shows what the comment is about, often how the passage looks. In Claude Code, reading it may ask the user for permission, since it sits in Heres' folder rather than the project.
- Read `picture` as you read `screenshot`: it often shows what Heres can't, such as an app's screen. The outlined area is what the comment is about.
- "Undo this change." asks you to restore what the version before the change had at the quote: put back text quoted on `old`, or take out or revert text quoted on `new`.
- "Keep this change." asks you to leave the change as it is. Reply that it stays.
- Reply to each comment as `reviews.md` describes.
