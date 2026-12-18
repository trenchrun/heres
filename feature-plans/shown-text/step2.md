# Step 2 — Python, Swift and Kotlin

## Goal

The shown text of Python, Swift and Kotlin files, tested under node: one lexer per language, reporting step 1's `Literal`s, and `shown-text.js` reading them. Swift's and Kotlin's `print` and `println` count as logs.

## Files affected

| File | Change |
|---|---|
| `web/js/lex-python.js` | New: Python literals |
| `web/js/lex-swift.js` | New: Swift literals |
| `web/js/lex-kotlin.js` | New: Kotlin literals |
| `web/js/shown-text.js` | `languageOf` gains `python`, `swift` and `kotlin`. The leaves read each language's lexer, and `isShownText` treats Swift's and Kotlin's `print` and `println` as logs |
| `web/test/lex-python.test.js` | New |
| `web/test/lex-swift.test.js` | New |
| `web/test/lex-kotlin.test.js` | New |
| `web/test/shown-text.test.js` | The `app` set's Python, Swift and Kotlin files, and the new languages' rules |

## Change surface

```js
/** A Python file's literals in source order. */
export function pythonLiterals(text) // → Literal[]; never throws
/** A Swift file's literals in source order. */
export function swiftLiterals(text) // → Literal[]; never throws
/** A Kotlin file's literals in source order. */
export function kotlinLiterals(text) // → Literal[]; never throws

const literals = swiftLiterals(text);
```

- **`languageOf`** maps `.py` to `python`, `.swift` to `swift`, and `.kt` and `.kts` to `kotlin`.
- **What each lexer follows:**
  - the summary's Lexing rules 1, and 3 to 5;
  - step 1's robustness rule for unterminated literals and deep nesting;
  - step 1's `callee` rule: identifiers before `(`, joined by `.`, with `?.` as `.`.

  They add these details.

### Python

- **Escapes:** `\n`, `\r`, `\t`, `\a`, `\b`, `\f`, `\v`, `\0`, `\\`, `\'`, `\"`, `\xHH`, `\uHHHH`, `\UHHHHHHHH` and octal `\ooo` are decoded. `\N{…}` stays as written. A backslash before a line break removes both. Raw strings decode nothing.
- **An f- or t-string's expression** is the text between its braces, up to the first top-level `!` that isn't `!=`, top-level `:` or final `=`. A literal inside it is reported after the string, and Python 3.12's same-quote nesting is read.
- **`doc`:** a string, or an implicit concatenation of strings, that starts a logical line and ends it. A logical line ends at a newline outside brackets, at `;`, or at a comment.
- **`name`:** a keyword argument `x=` inside a call, an assignment's last identifier (`x = "…"`, `self.x = "…"`), or an annotated assignment (`x: str = "…"`).
- **Roles:**
  - `key` is a dict entry's first literal, after `{` or `,`, followed by `:`; or a literal alone in a subscript after an operand;
  - `compare` is a literal beside `==`, `!=`, `in`, `not in`, `is` or `is not`;
  - `case` is a literal after `case`, up to its `:`.

### Swift

- **Escapes:** `\0`, `\\`, `\t`, `\n`, `\r`, `\"`, `\'` and `\u{…}` are decoded.
- **Multi-line strings:**
  - the line break after the opening `"""` is dropped, and so is the one before the closing `"""`;
  - each line loses the closing delimiter's indentation;
  - a line ending in `\` joins the next.
- **Raw strings** with *n* `#` escape and interpolate only with `\` followed by *n* `#`.
- **An interpolation's expression** is its text up to its first top-level `,`, so `\(date, style: .date)` reads `date`.
- **`name`:** an argument label `label:` before the literal in a call, or an assignment's last identifier.
- **Roles:**
  - `key` is a dictionary literal's key, after `[` or `,`, followed by `:`; or a literal alone in a subscript after an operand;
  - `compare` is a literal beside `==`, `!=` or `~=`;
  - `case` is a literal between `case` and its `:`.
- **Skipped:** `#/…/#` regular expressions and `#if` lines. A bare `/` is an operator.

### Kotlin

- **Escapes:** `\t`, `\b`, `\n`, `\r`, `\'`, `\"`, `\\`, `\$` and `\uHHHH` are decoded.
- **Templates:** `$` followed by an identifier is an interpolation of that identifier. `${…}` is an interpolation of its text.
- **`.trimIndent()`:**
  - removes the first and last lines when blank;
  - removes the smallest indentation of the non-blank lines from each line.
- **`.trimMargin()`** and `.trimMargin("…")`:
  - remove the first and last lines when blank;
  - remove each line's leading whitespace and the margin prefix, `|` by default.
- **`name`:** a named argument `x =` inside a call, or an assignment's last identifier, `val`, `var` and property assignments included.
- **Roles:**
  - `key` is a literal alone in a subscript after an operand, or a literal before the infix `to`;
  - `compare` is a literal beside `==`, `!=`, `===` or `!==`;
  - `case` is a literal in a `when` branch's conditions, up to its `->`.
- **Skipped:** character literals, such as `'a'` and `'\n'`.

### Shown text

- **`shownTextLeaves`** reads each language's lexer.
- **`isShownText`:** a callee whose first segment is `print` or `println` is a log in `swift` and `kotlin`, and text in `python`.

## Verification

`node --test 'web/test/**/*.test.js'`:

- **`lex-python.test.js`:**
  - each prefix's case;
  - bytes, raw, and triple quotes;
  - f-strings with `{{`, `{x!r}`, `{price:.2f}`, `{x=}`, and nested same-quote strings;
  - docstrings of modules, classes and functions;
  - a string used as a comment;
  - implicit concatenation as a statement, and as an argument;
  - each role, keyword arguments, and annotated assignments;
  - every unterminated form.
- **`lex-swift.test.js`:**
  - escapes and `\u{1F43E}`;
  - interpolations with nested parentheses, strings and labels;
  - multi-line indentation, with a `\` line continuation;
  - raw strings with one and two `#`, and their interpolation;
  - nested block comments;
  - `#/…/#` skipped;
  - dictionary keys against a ternary inside `[…]`;
  - `case` lists;
  - argument labels;
  - every unterminated form.
- **`lex-kotlin.test.js`:**
  - `$name` against `$` followed by a non-identifier;
  - `${…}` with nested braces and strings;
  - raw strings with templates;
  - `trimIndent` and `trimMargin` with the default and a custom prefix;
  - character literals skipped;
  - nested block comments;
  - `to` and subscripts;
  - `when` branches;
  - named arguments;
  - every unterminated form.
- **Every lexer:** every side of its language in `app.json`, cut at every 97th character, returns without throwing.
- **`shown-text.test.js`:**
  - `print` and `println` in each language;
  - on the `app` set at "Start the app", in order:
    - the exact texts of `RenewalView.swift`, `RenewalScreen.kt`, `server/reminders.py` and `server/prices.py`;
    - the uncommitted `ReminderWorker.kt`'s, through `recordedUncommitted`.

    None of these appear:
    - a log, `print` in Swift, or `println` in Kotlin;
    - a docstring, or a bytes literal;
    - an image or symbol name, a `forKey`, or an `NSLocalizedString` key;
    - a `comment:`, a URL;
    - a dictionary or map key;
    - a `case` or `when` value;
    - a compared value.

    Python's `print` text and `_("…")` text appear.
  - The terms blurb's and the trimmed raw string's lines, in their leaves.
  - Step 1's JavaScript expectations unchanged.

## Left for later

- Translation files, and `proseDiff` reading code: step 3.
