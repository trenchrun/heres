/** Parses the Markdown subset of note text: paragraphs, one-level lists, fenced code, inline code, bold and italic. */

/** @typedef {{ text: string, code?: true, strong?: true, em?: true }} Run */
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

function parseInline(line) {
  const tokens = [];
  let text = '';
  const flush = () => {
    if (text !== '') tokens.push({ text });
    text = '';
  };
  let at = 0;
  while (at < line.length) {
    const char = line[at];
    // an escape stays as typed, and the character it escapes is no marker
    if (char === '\\' && ESCAPED.includes(line[at + 1] ?? '\n')) {
      text += line.slice(at, at + 2);
      at += 2;
    } else if (char === '`') {
      const run = line.slice(at).match(/^`+/)[0];
      const close = closingRun(line, run, at + run.length);
      if (close === -1) {
        text += run;
      } else {
        flush();
        tokens.push({ code: line.slice(at + run.length, close) });
      }
      at = (close === -1 ? at : close) + run.length;
    } else if (char === '*' || char === '_') {
      const run = line.slice(at).match(char === '*' ? /^\*+/ : /^_+/)[0];
      const end = at + run.length;
      if (char === '_' && WORD_BEFORE.test(line.slice(0, at)) && WORD_AFTER.test(line.slice(end))) {
        text += run;
      } else {
        flush();
        for (let left = run.length; left > 0; left -= 2) tokens.push({ marker: char.repeat(Math.min(left, 2)) });
      }
      at = end;
    } else {
      text += char;
      at += 1;
    }
  }
  flush();
  // each kind of marker toggles in order within the line, and a last one left open stays text
  pairMarkers(tokens);
  return runs(tokens);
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
  for (const kind of ['**', '__', '*', '_']) {
    const markers = tokens.filter((token) => token.marker === kind);
    const paired = markers.length - (markers.length % 2);
    markers.slice(0, paired).forEach((token, index) => Object.assign(token, { toggle: index % 2 === 0 ? 1 : -1 }));
  }
}

function runs(tokens) {
  const result = [];
  let strong = 0;
  let em = 0;
  for (const token of tokens) {
    if (token.toggle !== undefined) {
      if (token.marker.length === 2) strong += token.toggle;
      else em += token.toggle;
      continue;
    }
    const run = token.code === undefined ? { text: token.text ?? token.marker } : { text: token.code, code: true };
    if (strong > 0) run.strong = true;
    if (em > 0) run.em = true;
    const last = result.at(-1);
    if (!run.code && last !== undefined && !last.code && last.strong === run.strong && last.em === run.em) last.text += run.text;
    else result.push(run);
  }
  return result;
}
