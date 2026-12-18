# Comments in file views

Heres shows tables, workbooks, settings files, notebooks, Word documents, PDFs and slide decks as the user reads them, and the user comments on what they show. Such a comment has the fields `reviews.md` lists, and one place among these, each on `side`, the version the user saw:

- `range`: cells in A1 notation, such as `B4` or `B4:C6`. In a CSV or TSV file, row 1 is the first record, a header included, as a spreadsheet opening it counts. A record may span lines; `lines` gives them exactly. In a workbook, `sheet` names the sheet; a `sheet` without `range` is on the whole sheet.
- `values`: the range's cells, row by row, as Heres' grid shows them. Dates are `YYYY-MM-DD`, percents end in `%`, other numbers show as Excel's General format does, and a formula without a value shows `=` and its formula. Texts are cut at 200 characters with "…". Absent for large ranges and in the compact form.
- `setting`: a path from the document's root. Strings are keys, integers are list positions from 0 on `side`: `["plans", 1, "price"]` is `plans[1].price`.
- `cell`: a notebook cell's number from 1; `cellId`, its `id`, to edit it by when present.
- `paragraph`: a Word paragraph's number, counted from 1 over every paragraph of the document's body in order, those in tables included, not those in text boxes, headers, footers or notes. Trust the quote's words over the number.
- `pdfPage`: the page's position in the file, not its printed number. A PDF is often built from another file: change that source when there is one.
- `slide`: the slide's position, hidden slides included. A quote may be in its speaker notes.

A `quote` comes with a notebook cell, a paragraph, a PDF page or a slide when the user selected text in it.

## Finding it

- Text files (CSV, TSV, settings, notebooks) carry `lines` and `diffLines` up to 400 lines, as other comments do: find the lines by `diffLines`' text. Over 400 lines, the other fields locate the comment.
- Binary files (workbooks, Word documents, PDFs, decks) carry neither: read them with a library, such as openpyxl, python-docx or python-pptx, at the place the fields give.
- Look on `side`: on `old`, the place is in the version before the change.

## Acting on it

- "Undo this change." on cells or a setting asks you to restore what the version before the change had there: the commit's first parent, `HEAD` for the uncommitted changes, or `base` for a range, read with `git show <rev>:<file>`. On `old`, put back what was removed. On `new`, take out what was added, or put back the old value.
- "Keep this change." asks you to leave it as it is. Reply that it stays.
- Read `screenshot` before fixing, as `rendered.md` says, and reply as `reviews.md` describes.
