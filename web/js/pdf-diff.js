/** Reads the `pdf` request's replies and merges two PDFs' pages: pairs them by order, folds and counts them, and sizes their drawings. */

import { pairedSequence } from './paired-sequence.js';
import { diffTokens, editSegments, MIN_SIMILARITY } from './word-diff.js';
import { fill } from './words.js';

/** @typedef {{ width: number, height: number, text: string, fingerprint: string }} PdfPage */
/** @typedef {{ state: 'pages', pages: PdfPage[] } | { state: 'absent'|'notRegular'|'unreadable'|'locked' }
             | { state: 'tooLarge', size: number } | { state: 'tooManyPages', count: number }} PdfRead */
/** @typedef {{ op: 'equal'|'delete'|'insert', text: string }} TextSegment */
/** @typedef {{ kind: 'unchanged', old: number, new: number, page: PdfPage, rows: number[] }
             | { kind: 'changed', old: number, new: number, oldPage: PdfPage, newPage: PdfPage, segments: TextSegment[]|null, rows: number[] }
             | { kind: 'removed'|'added', index: number, page: PdfPage, rows: number[] } | { kind: 'fold', items: PageItem[] }} PageItem */
/** @typedef {{ pagesChanged: number, pagesAdded: number, pagesRemoved: number }} PageCounts */

const MAX_TEXT_LENGTH = 20_000;
const FINGERPRINT = /^[0-9a-f]{64}$/;
const BARE_STATES = new Set(['absent', 'notRegular', 'unreadable', 'locked']);
const COUNTS = [['pagesChanged', 'changed'], ['pagesAdded', 'added'], ['pagesRemoved', 'removed']];
const WIDTH_STEP = 200;
const MAX_WIDTH = 2400;

/** Reads a `pdf` reply into its state; throws an Error naming what was expected for a malformed one. */
export function readPdf(reply) {
  if (typeof reply !== 'object' || reply === null) throw new Error(`readPdf: expected an object, got ${JSON.stringify(reply)}`);
  const { state } = reply;
  if (BARE_STATES.has(state)) return { state };
  if (state === 'tooLarge') return { state, size: count(reply.size, 'size', 0) };
  if (state === 'tooManyPages') return { state, count: count(reply.count, 'count', 1) };
  if (state !== 'pages') {
    throw new Error(`readPdf: expected a state of pages, ${[...BARE_STATES, 'tooLarge', 'tooManyPages'].join(', ')}, got ${JSON.stringify(state)}`);
  }
  if (!Array.isArray(reply.pages)) throw new Error(`readPdf: expected pages to be a list, got ${JSON.stringify(reply.pages)}`);
  return { state, pages: reply.pages.map(page) };
}

/** Two PDFs' pages merged, null for a side the file lacks: `{ status, dataOnly, items, counts }`. */
export function pdfDiff(oldPages, newPages) {
  const [oldSide, newSide] = [oldPages ?? [], newPages ?? []];
  const [oldKeys, newKeys] = [oldSide.map(pageKey), newSide.map(pageKey)];
  const order = pairedSequence(oldKeys, newKeys, (a, b) => alike(oldSide[a].text, newSide[b].text));
  const counts = { pagesChanged: 0, pagesAdded: 0, pagesRemoved: 0 };
  const items = order.map(([oldIndex, newIndex], index) => {
    const rows = [index];
    if (newIndex === null) {
      counts.pagesRemoved++;
      return { kind: 'removed', index: oldIndex, page: oldSide[oldIndex], rows };
    }
    if (oldIndex === null) {
      counts.pagesAdded++;
      return { kind: 'added', index: newIndex, page: newSide[newIndex], rows };
    }
    const [oldPage, newPage] = [oldSide[oldIndex], newSide[newIndex]];
    if (oldKeys[oldIndex] === newKeys[newIndex]) return { kind: 'unchanged', old: oldIndex, new: newIndex, page: newPage, rows };
    counts.pagesChanged++;
    return { kind: 'changed', old: oldIndex, new: newIndex, oldPage, newPage, segments: segmentsOf(oldPage.text, newPage.text), rows };
  });
  const status = oldPages === null ? 'added' : newPages === null ? 'removed' : 'changed';
  const dataOnly = status === 'changed' && items.every((item) => item.kind === 'unchanged');
  return { status, dataOnly, items, counts };
}

