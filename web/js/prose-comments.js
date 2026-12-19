/** Decisions for comments on rendered prose: what a selection or a change becomes, where a quote is now, and where cards go beside the document. */

import { targetPositions } from './diff-selection.js';
import { itemOfRow } from './prose-diff.js';
import { lineFields, locateComment, placeComments, quoteText, TOO_MANY_LINES } from './review.js';

/** @typedef {{ item: number, deleted: boolean, text: string }} SelectedRun */

const KEPT = { new: 'insert', old: 'delete' };
const ELLIPSIS = '…';
const CHANGED_SINCE = { state: 'changedSince' };

/** An item's text on a side, normalized as quotes are; null when the item isn't on that side. */
export function itemText(item, side) {
  if ((item.kind === 'removed' && side === 'new') || (item.kind === 'added' && side === 'old')) return null;
  if (item.kind !== 'changed') return normalized(leafText(item.block));
  const parts = item.cells === null ? [segmentsText(item.segments, side)] : item.cells.map((cell) => segmentsText(cell, side));
  return normalized(parts.join(' '));
}

/** The side's text, and each item's span in it. */
export function sideText(items, side) {
  return textOf(items.map((item, at) => [at, item]), side);
}

/** A selection's comment fields: quote, side, and lines and diffLines, or paragraph in a Word document; or the notice refusing it. */
export function selectionFields(items, file, runs, words, { word = false } = {}) {
  const side = runs.every((run) => run.deleted) ? 'old' : 'new';
  const kept = runs.filter((run) => run.deleted === (side === 'old'));
  // runs of one item join as they are, and items are a space apart, as in the side's text
  const quote = quoteText(kept.map((run, at) => (at > 0 && kept[at - 1].item !== run.item ? ` ${run.text}` : run.text)).join(''));
  if (quote === '') return { refused: words.review.selectText };
  if (word) return { fields: { quote, side, paragraph: leafOf(items[kept[0].item], side).paragraph } };
  const lines = linesOf(items, file, [...new Set(kept.map((run) => run.item))], side);
  return lines.refused === undefined ? { fields: { quote, side, ...lines } } : lines;
}

/** The changes an item shows, each a span of its segments (or a cell's), or the whole item; none unless the file's prose status is `changed`. */
export function changesOf(item, status) {
  if (status !== 'changed') return [];
  if (item.kind === 'removed' || item.kind === 'added') return [{ whole: true }];
  if (item.kind !== 'changed') return [];
  if (item.cells === null) return spans(item.segments, null);
  return item.cells.flatMap((cell, at) => spans(cell, at));
}

/** A change's draft: its fields and text, for 'undo' or 'keep'; or the notice refusing a block of more than 400 lines. */
export function changeDraft(items, file, at, change, action, words, { word = false } = {}) {
  const item = items[at];
  const segments = change.whole ? [] : (change.cell === null ? item.segments : item.cells[change.cell]).slice(change.start, change.end);
  const texts = {};
  for (const side of ['old', 'new']) texts[side] = quoteText((change.whole ? itemText(item, side) : segmentsText(segments, side)) ?? '');
  const inserts = change.whole ? item.kind === 'added' : segments.some(({ op }) => op === 'insert');
  const side = texts.new !== '' || (texts.old === '' && inserts) ? 'new' : 'old';
  const text = action === 'undo' ? words.review.undoChange : words.review.keepChange;
  // a change of images alone has no text to quote
  const quoted = texts[side] === '' ? {} : { quote: texts[side], side };
  if (word) return { fields: { ...quoted, side, paragraph: leafOf(item, side).paragraph }, text };
  const lines = linesOf(items, file, [at], side);
  if (lines.refused !== undefined) return lines;
  return { fields: { ...quoted, ...lines }, text };
}

/** Where a comment's quote, or a Word comment's paragraph, is in a prose document now; `elsewhere` for a comment from another version, searched on new. */
export function locateQuote(items, file, comment, { elsewhere = false } = {}) {
  if (comment.quote == null) return locateParagraph(items, comment);
  const side = elsewhere ? 'new' : comment.side;
  const quote = comment.quote.endsWith(ELLIPSIS) ? comment.quote.slice(0, -ELLIPSIS.length) : comment.quote;
  if (quote === '') return CHANGED_SINCE;
  if (!elsewhere && comment.diffLines != null) {
    const located = locateComment(file, comment);
    if (located.state === 'inPlace' || located.state === 'moved') {
      const holding = new Set(targetPositions(file, located.lines).positions.map(({ index }) => itemOfRow(items, index)));
      const near = textOf([...holding].sort((a, b) => a - b).map((at) => [at, items[at]]), side);
      const at = near.text.indexOf(quote);
      if (at !== -1) return found(near.spans, at, quote.length);
    }
  }
  const { text, spans } = sideText(items, side);
  const near = (leaf) => (comment.paragraph != null ? leaf.paragraph - comment.paragraph : leaf.lines[0] - comment.lines.start);
  let best = null;
  for (let at = text.indexOf(quote); at !== -1; at = text.indexOf(quote, at + 1)) {
    if (elsewhere || (comment.lines == null && comment.paragraph == null)) return found(spans, at, quote.length);
    const first = spans.find((span) => span.end > at).item;
    const distance = Math.abs(near(leafOf(items[first], side)));
    if (best === null || distance < best.distance) best = { at, distance };
  }
  return best === null ? CHANGED_SINCE : found(spans, best.at, quote.length);
}

