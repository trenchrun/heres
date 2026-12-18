/** Parses Markdown documents into leaf blocks with their containers and source lines, for Rendered Markdown. */

import { parseInline, referenceKey } from './markdown.js';

/** @typedef {import('./markdown.js').Run} Run */
/** @typedef {{ type: 'quote' } | { type: 'list', ordered: boolean, start: number, style?: 'a'|'A'|'i'|'I' } | { type: 'item', task: 'open'|'done'|null }
             | { type: 'table', align: ('left'|'center'|'right'|null)[] }} Container */
/** @typedef {{ type: 'heading', level: number, runs: Run[] } | { type: 'paragraph', runs: Run[] } | { type: 'code', info: string, text: string }
             | { type: 'rule' } | { type: 'frontMatter', text: string } | { type: 'html', text: string }
             | { type: 'row', header: boolean, cells: Run[][] }} LeafContent */
/** @typedef {LeafContent & { containers: Container[], lines: [number, number], paragraph?: number }} Leaf   paragraph: a Word paragraph's number from 1 */

const BLANK = /^[ \t]*$/;
const FENCE = /^( {0,3})(`{3,}|~{3,})(.*)$/;
const ATX = /^ {0,3}(#{1,6})(?:[ \t]+(.*))?$/;
const SETEXT = /^ {0,3}(=+|-+)[ \t]*$/;
const RULE = /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/;
const QUOTE = /^ {0,3}> ?(.*)$/;
const LIST_ITEM = /^( {0,3})([-+*]|\d{1,9}[.)])(?:([ \t]+)(.*))?$/;
const TASK = /^\[([ xX])\][ \t]+(?=\S)/;
const HTML = /^ {0,3}<(?:[A-Za-z][A-Za-z0-9-]*(?:[\s/>]|$)|\/[A-Za-z][A-Za-z0-9-]*\s*>|!--|\?|![A-Za-z])/;
const DELIMITER_CELL = /^:?-+:?$/;
const REFERENCE = /^ {0,3}\[((?:[^\]\\]|\\.)+)\]:[ \t]*(<[^>]*>|\S+)(?:[ \t]+("[^"]*"|'[^']*'|\([^)]*\)))?[ \t]*$/;

/** Parses a Markdown document into its leaf blocks, outermost container first, each with its first and last source line from 1. */
export function parseDocument(text) {
  const lines = text.split('\n').map((line, index) => ({ text: expandIndent(line.endsWith('\r') ? line.slice(0, -1) : line), number: index + 1 }));
  const leaves = [];
  const references = new Map();
  let start = 0;
  if (lines[0].text.trimEnd() === '---') {
    const close = lines.findIndex((line, index) => index > 0 && line.text.trimEnd() === '---');
    if (close !== -1) {
      const body = lines.slice(1, close).map((line) => line.text);
      leaves.push({ type: 'frontMatter', text: body.join('\n'), containers: [], lines: [1, close + 1] });
      start = close + 1;
    }
  }
  parseBlocks(lines.slice(start), [], leaves, references);
  return leaves.map((leaf) => inlined(leaf, references));
}

// a container's lines, its prefixes removed, into raw leaves; inline text is parsed once every reference definition is known
function parseBlocks(lines, containers, leaves, references) {
  let paragraph = null;
  let at = 0;
  while (at < lines.length) {
    const { text, number } = lines[at];
    if (BLANK.test(text)) {
      paragraph = null;
      at++;
      continue;
    }
    const indent = text.length - text.trimStart().length;
    let match;
    if (paragraph !== null && (match = text.match(SETEXT))) {
      Object.assign(paragraph, { type: 'heading', level: match[1][0] === '=' ? 1 : 2 });
      paragraph.lines[1] = number;
      paragraph = null;
      at++;
    } else if (indent >= 4) {
      if (paragraph !== null) {
        paragraph.raw.push(text);
        paragraph.lines[1] = number;
        at++;
      } else {
        at = indentedCode(lines, at, containers, leaves);
      }
    } else if ((match = text.match(FENCE)) && !(match[2][0] === '`' && match[3].includes('`'))) {
      at = fencedCode(lines, at, match, containers, leaves);
      paragraph = null;
    } else if ((match = text.match(ATX))) {
      const content = (match[2] ?? '').replace(/(?:^|[ \t]+)#+[ \t]*$/, '').trim();
      leaves.push({ type: 'heading', level: match[1].length, raw: [content], containers, lines: [number, number] });
      paragraph = null;
      at++;
    } else if (RULE.test(text)) {
      leaves.push({ type: 'rule', containers, lines: [number, number] });
      paragraph = null;
      at++;
    } else if (QUOTE.test(text)) {
      at = quote(lines, at, containers, leaves, references);
      paragraph = null;
    } else if ((match = listItem(text)) && (paragraph === null || match.interrupts)) {
      at = list(lines, at, containers, leaves, references);
      paragraph = null;
    } else if (paragraph === null && HTML.test(text)) {
      let end = at;
      while (end + 1 < lines.length && !BLANK.test(lines[end + 1].text)) end++;
      const body = lines.slice(at, end + 1).map((line) => line.text);
      leaves.push({ type: 'html', text: body.join('\n'), containers, lines: [number, lines[end].number] });
      at = end + 1;
    } else if (tableAlign(lines, at) !== null) {
      at = table(lines, at, containers, leaves);
      paragraph = null;
    } else if (paragraph === null && (match = text.match(REFERENCE))) {
      const key = referenceKey(match[1]);
      const href = match[2].startsWith('<') ? match[2].slice(1, -1) : match[2];
      if (!references.has(key)) references.set(key, { href, title: match[3]?.slice(1, -1) ?? null });
      at++;
    } else if (paragraph !== null) {
      paragraph.raw.push(text);
      paragraph.lines[1] = number;
      at++;
    } else {
      paragraph = { type: 'paragraph', raw: [text], containers, lines: [number, number] };
      leaves.push(paragraph);
      at++;
    }
  }
}

function indentedCode(lines, at, containers, leaves) {
  let end = at;
  for (let next = at + 1; next < lines.length; next++) {
    const { text } = lines[next];
    if (BLANK.test(text)) continue;
    if (text.length - text.trimStart().length < 4) break;
    end = next;
  }
  const body = lines.slice(at, end + 1).map((line) => line.text.slice(4));
  leaves.push({ type: 'code', info: '', text: body.join('\n'), containers, lines: [lines[at].number, lines[end].number] });
  return end + 1;
}

// an unclosed fence runs to the container's end, without its trailing blank lines
function fencedCode(lines, at, [, indent, fence, info], containers, leaves) {
  const closing = new RegExp(`^ {0,3}${fence[0] === '`' ? '`' : '~'}{${fence.length},}[ \\t]*$`);
  let close = at + 1;
  while (close < lines.length && !closing.test(lines[close].text)) close++;
  let end = close;
  if (close === lines.length) {
    end = lines.length - 1;
    while (end > at && BLANK.test(lines[end].text)) end--;
  }
  const body = lines.slice(at + 1, Math.min(close, end + 1)).map((line) => stripSpaces(line.text, indent.length));
  leaves.push({ type: 'code', info: info.trim(), text: body.join('\n'), containers, lines: [lines[at].number, lines[end].number] });
  return Math.max(close, end) + 1;
}

function quote(lines, at, containers, leaves, references) {
  const body = [];
  let end = at;
  for (; end < lines.length; end++) {
    const { text, number } = lines[end];
    const match = text.match(QUOTE);
    if (match) body.push({ text: match[1], number });
    else if (!BLANK.test(text) && !BLANK.test(body.at(-1).text) && !startsBlock(text)) body.push({ text, number });
    else break;
  }
  parseBlocks(body, [...containers, { type: 'quote' }], leaves, references);
  return end;
}

// consecutive items with the same kind of marker, blank lines between them included
function list(lines, at, containers, leaves, references) {
  const first = listItem(lines[at].text);
  const container = { type: 'list', ordered: first.ordered, start: first.start };
  let next = at;
  for (;;) {
    const marker = listItem(lines[next].text);
    const body = [{ text: marker.text, number: lines[next].number }];
    let end = next + 1;
    for (; end < lines.length; end++) {
      const { text, number } = lines[end];
      const indent = text.length - text.trimStart().length;
      if (BLANK.test(text)) body.push({ text: '', number });
      else if (indent >= marker.width) body.push({ text: text.slice(marker.width), number });
      else if (!BLANK.test(body.at(-1).text) && !startsBlock(text) && listItem(text) === null) body.push({ text: text.trimStart(), number });
      else break;
    }
    const task = body[0].text.match(TASK);
    if (task) body[0].text = body[0].text.slice(task[0].length);
    const item = { type: 'item', task: task === null ? null : task[1] === ' ' ? 'open' : 'done' };
    parseBlocks(body, [...containers, container, item], leaves, references);
    next = end;
    const following = next < lines.length ? listItem(lines[next].text) : null;
    if (following === null || following.kind !== first.kind) return next;
  }
}

// a list marker's kind, number, content and content column, and whether it may interrupt a paragraph
function listItem(text) {
  const match = text.match(LIST_ITEM);
  if (match === null || RULE.test(text)) return null;
  const [, indent, marker, spacing = '', content = ''] = match;
  if (spacing === '' && content !== '') return null;
  const ordered = /\d/.test(marker[0]);
  const empty = content.trim() === '';
  // content after five or more spaces is indented code, one space past the marker
  const wide = spacing.length >= 5 || empty;
  return {
    kind: ordered ? marker.at(-1) : marker,
    ordered,
    start: ordered ? Number(marker.slice(0, -1)) : 1,
    text: wide && !empty ? ' '.repeat(spacing.length - 1) + content : content,
    width: indent.length + marker.length + (wide ? 1 : spacing.length),
    interrupts: !empty && (!ordered || marker.slice(0, -1) === '1'),
  };
}

function startsBlock(text) {
  const fence = text.match(FENCE);
  const item = listItem(text);
  return Boolean(fence || ATX.test(text) || RULE.test(text) || QUOTE.test(text) || item?.interrupts);
}

function table(lines, at, containers, leaves) {
  const align = tableAlign(lines, at);
  const container = { type: 'table', align };
  const cells = (text) => {
    const row = splitRow(text);
    return align.map((_, index) => row[index] ?? '');
  };
  const row = (header, first, last) => ({
    type: 'row',
    header,
    rawCells: cells(lines[first].text),
    containers: [...containers, container],
    lines: [lines[first].number, lines[last].number],
  });
  leaves.push(row(true, at, at + 1));
  let end = at + 2;
  for (; end < lines.length && !BLANK.test(lines[end].text) && !startsBlock(lines[end].text); end++) leaves.push(row(false, end, end));
  return end;
}

// the alignments of a table whose header row is at `at`, when the next line is a delimiter row of as many cells, else null
function tableAlign(lines, at) {
  const header = lines[at].text;
  const delimiter = lines[at + 1]?.text;
  if (!header.includes('|') || delimiter === undefined || !delimiter.includes('|')) return null;
  const cells = splitRow(delimiter);
  if (!cells.every((cell) => DELIMITER_CELL.test(cell)) || cells.length !== splitRow(header).length) return null;
  return cells.map((cell) => {
    const [left, right] = [cell.startsWith(':'), cell.endsWith(':')];
    return left && right ? 'center' : left ? 'left' : right ? 'right' : null;
  });
}

// a row's cells, split at unescaped pipes, without its outer pipes; an escaped pipe is a pipe in its cell
function splitRow(text) {
  const cells = [''];
  for (let at = 0; at < text.length; at++) {
    if (text[at] === '\\' && text[at + 1] === '|') cells[cells.length - 1] += text[++at];
    else if (text[at] === '|') cells.push('');
    else cells[cells.length - 1] += text[at];
  }
  if (cells[0].trim() === '') cells.shift();
  if (cells.length > 0 && cells.at(-1).trim() === '' && /\|[ \t]*$/.test(text.replace(/\\\|/g, ''))) cells.pop();
  return cells.map((cell) => cell.trim());
}

function inlined(leaf, references) {
  const options = { document: true, references };
  const { raw, rawCells, ...rest } = leaf;
  if (raw !== undefined) return { ...rest, runs: parseInline(raw.join('\n'), options) };
  if (rawCells !== undefined) return { ...rest, cells: rawCells.map((cell) => parseInline(cell, options)) };
  return rest;
}

function stripSpaces(text, count) {
  let at = 0;
  while (at < count && text[at] === ' ') at++;
  return text.slice(at);
}

// tabs in a line's indentation become spaces to the next multiple of four columns
function expandIndent(line) {
  return line.replace(/^[ \t]+/, (indentation) => {
    let expanded = '';
    for (const char of indentation) expanded += char === '\t' ? ' '.repeat(4 - (expanded.length % 4)) : ' ';
    return expanded;
  });
}
