/** Merges two decks' slides: pairs them by order, merges each pair's content and notes, and folds and counts them. */

import { pairedSequence } from './paired-sequence.js';
import { foldItems, leafDiff, leafKey } from './prose-diff.js';
import { diffTokens, MIN_SIMILARITY } from './word-diff.js';
import { fill } from './words.js';

/** @typedef {import('./pptx.js').Slide} Slide */
/** @typedef {import('./pptx.js').Deck} Deck */
/** @typedef {ReturnType<typeof leafDiff>} ProseModel */
/** @typedef {{ kind: 'unchanged'|'changed', old: Slide, new: Slide, content: ProseModel, notes: ProseModel, rows: number[] }
             | { kind: 'removed'|'added', slide: Slide, content: ProseModel, notes: ProseModel, rows: number[] }
             | { kind: 'fold', items: SlideItem[] }} SlideItem */
/** @typedef {{ slidesChanged: number, slidesAdded: number, slidesRemoved: number }} SlideCounts */

const MAX_PAIR_LENGTH = 20_000;
const COUNTS = [['slidesChanged', 'changed'], ['slidesAdded', 'added'], ['slidesRemoved', 'removed']];

/** Two decks' slides merged, null for a side the file lacks: `{ status, sameContent, items, counts }`. */
export function slidesDiff(old, updated) {
  const [oldSlides, newSlides] = [old?.slides ?? [], updated?.slides ?? []];
  const [oldKeys, newKeys] = [oldSlides.map(slideKey), newSlides.map(slideKey)];
  const [oldTexts, newTexts] = [oldSlides.map(slideText), newSlides.map(slideText)];
  const order = pairedSequence(oldKeys, newKeys, (a, b) => alike(oldTexts[a], newTexts[b]));
  const counts = { slidesChanged: 0, slidesAdded: 0, slidesRemoved: 0 };
  const items = order.map(([oldIndex, newIndex], index) => {
    const rows = [index];
    if (newIndex === null) {
      counts.slidesRemoved++;
      const slide = oldSlides[oldIndex];
      return { kind: 'removed', slide, content: leafDiff(slide.content, null), notes: leafDiff(slide.notes, null), rows };
    }
    if (oldIndex === null) {
      counts.slidesAdded++;
      const slide = newSlides[newIndex];
      return { kind: 'added', slide, content: leafDiff(null, slide.content), notes: leafDiff(null, slide.notes), rows };
    }
    const [a, b] = [oldSlides[oldIndex], newSlides[newIndex]];
    if (oldKeys[oldIndex] === newKeys[newIndex]) {
      return { kind: 'unchanged', old: a, new: b, content: leafDiff(b.content, b.content), notes: leafDiff(b.notes, b.notes), rows };
    }
    counts.slidesChanged++;
    return { kind: 'changed', old: a, new: b, content: leafDiff(a.content, b.content), notes: leafDiff(a.notes, b.notes), rows };
  });
  const status = old === null ? 'added' : updated === null ? 'removed' : 'changed';
  const sameContent = status === 'changed' && items.every((item) => item.kind === 'unchanged');
  return { status, sameContent, items, counts };
}

/** Folds slides as `foldItems` folds prose, and all of them when none changed, keeping open each slide that shows one of the rows in `keep`. */
export function foldSlides(items, keep = []) {
  if (!items.every((item) => item.kind === 'unchanged')) return foldItems(items, keep);
  const kept = new Set(keep);
  const result = [];
  let part = [];
  const close = () => {
    if (part.length > 0) result.push({ kind: 'fold', items: part });
    part = [];
  };
  for (const item of items) {
    if (item.rows.some((row) => kept.has(row))) {
      close();
      result.push(item);
    } else {
      part.push(item);
    }
  }
  close();
  return result;
}

/** The counts line in the window's words, such as "2 slides changed, 1 added, 1 removed"; '' when nothing changed. */
export function countsText(counts, words) {
  const parts = [];
  for (const [count, name] of COUNTS) {
    if (counts[count] === 0) continue;
    // only the first part names slides
    const text = parts.length === 0 ? words.slides[name] : words.slides[name === 'added' ? 'alsoAdded' : 'alsoRemoved'];
    parts.push(fill(text, { count: counts[count] }));
  }
  return parts.join(', ');
}

function slideKey(slide) {
  return JSON.stringify([slide.hidden, slide.content.map(leafKey), slide.notes.map(leafKey)]);
}

function slideText(slide) {
  return [...slide.content, ...slide.notes].map(leafText).join('\n');
}

function leafText(leaf) {
  const joined = (runs) => runs.map((run) => run.text).join('');
  return leaf.cells === undefined ? joined(leaf.runs) : leaf.cells.map(joined).join('\t');
}

function alike(a, b) {
  if (a.length > MAX_PAIR_LENGTH || b.length > MAX_PAIR_LENGTH) return false;
  if (a.trim() === '' && b.trim() === '') return true;
  return diffTokens(a, b).similarity >= MIN_SIMILARITY;
}
