/** Parses note text's Markdown subset (paragraphs, one-level lists, fenced code, inline code, bold and italic) and documents' inline Markdown. */

/** @typedef {{ text: string, code?: true, strong?: true, em?: true, underline?: true, strike?: true, link?: string,
               image?: { src: string, title: string|null, crc?: number }, placeholder?: Placeholder, break?: true }} Run   placeholder: text '' */
/** @typedef {'chart'|'diagram'|'shape'|'textBox'|'video'|'sound'|'object'} Placeholder   what an Office file holds that a view doesn't show */
/** @typedef {{ type: 'paragraph', lines: Run[][] } | { type: 'list', ordered: boolean, start: number, items: Run[][][] }
             | { type: 'code', text: string }} Block */

const FENCE = /^ {0,3}```/;
const BLANK = /^[ \t]*$/;
const BULLET = /^[-*+] (.*)$/;
const NUMBERED = /^(\d{1,9})[.)] (.*)$/;
const CONTINUATION = /^ {2,}(.*)$/;
const ESCAPED = '\\`*_';
const WORD_BEFORE = /[\p{L}\p{N}]$/u;
const WORD_AFTER = /^[\p{L}\p{N}]/u;
const PUNCTUATION = /^[!-/:-@[-`{-~]$/;
const AUTOLINK = /^<([A-Za-z][A-Za-z0-9+.-]{1,31}:[^\s<>]*)>/;
const EMAIL = /^<([A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*)>/;
const BARE_URL = /^https?:\/\/[^\s<]*[^\s<?!.,:;*_~'")\]]/;
const ENTITY = /^&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});/;
const ENTITIES = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00A0', copy: '©', reg: '®', trade: '™', hellip: '…', mdash: '—', ndash: '–',
  lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', laquo: '«', raquo: '»', middot: '·', bull: '•', deg: '°', times: '×', divide: '÷',
  euro: '€', pound: '£', yen: '¥', cent: '¢', sect: '§', para: '¶', shy: '\u00AD', larr: '←', rarr: '→', uarr: '↑', darr: '↓',
};

/** Parses note text into blocks: paragraphs with their line breaks, one-level lists and fenced code; other Markdown stays as text. */
export function parseMarkdown(text) {
  const lines = text.replace(/\r\n?/g, '\n').split('\n');
  const blocks = [];
  let paragraph = null;
  let list = null;
  let item = null;
  let blank = false;
  for (let at = 0; at < lines.length; at++) {
    const line = lines[at];
    if (FENCE.test(line)) {
      const end = lines.findIndex((candidate, index) => index > at && FENCE.test(candidate));
      const close = end === -1 ? lines.length : end;
      blocks.push({ type: 'code', text: lines.slice(at + 1, close).join('\n') });
      at = close;
      paragraph = list = item = null;
      continue;
    }
    if (BLANK.test(line)) {
      paragraph = null;
      blank = true;
      continue;
    }
    const marker = listMarker(line);
    if (marker !== null) {
      if (list === null || list.ordered !== marker.ordered) {
        list = { type: 'list', ordered: marker.ordered, start: marker.start, items: [] };
        blocks.push(list);
      }
      item = [parseInline(marker.text)];
      list.items.push(item);
      paragraph = null;
    } else if (item !== null && !blank && CONTINUATION.test(line)) {
      item.push(parseInline(line.match(CONTINUATION)[1]));
    } else {
      list = item = null;
      if (paragraph === null) {
        paragraph = { type: 'paragraph', lines: [] };
        blocks.push(paragraph);
      }
      paragraph.lines.push(parseInline(line));
    }
    blank = false;
  }
  return blocks;
}

function listMarker(line) {
  const bullet = line.match(BULLET);
  if (bullet) return { ordered: false, start: 1, text: bullet[1] };
  const numbered = line.match(NUMBERED);
  return numbered ? { ordered: true, start: Number(numbered[1]), text: numbered[2] } : null;
}

/** Parses inline text into runs; `document` adds links, images, strikethrough, autolinks, hard breaks and entities, with reference links from `references`. */
export function parseInline(text, { document = false, references = new Map() } = {}) {
  const line = document ? breaks(text) : text;
  const tokens = [];
  let plain = '';
  const flush = () => {
    if (plain !== '') tokens.push({ text: plain });
    plain = '';
  };
  let at = 0;
  while (at < line.length) {
    const char = line[at];
    let found;
    if (document && char === '\\' && PUNCTUATION.test(line[at + 1] ?? '')) {
      plain += line[at + 1];
      at += 2;
    } else if (char === '\\' && ESCAPED.includes(line[at + 1] ?? '\n')) {
      // an escape stays as typed, and the character it escapes is no marker
      plain += line.slice(at, at + 2);
      at += 2;
    } else if (char === '`') {
      const run = line.slice(at).match(/^`+/)[0];
      const close = closingRun(line, run, at + run.length);
      if (close === -1) {
        plain += run;
      } else {
        flush();
        tokens.push({ code: line.slice(at + run.length, close) });
      }
      at = (close === -1 ? at : close) + run.length;
    } else if (char === '*' || char === '_') {
      const run = line.slice(at).match(char === '*' ? /^\*+/ : /^_+/)[0];
      const end = at + run.length;
      if (char === '_' && WORD_BEFORE.test(line.slice(0, at)) && WORD_AFTER.test(line.slice(end))) {
        plain += run;
      } else {
        flush();
        for (let left = run.length; left > 0; left -= 2) tokens.push({ marker: char.repeat(Math.min(left, 2)) });
      }
      at = end;
    } else if (document && (found = documentToken(line, at, references))) {
      if (found.text !== undefined) {
        plain += found.text;
      } else {
        flush();
        tokens.push(found.token);
      }
      at = found.end;
    } else {
      plain += char;
      at += 1;
    }
  }
  flush();
  // each kind of marker toggles in order within the text, and a last one left open stays text
  pairMarkers(tokens);
  return runs(tokens);
}

// soft line breaks become spaces, and hard ones, after two spaces or a backslash, a newline
function breaks(text) {
  const lines = text.split('\n');
  return lines
    .map((line, index) => {
      const trimmed = line.trimStart();
      if (index === lines.length - 1) return trimmed.trimEnd();
      const backslash = /(^|[^\\])(\\\\)*\\$/.test(trimmed);
      const hard = backslash || / {2,}$/.test(trimmed);
      return (backslash ? trimmed.slice(0, -1) : trimmed.trimEnd()) + (hard ? '\n' : ' ');
    })
    .join('');
}

// a document's link, image, autolink, entity, strikethrough marker or hard break at `at`, as text or a token, with its end
function documentToken(line, at, references) {
  const char = line[at];
  if (char === '\n') return { token: { break: true }, end: at + 1 };
  if (char === '~') {
    const run = line.slice(at).match(/^~+/)[0];
    return run.length === 2 ? { token: { marker: '~~' }, end: at + 2 } : { text: run, end: at + run.length };
  }
  if (char === '!' && line[at + 1] === '[') {
    const image = linkAt(line, at + 1, references);
    if (image === null) return null;
    const alt = parseInline(image.label, { document: true, references })
      .map((run) => run.text)
      .join('');
    return { token: { runs: [{ text: alt, image: { src: image.href, title: image.title } }] }, end: image.end };
  }
  if (char === '[') {
    const link = linkAt(line, at, references);
    if (link === null) return null;
    const label = parseInline(link.label, { document: true, references });
    return { token: { runs: label.map((run) => ({ ...run, link: link.href })) }, end: link.end };
  }
  if (char === '<') {
    const address = line.slice(at).match(AUTOLINK);
    const email = address === null ? line.slice(at).match(EMAIL) : null;
    const match = address ?? email;
    if (match === null) return null;
    return { token: { runs: [{ text: match[1], link: email === null ? match[1] : `mailto:${match[1]}` }] }, end: at + match[0].length };
  }
  if (char === 'h' && !WORD_BEFORE.test(line.slice(Math.max(0, at - 2), at))) {
    const match = line.slice(at).match(BARE_URL);
    return match === null ? null : { token: { runs: [{ text: match[0], link: match[0] }] }, end: at + match[0].length };
  }
  if (char === '&') {
    const match = line.slice(at).match(ENTITY);
    const decoded = match === null ? null : entity(match[1]);
    return decoded === null ? null : { text: decoded, end: at + match[0].length };
  }
  return null;
}

// an inline or reference link whose label opens at `at`, as its label, address, title and end, or null
function linkAt(line, at, references) {
  const close = closingBracket(line, at);
  if (close === -1) return null;
  const label = line.slice(at + 1, close);
  if (line[close + 1] === '(') {
    const destination = inlineDestination(line, close + 2);
    if (destination !== null) return { label, ...destination };
  }
  if (line[close + 1] === '[') {
    const end = line.indexOf(']', close + 2);
    if (end === -1) return null;
    const name = line.slice(close + 2, end);
    const reference = references.get(referenceKey(name === '' ? label : name));
    return reference === undefined ? null : { label, href: reference.href, title: reference.title, end: end + 1 };
  }
  const reference = references.get(referenceKey(label));
  return reference === undefined ? null : { label, href: reference.href, title: reference.title, end: close + 1 };
}

function closingBracket(line, at) {
  let depth = 0;
  for (let index = at; index < line.length; index++) {
    const char = line[index];
    if (char === '\\') index++;
    else if (char === '[') depth++;
    else if (char === ']' && --depth === 0) return index;
    else if (char === '`') {
      const run = line.slice(index).match(/^`+/)[0];
      const close = closingRun(line, run, index + run.length);
      index = (close === -1 ? index : close) + run.length - 1;
    }
  }
  return -1;
}

// `(address "title")` after a label, from just inside the parenthesis
function inlineDestination(line, from) {
  let at = from;
  while (line[at] === ' ') at++;
  let href = '';
  if (line[at] === '<') {
    const close = line.indexOf('>', at + 1);
    if (close === -1) return null;
    href = line.slice(at + 1, close);
    at = close + 1;
  } else {
    let depth = 0;
    while (at < line.length && !/\s/.test(line[at])) {
      if (line[at] === '(') depth++;
      if (line[at] === ')' && depth-- === 0) break;
      href += line[at] === '\\' && PUNCTUATION.test(line[at + 1] ?? '') ? line[++at] : line[at];
      at++;
    }
  }
  while (line[at] === ' ') at++;
  let title = null;
  const quote = { '"': '"', "'": "'", '(': ')' }[line[at]];
  if (quote !== undefined && at > from) {
    const close = line.indexOf(quote, at + 1);
    if (close === -1) return null;
    title = line.slice(at + 1, close);
    at = close + 1;
    while (line[at] === ' ') at++;
  }
  return line[at] === ')' ? { href, title, end: at + 1 } : null;
}

/** The key a reference link's label is looked up by: lowercase, with whitespace runs as single spaces. */
export function referenceKey(label) {
  return label.trim().replace(/\s+/g, ' ').toLowerCase();
}

function entity(name) {
  if (name[0] !== '#') return Object.hasOwn(ENTITIES, name) ? ENTITIES[name] : null;
  const code = name[1] === 'x' || name[1] === 'X' ? parseInt(name.slice(2), 16) : parseInt(name.slice(1), 10);
  return code === 0 || code > 0x10ffff ? '\uFFFD' : String.fromCodePoint(code);
}

function closingRun(line, run, from) {
  const pattern = /`+/g;
  pattern.lastIndex = from;
  for (let match = pattern.exec(line); match !== null; match = pattern.exec(line)) {
    if (match[0].length === run.length) return match.index;
  }
  return -1;
}

function pairMarkers(tokens) {
  for (const kind of ['**', '__', '*', '_', '~~']) {
    const markers = tokens.filter((token) => token.marker === kind);
    const paired = markers.length - (markers.length % 2);
    markers.slice(0, paired).forEach((token, index) => Object.assign(token, { toggle: index % 2 === 0 ? 1 : -1 }));
  }
}

function runs(tokens) {
  const result = [];
  let strong = 0;
  let em = 0;
  let strike = 0;
  for (const token of tokens) {
    if (token.toggle !== undefined) {
      if (token.marker === '~~') strike += token.toggle;
      else if (token.marker.length === 2) strong += token.toggle;
      else em += token.toggle;
      continue;
    }
    if (token.break) {
      result.push({ text: '\n', break: true });
      continue;
    }
    const styled = token.runs ?? [token.code === undefined ? { text: token.text ?? token.marker } : { text: token.code, code: true }];
    for (const run of styled) {
      if (strong > 0) run.strong = true;
      if (em > 0) run.em = true;
      if (strike > 0) run.strike = true;
      const last = result.at(-1);
      if (last !== undefined && joins(last, run)) last.text += run.text;
      else result.push(run);
    }
  }
  return result;
}

function joins(a, b) {
  const plain = (run) => !run.code && !run.break && run.image === undefined;
  return plain(a) && plain(b) && a.strong === b.strong && a.em === b.em && a.strike === b.strike && a.link === b.link;
}