/** Folds every run of unchanged pages, however short, keeping open each page that shows one of the rows in `keep`; an added or removed file's don't fold. */
export function foldPages(items, keep = []) {
  const kept = new Set(keep);
  const result = [];
  let run = [];
  const close = () => {
    if (run.length > 0) result.push({ kind: 'fold', items: run });
    run = [];
  };
  for (const item of items) {
    if (item.kind === 'unchanged' && !item.rows.some((row) => kept.has(row))) {
      run.push(item);
    } else {
      close();
      result.push(item);
    }
  }
  close();
  return result;
}

/** The counts line, such as "2 pages changed, 1 added"; '' when nothing changed. */
export function countsText(counts, words) {
  const parts = [];
  for (const [count, name] of COUNTS) {
    if (counts[count] === 0) continue;
    // only the first part names pages
    const text = parts.length === 0 ? words.pages[name] : words.pages[name === 'added' ? 'alsoAdded' : 'alsoRemoved'];
    parts.push(fill(text, { count: counts[count] }));
  }
  return parts.join(', ');
}

/** A page's drawing width in pixels: its shown width in CSS pixels times the screen's scale, rounded up to a multiple of 200, from 200 to 2400. */
export function drawingWidth(shownWidth, scale) {
  const width = Math.ceil((shownWidth * scale) / WIDTH_STEP) * WIDTH_STEP;
  return Math.min(Math.max(width, WIDTH_STEP), MAX_WIDTH);
}

function page(value, index) {
  if (typeof value !== 'object' || value === null) throw new Error(`readPdf: expected page ${index} to be an object, got ${JSON.stringify(value)}`);
  const { width, height, text, fingerprint } = value;
  for (const [name, size] of [['width', width], ['height', height]]) {
    if (typeof size !== 'number' || !Number.isFinite(size) || size <= 0) {
      throw new Error(`readPdf: expected page ${index}'s ${name} to be a positive number, got ${JSON.stringify(size)}`);
    }
  }
  if (typeof text !== 'string') throw new Error(`readPdf: expected page ${index}'s text to be a string, got ${JSON.stringify(text)}`);
  if (typeof fingerprint !== 'string' || !FINGERPRINT.test(fingerprint)) {
    throw new Error(`readPdf: expected page ${index}'s fingerprint to be 64 lowercase hex digits, got ${JSON.stringify(fingerprint)}`);
  }
  return { width, height, text, fingerprint };
}

function count(value, name, least) {
  if (!Number.isInteger(value) || value < least) throw new Error(`readPdf: expected ${name} to be a whole number from ${least}, got ${JSON.stringify(value)}`);
  return value;
}

function pageKey({ fingerprint, width, height, text }) {
  return `${fingerprint} ${width} ${height}\n${text}`;
}

function alike(a, b) {
  if (a.trim() === '' && b.trim() === '') return true;
  return diffTokens(a, b).similarity >= MIN_SIMILARITY;
}

// the word changes of two pages' texts with whitespace runs as single spaces; null when equal so, or either is over 20,000 characters
function segmentsOf(oldText, newText) {
  if (oldText.length > MAX_TEXT_LENGTH || newText.length > MAX_TEXT_LENGTH) return null;
  const [before, after] = [oldText.replace(/\s+/g, ' '), newText.replace(/\s+/g, ' ')];
  if (before === after) return null;
  return editSegments(before, after).map((segment) => ({
    op: segment.op,
    text: segment.op === 'delete' ? before.slice(...segment.old) : after.slice(...segment.new),
  }));
}
