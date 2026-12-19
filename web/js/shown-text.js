import { javascriptLiterals } from './lex-javascript.js';
import { kotlinLiterals } from './lex-kotlin.js';
import { pythonLiterals } from './lex-python.js';
import { swiftLiterals } from './lex-swift.js';

/** @typedef {import('./lex-javascript.js').Literal} Literal */
/** @typedef {import('./markdown.js').Run} Run */
/** @typedef {import('./markdown-document.js').Leaf} Leaf */

const LANGUAGES = {
  js: 'javascript', mjs: 'javascript', cjs: 'javascript', jsx: 'javascript', ts: 'typescript', mts: 'typescript', cts: 'typescript', tsx: 'tsx',
  py: 'python', swift: 'swift', kt: 'kotlin', kts: 'kotlin',
};
const LEXERS = {
  javascript: (text) => javascriptLiterals(text, { jsx: true }),
  typescript: (text) => javascriptLiterals(text, { typescript: true }),
  tsx: (text) => javascriptLiterals(text, { jsx: true, typescript: true }),
  python: pythonLiterals,
  swift: swiftLiterals,
  kotlin: kotlinLiterals,
};
const SHOWN_KINDS = new Set(['string', 'template', 'jsxText', 'jsxAttribute']);
const LOGS = new Set([
  'console', 'logger', 'logging', 'log', 'Log', 'LOG', 'Logger', 'os_log', 'NSLog', 'Timber',
  'debugPrint', 'dump', 'assert', 'assertionFailure', 'precondition', 'preconditionFailure', 'fatalError',
]);
// logs only in these languages; Python's print shows text in scripts
const PRINTS = new Set(['print', 'println']);
const PRINTING_LANGUAGES = new Set(['swift', 'kotlin']);
const NAME_CALLS = new Set([
  'require', 'Image', 'UIImage', 'NSImage', 'Color', 'UIColor', 'URL', 'fetch',
  'querySelector', 'querySelectorAll', 'getElementById', 'getElementsByClassName', 'addEventListener', 'removeEventListener',
  'setAttribute', 'getAttribute', 'removeAttribute', 'getItem', 'setItem', 'removeItem', 'getenv',
]);
const CODE_NAMES = new Set([
  'className', 'class', 'style', 'id', 'key', 'ref', 'href', 'src', 'srcSet', 'type', 'name', 'method', 'rel', 'target', 'role', 'as', 'variant',
  'size', 'color', 'icon', 'testID', 'testId', 'systemName', 'systemImage', 'named', 'forKey', 'comment', 'identifier', 'accessibilityIdentifier',
  'font', 'url', 'path', 'route', 'locale', 'lang', 'encoding',
]);
const SPOKEN_ARIA = new Set(['aria-label', 'aria-description', 'aria-placeholder', 'aria-roledescription']);
const LETTER = /\p{L}/u;
const CASELESS_WORD = /^[\p{Lo}\p{Lm}\p{M}\p{P}]+$/u;
const CAPITALIZED_WORD = /^\p{Lu}[\p{Ll}'’]*(?:-\p{Ll}[\p{Ll}'’]*)?[.!?…:]?$/u;
const ACRONYM = /^\p{Lu}{2,4}$/u;
const SQL = /^(?:SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|WITH) /;
const CODE_WORD = /[\d\-_./:#=[\]{}()<>$@]/;
// a String Catalog's substitution and its variations' %arg come first, so %#@ doesn't end the substitution as a specifier
const SPECIFIER = /%(?:\d+\$)?#@[^\s%@]+@|%arg(?!\w)|%(?:\d+\$)?[-+#0]?\d*(?:\.\d+)?(?:hh|h|ll|l|q|L|z|t|j)?[@dDiuUxXoOfFeEgGcCsSp]|%%/g;
const LINE_BREAKS = /\r\n|[\n\r\u2028\u2029]/g;
const MAX_EXPRESSION = 40;

/** A code path's language by its extension, ignoring case: javascript (JSX read), typescript (no JSX), tsx, python, swift or kotlin; else null. */
export function languageOf(path) {
  const name = path.slice(path.lastIndexOf('/') + 1);
  const dot = name.lastIndexOf('.');
  return dot > 0 ? LANGUAGES[name.slice(dot + 1).toLowerCase()] ?? null : null;
}

/** Whether a literal is shown text in a language, by the summary's rules. */
export function isShownText(literal, language) {
  if (!SHOWN_KINDS.has(literal.kind) || literal.role) return false;
  if (literal.callee) {
    const segments = literal.callee.split('.');
    if (LOGS.has(segments[0]) || NAME_CALLS.has(segments.at(-1))) return false;
    if (PRINTS.has(segments[0]) && PRINTING_LANGUAGES.has(language)) return false;
  }
  if (literal.name && holdsCode(literal.name)) return false;
  return looksShown(literal.parts.filter((part) => typeof part === 'string').join(''));
}

/** A text's runs: its parts as plain runs, interpolations and printf-style specifiers as code runs. */
export function textRuns(parts) {
  /** @type {Run[]} */
  const runs = [];
  const push = (run) => {
    const last = runs.at(-1);
    if (run.text === '') return;
    if (!run.code && !run.break && last !== undefined && !last.code && !last.break) last.text += run.text;
    else runs.push(run);
  };
  for (const part of parts) {
    if (typeof part !== 'string') {
      push({ text: cut(part.expression.replace(/\s+/g, ' ').trim()), code: true });
      continue;
    }
    for (const piece of part.split(/(\s+)/)) {
      if (piece === '') continue;
      if (/^\s/.test(piece)) {
        const breaks = piece.match(LINE_BREAKS)?.length ?? 0;
        if (breaks === 0) push({ text: ' ' });
        for (let count = 0; count < breaks; count++) push({ text: '\n', break: true });
        continue;
      }
      let at = 0;
      for (const match of piece.matchAll(SPECIFIER)) {
        push({ text: piece.slice(at, match.index) });
        push({ text: match[0], code: true });
        at = match.index + match[0].length;
      }
      push({ text: piece.slice(at) });
    }
  }
  return runs;
}

/** A code file's side as prose leaves: its shown texts joined by shared lines, one paragraph each; [] for a path without a language. */
export function shownTextLeaves(text, path) {
  const language = languageOf(path);
  if (language === null) return [];
  const starts = lineStarts(text);
  /** @type {Leaf[]} */
  const leaves = [];
  for (const literal of LEXERS[language](text)) {
    if (!isShownText(literal, language)) continue;
    const first = lineOf(starts, literal.start);
    const last = lineOf(starts, Math.max(literal.start, literal.end - 1));
    const runs = textRuns(literal.parts);
    const leaf = leaves.at(-1);
    if (leaf !== undefined && first <= leaf.lines[1]) {
      leaf.runs.push({ text: '\n', break: true }, ...runs);
      leaf.lines[1] = Math.max(leaf.lines[1], last);
    } else {
      leaves.push({ type: 'paragraph', runs, containers: [], lines: [first, last] });
    }
  }
  return leaves;
}

function holdsCode(name) {
  if (CODE_NAMES.has(name) || name.startsWith('data-')) return true;
  return name.startsWith('aria-') && !SPOKEN_ARIA.has(name);
}

function looksShown(text) {
  if (!LETTER.test(text)) return false;
  const trimmed = text.trim();
  if (!/\s/.test(trimmed)) return CASELESS_WORD.test(trimmed) || CAPITALIZED_WORD.test(trimmed) || ACRONYM.test(trimmed);
  if (SQL.test(trimmed)) return false;
  return !trimmed.split(/\s+/).every((word) => CODE_WORD.test(word));
}

function cut(expression) {
  if (expression.length <= MAX_EXPRESSION) return expression;
  const code = expression.charCodeAt(MAX_EXPRESSION - 1);
  const end = code >= 0xd800 && code <= 0xdbff ? MAX_EXPRESSION - 1 : MAX_EXPRESSION;
  return `${expression.slice(0, end)}…`;
}

function lineStarts(text) {
  const starts = [0];
  for (let at = text.indexOf('\n'); at >= 0; at = text.indexOf('\n', at + 1)) starts.push(at + 1);
  return starts;
}

function lineOf(starts, offset) {
  let [low, high] = [0, starts.length - 1];
  while (low < high) {
    const middle = (low + high + 1) >> 1;
    if (starts[middle] <= offset) low = middle;
    else high = middle - 1;
  }
  return low + 1;
}