/** The index of the item whose rows hold a hunk row, or null when none does; folds aren't items here. */
export function itemShowingRow(items, row) {
  const at = items.findIndex((item) => item.rows.includes(row));
  return at === -1 ? null : at;
}

/** A prose file's comments, then those from older versions found on new; with `exact`, a comment without a quote no item holds goes to the top. */
export function placeProseComments(items, file, comments, rows, older = [], { exact = false } = {}) {
  const quoting = (comment) => (comment.quote != null || comment.paragraph != null) && comment.page == null;
  const placed = placeComments(file, comments.filter((comment) => !quoting(comment)), rows);
  const top = new Map(placed.top.map(({ comment, located }) => [comment, located]));
  const under = new Map();
  for (const [key, entries] of placed.under) {
    const row = Number(key.split(':')[1]);
    const item = exact ? itemShowingRow(items, row) : itemOfRow(items, row);
    for (const { comment, located } of entries) {
      if (item === null) top.set(comment, located);
      else under.set(comment, { comment, located, item, ranges: [] });
    }
  }
  const result = { top: [], beside: [] };
  for (const comment of comments) {
    const located = quoting(comment) ? locateQuote(items, file, comment) : top.get(comment);
    if (located?.state === 'found') result.beside.push({ comment, located, item: foundItem(located), ranges: located.ranges });
    else if (located !== undefined) result.top.push({ comment, located });
    else result.beside.push(under.get(comment));
  }
  for (const comment of older) {
    const located = locateQuote(items, file, comment, { elsewhere: true });
    if (located.state === 'found') result.beside.push({ comment, located, item: foundItem(located), ranges: located.ranges, elsewhere: true });
    else result.top.push({ comment, located, elsewhere: true });
  }
  return result;
}

/** Cards' tops in the margin: each at its anchor, or `gap` px below the card above when they'd overlap; the editor's key is null. */
export function stackCards(entries, gap = 8) {
  const tops = new Map();
  let bottom = -Infinity;
  for (const { key, anchor, height } of entries.toSorted((a, b) => a.anchor - b.anchor)) {
    const top = Math.max(anchor, bottom + gap);
    tops.set(key, top);
    bottom = top + height;
  }
  return tops;
}

// a match's range in each item it covers, in that item's text
function found(spans, at, length) {
  const ranges = spans
    .filter((span) => span.start < at + length && span.end > at)
    .map((span) => ({ item: span.item, start: Math.max(at, span.start) - span.start, end: Math.min(at + length, span.end) - span.start }));
  return { state: 'found', ranges };
}

function locateParagraph(items, { side, paragraph }) {
  const item = items.findIndex((candidate) => itemText(candidate, side) !== null && leafOf(candidate, side).paragraph === paragraph);
  return item === -1 ? CHANGED_SINCE : { state: 'found', item, ranges: [] };
}

function foundItem(located) {
  return located.item ?? located.ranges[0].item;
}

function leafOf(item, side) {
  return item.kind === 'changed' ? item[side] : item.block;
}

// the maximal runs of adjacent deleted and inserted segments
function spans(segments, cell) {
  const result = [];
  segments.forEach(({ op }, at) => {
    if (op === 'equal') return;
    const last = result.at(-1);
    if (last?.end === at) last.end = at + 1;
    else result.push({ cell, start: at, end: at + 1 });
  });
  return result;
}

// the lines and diffLines of items' rows, or the notice refusing more than 400
function linesOf(items, file, indices, side) {
  return lineFields(file, indices.flatMap((at) => items[at].rows), side) ?? { refused: TOO_MANY_LINES };
}

// the text of some items, by their index, joined by one space; an item without text spans nothing
function textOf(entries, side) {
  let text = '';
  const spans = [];
  for (const [at, item] of entries) {
    const own = itemText(item, side);
    if (own === null || own === '') continue;
    if (text !== '') text += ' ';
    spans.push({ item: at, start: text.length, end: text.length + own.length });
    text += own;
  }
  return { text, spans };
}

function leafText(leaf) {
  switch (leaf.type) {
    case 'heading':
    case 'paragraph':
      return runsText(leaf.runs);
    case 'row':
      return leaf.cells.map(runsText).join(' ');
    case 'rule':
      return '';
    default:
      return leaf.text;
  }
}

function segmentsText(segments, side) {
  return segments
    .filter(({ op }) => op === 'equal' || op === KEPT[side])
    .map(({ runs }) => runsText(runs))
    .join('');
}

// a break's text is a newline, which normalizing makes a space
function runsText(runs) {
  return runs.map((run) => (run.image === undefined ? run.text : '')).join('');
}

function normalized(text) {
  return text.replace(/\s+/g, ' ').trim();
}
