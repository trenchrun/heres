/** Decisions for comments on website pages: an HTML file's tags, an element's lines, a comment's fields, and a side's comments and pins. */

import { notesOn } from './notes.js';
import { contentOf } from './image-compare.js';
import { cutText, MAX_ELEMENT_FIELD, quoteText, stepOrder } from './review.js';
import { pageKey } from './site-pictures.js';
import { isPicture } from './site-preview.js';
import { isLive } from './site-source.js';

/** @typedef {{ type: 'start' | 'end', name: string, attributes: { [name: string]: string }, line: number, lastLine: number, selfClosing: boolean }} Tag */
/** @typedef {{ tag: string, index: number, id: string | null, classes: string | null, path: string, html: string }} Element
             index: among the document's elements with its tag, from 0; id and classes: its `id` and `class` attributes */
/** @typedef {{ quote: string | null, element: Element }} Mark   a selection on a side, or a pinned element */
/** @typedef {{ quote: string, element: Element, rect: { x: number, y: number, width: number, height: number }, order: number }} Selection
             order: higher for a later report */
/** @typedef {{ file: string } | { page: string }} SidePage   the served file, or the address of a server's page or a picture */

const SIDES = { before: 'old', after: 'new' };
const ELLIPSIS = '…';
const RAW_TEXT = new Set(['script', 'style', 'textarea', 'title']);
const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);
const LETTER = /[A-Za-z]/;
const SPACE = /\s/;
const REFERENCE = /&(?:(amp|lt|gt|quot);|#39;|#(\d+);|#[xX]([0-9A-Fa-f]+);)/g;
const NAMED = { amp: '&', lt: '<', gt: '>', quot: '"' };
const utf8 = new TextDecoder();

/** The tags of an HTML source in order, each with its lowercase name, attributes, and first and last line. */
export function htmlTags(source) {
  return scanTags(source).map(({ from, to, ...tag }) => tag);
}

// the tags with the offsets of their < and >
function scanTags(source) {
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
    const place = { line: lineAt(open), lastLine: lineAt(close), from: open, to: close };
    tags.push(closing
      ? { type: 'end', name, attributes: {}, ...place, selfClosing: false }
      : { type: 'start', name, attributes, ...place, selfClosing });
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

/** The lines of an element's tag in an HTML source, or null when no start tag is the element's; a tag holding the element's quote settles a doubt. */
export function elementLines(source, element, quote = null) {
  const tags = scanTags(source);
  const name = element.tag.toLowerCase();
  const named = tags.filter((tag) => tag.type === 'start' && tag.name === name);
  const same = (tag) => (tag.attributes.id ?? null) === element.id && (tag.attributes.class ?? null) === element.classes;
  const matching = named.filter(same);
  const holding = (tag) => quote !== null && holds(textOf(source, tag, endTag(tags, tag)), quote);
  const unique = (found) => (found.length === 1 ? found[0] : null);
  const indexed = named[element.index];
  // a script that added an element before the tag shifts its index, which a tag holding the quote shows
  const kept = indexed !== undefined && same(indexed) && (quote === null || holding(indexed) || !matching.some(holding));
  const own = kept ? indexed : (unique(matching) ?? unique(matching.filter(holding)));
  if (own === null) return null;
  return { start: own.line, end: (endTag(tags, own) ?? own).lastLine };
}

// the end tag closing a start tag, or null for a void or self-closing tag and one never closed
function endTag(tags, start) {
  if (VOID.has(start.name) || start.selfClosing) return null;
  let depth = 0;
  for (const tag of tags.slice(tags.indexOf(start) + 1)) {
    if (tag.name !== start.name || tag.selfClosing) continue;
    if (tag.type === 'start') depth++;
    else if (depth-- === 0) return tag;
  }
  return null;
}

// an element's text in the source, its tags left out and references decoded
function textOf(source, start, end) {
  return end === null ? '' : decodeReferences(source.slice(start.to + 1, end.from).replace(/<[^>]*>/g, ' ')).replaceAll('&nbsp;', ' ');
}

// whether a text holds a quote, compared without spaces since a quote has one between blocks where the source may have none
function holds(text, quote) {
  const compact = (value) => value.replace(/\s+/g, '');
  return compact(text).includes(compact(quote.endsWith(ELLIPSIS) ? quote.slice(0, -1) : quote));
}

/** A page's source from its `content` reply: the file's bytes as UTF-8, invalid ones replaced; null when absent, not regular or too large. */
export function pageSource(reply) {
  const content = contentOf(reply);
  return content.state === 'present' ? utf8.decode(content.bytes) : null;
}

/** What identifies a side's page for its comments: the served file, or a live page's or picture's address without its fragment; null while unknown. */
export function sidePage({ file, address, live, picture = false }) {
  if (live || picture) return address === null ? null : { page: address.split('#', 1)[0] };
  return file === null ? null : { file };
}

/** A website comment's fields from a side's address, its `sidePage` and what the user marked, with the file's source when it was read. */
export function pageCommentFields({ previewSide, page, place, mark, source, words }) {
  if (place === null) return { refused: words.site.notInVersion };
  const side = SIDES[previewSide];
  const fields = { page, ...place, side };
  if (mark === null) return { fields };
  const quote = quoteText(mark.quote ?? '');
  if (quote !== '') fields.quote = quote;
  fields.element = { path: cutText(mark.element.path, MAX_ELEMENT_FIELD), html: cutText(mark.element.html, MAX_ELEMENT_FIELD) };
  const lines = source === null ? null : elementLines(source, mark.element, quote === '' ? null : quote);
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

/** A side's selection after its page reported one: the same text in the same element keeps its order with its new box; null once it's gone. */
export function reportedSelection(previous, { quote, element, rect }, order) {
  if (quote === null) return null;
  const same = previous !== null && previous.quote === quote && previous.element.path === element.path && previous.element.html === element.html;
  return { quote, element, rect, order: same ? previous.order : order };
}

/** The comments a preview side shows: on what's shown, on its `sidePage`, on its side; After adds the `older` ones on that page. */
export function commentsOnSide(comments, { shown, previewSide, place, older = [] }) {
  if (place === null) return [];
  const served = place.file === undefined;
  const onPage = ({ page, file }) => page != null && (served ? file == null && pageKey(page) === pageKey(place.page) : file === place.file);
  const own = notesOn(comments, shown).filter((comment) => onPage(comment) && comment.side === SIDES[previewSide]);
  return previewSide === 'after' ? [...own, ...older.filter(onPage)] : own;
}

/** Whether a server or pictures show the place a comment is on, from the newest version, whether nothing changed since, and pictures by version. */
export function isOnLivePlace({ commit, uncommitted, base }, version, pictures = new Map()) {
  if (uncommitted === true || (pictures.get(commit) ?? []).length > 0) return true;
  return base == null && isLive({ view: 'commit', commit }, version);
}

/** Whether Pin is offered: a side shows a page, live or from files, whose elements can be pinned. */
export function offersPin({ before, after }) {
  return [before, after].some((side) => side !== null && !isPicture(side));
}

/** Entries with an open editor's page comment kept in sight: last on its side once it shows another page; on `shownSide` in One at a time, else null. */
export function keepEditor(entries, place, shownSide) {
  if (place === null || place.page == null) return entries;
  const side = shownSide ?? (place.side === SIDES.before ? 'before' : 'after');
  if (entries[side].some(({ comment }) => comment.key === place.key)) return entries;
  const others = (listed) => listed.filter(({ comment }) => comment.key !== place.key);
  const kept = { before: others(entries.before), after: others(entries.after) };
  kept[side].push({ comment: place, located: { state: 'page' } });
  return kept;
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
