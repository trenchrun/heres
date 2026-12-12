/** Decisions for comments on website pages: an HTML file's tags, an element's lines, a comment's fields, and a side's comments and pins. */

import { notesOn } from './notes.js';
import { contentOf } from './image-compare.js';
import { cutText, MAX_ELEMENT_FIELD, quoteText, stepOrder } from './review.js';

/** @typedef {{ type: 'start' | 'end', name: string, attributes: { [name: string]: string }, line: number, lastLine: number, selfClosing: boolean }} Tag */
/** @typedef {{ tag: string, index: number, id: string | null, classes: string | null, path: string, html: string }} Element
             index: among the document's elements with its tag, from 0; id and classes: its `id` and `class` attributes */
/** @typedef {{ quote: string | null, element: Element }} Mark   a selection on a side, or a pinned element */
/** @typedef {{ quote: string, element: Element, rect: { x: number, y: number, width: number, height: number }, order: number }} Selection
             order: higher for a later report */

const SIDES = { before: 'old', after: 'new' };
const RAW_TEXT = new Set(['script', 'style', 'textarea', 'title']);
const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);
const LETTER = /[A-Za-z]/;
const SPACE = /\s/;
const REFERENCE = /&(?:(amp|lt|gt|quot);|#39;|#(\d+);|#[xX]([0-9A-Fa-f]+);)/g;
const NAMED = { amp: '&', lt: '<', gt: '>', quot: '"' };
const utf8 = new TextDecoder();

/** The tags of an HTML source in order, each with its lowercase name, attributes, and first and last line. */
export function htmlTags(source) {
  const lineAt = lineFinder(source);
  const tags = [];
  let at = 0;
  for (;;) {
    const open = source.indexOf('<', at);
    if (open === -1) return tags;
    const skipped = skippedEnd(source, open);
    if (skipped !== null) {
      if (skipped === -1) return tags;
      at = skipped;
      continue;
    }
    const closing = source[open + 1] === '/';
    if (!LETTER.test(source[open + (closing ? 2 : 1)] ?? '')) {
      at = open + 1;
      continue;
    }
    const tag = readTag(source, open + (closing ? 2 : 1));
    if (tag === null) return tags;
    const { name, attributes, selfClosing, close } = tag;
    tags.push(closing
      ? { type: 'end', name, attributes: {}, line: lineAt(open), lastLine: lineAt(close), selfClosing: false }
      : { type: 'start', name, attributes, line: lineAt(open), lastLine: lineAt(close), selfClosing });
    at = close + 1;
    if (!closing && RAW_TEXT.has(name)) {
      const end = new RegExp(`</${name}[\\s/>]`, 'gi');
      end.lastIndex = at;
      const found = end.exec(source);
      if (found === null) return tags;
      at = found.index;
    }
  }
}

/** The lines of an element's tag in an HTML source, or null when no start tag is the element's. */
export function elementLines(source, element) {
  const tags = htmlTags(source);
  const name = element.tag.toLowerCase();
  const named = tags.filter((tag) => tag.type === 'start' && tag.name === name);
  const same = (tag) => (tag.attributes.id ?? null) === element.id && (tag.attributes.class ?? null) === element.classes;
  let own = named[element.index];
  if (own === undefined || !same(own)) {
    const matching = named.filter(same);
    if (matching.length !== 1) return null;
    [own] = matching;
  }
  if (VOID.has(name) || own.selfClosing) return { start: own.line, end: own.lastLine };
  let depth = 0;
  for (const tag of tags.slice(tags.indexOf(own) + 1)) {
    if (tag.name !== name || tag.selfClosing) continue;
    if (tag.type === 'start') depth++;
    else if (depth-- === 0) return { start: own.line, end: tag.lastLine };
  }
  return { start: own.line, end: own.lastLine };
}

/** A page's source from its `content` reply: the file's bytes as UTF-8, invalid ones replaced; null when absent, not regular or too large. */
export function pageSource(reply) {
  const content = contentOf(reply);
  return content.state === 'present' ? utf8.decode(content.bytes) : null;
}

/** A website comment's fields from a side's page and what the user marked, with the file's source when it was read. */
export function pageCommentFields({ previewSide, page, file, mark, source, words }) {
  if (file === null) return { refused: words.site.notInVersion };
  const side = SIDES[previewSide];
  const fields = { page, file, side };
  if (mark === null) return { fields };
  const quote = quoteText(mark.quote ?? '');
  if (quote !== '') fields.quote = quote;
  fields.element = { path: cutText(mark.element.path, MAX_ELEMENT_FIELD), html: cutText(mark.element.html, MAX_ELEMENT_FIELD) };
  const lines = source === null ? null : elementLines(source, mark.element);
  if (lines !== null) fields.lines = { side, ...lines };
  return { fields };
}

/** The mark Comment uses: the most recently reported selection, else none for a comment on the shown side's page. */
export function commentMark(selections, shownSide) {
  const latest = Object.entries(selections)
    .filter(([, selection]) => selection !== null)
    .reduce((found, entry) => (found === null || entry[1].order > found[1].order ? entry : found), null);
  if (latest === null) return { previewSide: shownSide, mark: null };
  const [previewSide, { quote, element, rect }] = latest;
  return { previewSide, mark: { quote, element, rect } };
}

/** The comments a preview side shows: on what's shown, on the side's file, on its side; After adds the `older` ones on its file's pages. */
export function commentsOnSide(comments, { shown, previewSide, file, older = [] }) {
  if (file === null) return [];
  const own = notesOn(comments, shown).filter((comment) => comment.page != null && comment.file === file && comment.side === SIDES[previewSide]);
  return previewSide === 'after' ? [...own, ...older.filter((comment) => comment.page != null && comment.file === file)] : own;
}

/** A side's margin order: page comments first, then found ones by their pin's top, then those not found; ties keep step order. */
export function marginOrder(comments, pins) {
  const steps = new Map(stepOrder({ comments }).map((key, at) => [key, at]));
  const entries = comments.map((comment) => {
    const pin = pins.get(comment.key);
    if (!pinned(comment)) return { comment, located: { state: 'page' }, rank: 0, top: 0 };
    if (pin?.found === true) return { comment, located: { state: 'found' }, rank: 1, top: pin.top };
    return { comment, located: { state: 'changedSince' }, rank: 2, top: 0 };
  });
  entries.sort((a, b) => a.rank - b.rank || a.top - b.top || steps.get(a.comment.key) - steps.get(b.comment.key));
  return entries.map(({ comment, located }) => ({ comment, located }));
}

/** The `previewPins` params for a side's comments, and a pending pin for a new comment's editor on the side; the editor's pin is the current one. */
export function pinsParams(previewSide, comments, { current, editor }) {
  const pending = editor?.key === null && pinned(editor.place);
  const pins = comments.filter(pinned).map((comment) => pin(comment, comment.key, comment.number, !pending && comment.key === current));
  if (pending) pins.push(pin(editor.place, null, null, true));
  return { side: previewSide, pins };
}

function pinned(comment) {
  return comment.quote != null || comment.element != null;
}

function pin(comment, key, number, current) {
  const result = { key, number };
  if (comment.quote != null) result.quote = comment.quote;
  if (comment.element != null) result.element = { path: comment.element.path, html: comment.element.html };
  return { ...result, current };
}

// the end of a skipped construct opening at `open`, -1 when it runs to the end, or null when there is none
function skippedEnd(source, open) {
  const ends = [['<!--', '-->'], ['<![CDATA[', ']]>'], ['<!', '>'], ['<?', '>']];
  for (const [start, end] of ends) {
    if (!source.startsWith(start, open)) continue;
    const at = source.indexOf(end, open + start.length);
    return at === -1 ? -1 : at + end.length;
  }
  return null;
}

// a tag's name and attributes from its name's first letter to its `>`, at `close`; null when the source ends first
function readTag(source, from) {
  let at = from;
  while (at < source.length && !SPACE.test(source[at]) && source[at] !== '/' && source[at] !== '>') at++;
  const name = source.slice(from, at).toLowerCase();
  const attributes = new Map();
  for (;;) {
    while (at < source.length && SPACE.test(source[at])) at++;
    if (at >= source.length) return null;
    if (source[at] === '>') return { name, attributes: Object.fromEntries(attributes), selfClosing: false, close: at };
    if (source[at] === '/') {
      if (source[at + 1] === '>') return { name, attributes: Object.fromEntries(attributes), selfClosing: true, close: at + 1 };
      at++;
      continue;
    }
    const nameStart = at;
    do at++;
    while (at < source.length && !SPACE.test(source[at]) && !'/>='.includes(source[at]));
    const attribute = source.slice(nameStart, at).toLowerCase();
    let value = '';
    let after = at;
    while (after < source.length && SPACE.test(source[after])) after++;
    if (source[after] === '=') {
      at = after + 1;
      while (at < source.length && SPACE.test(source[at])) at++;
      const quote = source[at];
      if (quote === '"' || quote === "'") {
        const end = source.indexOf(quote, at + 1);
        if (end === -1) return null;
        value = source.slice(at + 1, end);
        at = end + 1;
      } else {
        const valueStart = at;
        while (at < source.length && !SPACE.test(source[at]) && source[at] !== '>') at++;
        value = source.slice(valueStart, at);
      }
    }
    if (!attributes.has(attribute)) attributes.set(attribute, decodeReferences(value));
  }
}

function decodeReferences(value) {
  return value.replace(REFERENCE, (reference, named, decimal, hex) => {
    if (named !== undefined) return NAMED[named];
    if (decimal === undefined && hex === undefined) return "'";
    const point = decimal !== undefined ? Number(decimal) : parseInt(hex, 16);
    return point > 0 && point <= 0x10ffff ? String.fromCodePoint(point) : '�';
  });
}

function lineFinder(source) {
  const breaks = [];
  for (let at = 0; at < source.length; at++) {
    if (source[at] === '\n' || (source[at] === '\r' && source[at + 1] !== '\n')) breaks.push(at);
  }
  return (offset) => {
    let [low, high] = [0, breaks.length];
    while (low < high) {
      const middle = (low + high) >> 1;
      if (breaks[middle] < offset) low = middle + 1;
      else high = middle;
    }
    return low + 1;
  };
}
