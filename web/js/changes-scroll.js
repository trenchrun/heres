/** The one scroll of changed files: its sections in the files pane's order, which load next, what a working-tree change reloads, and the reported one. */

import { buildTree } from './file-tree.js';

/** @typedef {import('./parse.js').Change} Change */
/** @typedef {{ key: string, change: Change }} Section */
/** @typedef {{ key: string, top: number, bottom: number }} Box */

// the most sections shown before "Show N more files"
const SECTION_CAP = 300;
const MAX_LOADING = 4;
// estimated heights in pixels: a diff row, a document's changed line, a grid row and the letters and header rows above a grid, a settings entry,
// a counts line, a state's or an image's body, and the least a body takes
const ROW = 18;
const CONTEXT_ROWS = 8;
const PROSE_LINE = 28;
const GRID_ROW = 22;
const GRID_EDGE = 2;
const ENTRY = 22;
const COUNTS = 30;
const STATE = 120;
const IMAGE = 360;
const MIN_HEIGHT = 60;
// the events that make their section the reported one, and those that keep it; while the changes load, `keys` is null
const MOVES = ['click', 'select', 'comment', 'target', 'reveal', 'editor'];
const KEEPS = ['scroll', 'changes'];

/** The key of a change's section. */
export function sectionKey(change) {
  return JSON.stringify([change.path, change.oldPath]);
}

/** The sections of a list of changes, in the files pane's order (folders first), the first 300 unless `showAll`, and the count of the rest. */
export function sections(changes, { showAll = false } = {}) {
  const ordered = [];
  const walk = (nodes) => {
    for (const node of nodes) {
      if (node.type === 'dir') walk(node.children);
      else ordered.push({ key: sectionKey(node.change), change: node.change });
    }
  };
  walk(buildTree(changes));
  const shown = showAll ? ordered : ordered.slice(0, SECTION_CAP);
  return { sections: shown, more: ordered.length - shown.length };
}

/** The keys of the sections in the loading window: those within one screen of the visible area. */
export function windowKeys(boxes, viewport) {
  return new Set(inWindow(boxes, viewport).map(({ key }) => key));
}

/** The keys of the sections to load next: in the loading window, neither loaded nor loading, nearest first, up to four loading at once. */
export function toLoad(boxes, { top, height }, { loaded, loading }) {
  const free = MAX_LOADING - loading.size;
  if (free <= 0) return [];
  const bottom = top + height;
  const distance = (box) => (box.bottom <= top ? top - box.bottom : box.top >= bottom ? box.top - bottom : 0);
  return inWindow(boxes, { top, height })
    .filter((box) => !loaded.has(box.key) && !loading.has(box.key))
    .map((box, index) => ({ key: box.key, distance: distance(box), index }))
    .sort((a, b) => a.distance - b.distance || a.index - b.index)
    .slice(0, free)
    .map(({ key }) => key);
}

/** A section body's estimated height in pixels before it loads, from its line counts and `view`, such as `lines` or `table`, at most `screen`. */
export function estimatedHeight(change, view, screen) {
  const lines = change.added === null ? null : change.added + change.deleted;
  let height = (lines + CONTEXT_ROWS) * ROW;
  // git counts no lines of the binary files a document view shows
  if (view === 'document') height = screen;
  else if (view === 'image') height = IMAGE;
  else if (lines === null) height = change.untracked ? screen : STATE;
  else if (view === 'prose' || view === 'notebook') height = lines * PROSE_LINE + STATE;
  else if (view === 'table') height = (lines + GRID_EDGE) * GRID_ROW + COUNTS;
  else if (view === 'settings') height = lines * ENTRY + COUNTS;
  return Math.min(Math.max(height, MIN_HEIGHT), screen);
}

/** After a working-tree change: the loaded or loading keys to reload now (in `inWindow`) and to mark stale, the removed keys and the added sections. */
export function reloadPlan({ sections: shown, loaded }, after, inWindow) {
  const beforeKeys = new Set(shown.map(({ key }) => key));
  const afterKeys = new Set(after.map(({ key }) => key));
  const kept = after.filter(({ key }) => beforeKeys.has(key) && loaded.has(key)).map(({ key }) => key);
  return {
    reload: kept.filter((key) => inWindow.has(key)),
    stale: kept.filter((key) => !inWindow.has(key)),
    removed: shown.filter(({ key }) => !afterKeys.has(key)).map(({ key }) => key),
    added: after.filter(({ key }) => !beforeKeys.has(key)),
  };
}

/** The key of the section reported after an event: clicks, selections, editors, targets and reveals move it; a new place or a key not listed clears it. */
export function reportedKey(current, { type, key = null }, keys) {
  if (type === 'place') return null;
  if (!MOVES.includes(type) && !KEEPS.includes(type)) {
    throw new Error(`Unknown event ${JSON.stringify(type)}: expected one of ${[...MOVES, ...KEEPS, 'place'].join(', ')}`);
  }
  const next = MOVES.includes(type) ? key : current;
  return next === null || keys === null || keys.includes(next) ? next : null;
}

function inWindow(boxes, { top, height }) {
  return boxes.filter((box) => box.bottom > top - height && box.top < top + 2 * height);
}
