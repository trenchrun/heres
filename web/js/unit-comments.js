/** Decisions for comments on the Settings, Notebook, Slides and PDF views: what a unit, a selection or a setting's change becomes, and where they go. */

import { targetPositions } from './diff-selection.js';
import { sideText } from './prose-comments.js';
import { itemOfRow, proseDiff } from './prose-diff.js';
import { lineFields, locateComment, quoteText } from './review.js';
import { entryOfRow } from './settings-diff.js';
import { textPatch } from './text-patch.js';

/** @typedef {{ item: number, deleted: boolean, text: string }} UnitRun   item: the unit's index in `unitsOf(view)`; a view puts a space between its blocks */

const FOUND = { state: 'found' };
const CHANGED_SINCE = { state: 'changedSince' };
const ELLIPSIS = '…';
const BLANK = /^\s*$/;
const REFUSALS = { notebook: 'selectInCell', slides: 'selectInSlide', pdf: 'selectInPage' };

/** A file view's units in order: a settings view's entries, or a notebook's, a deck's or a PDF's items. */
export function unitsOf(view) {
  switch (view.kind) {
    case 'settings':
      return view.settings.entries;
    case 'notebook':
      return view.notebook.items;
    case 'slides':
      return view.slides.items;
    case 'pdf':
      return view.pdf.items;
    default:
      throw new Error(`No units in a ${view.kind} view: expected a settings, notebook, slides or pdf view.`);
  }
}

/** A unit's comment fields on a side, by default its own: its place, side, and lines and diffLines on a text file. */
export function unitFields(view, file, at, side = null) {
  const unit = unitsOf(view)[at];
  const shown = side ?? ownSide(view, unit);
  const place = placeOn(view, unit, shown);
  if (place === null) throw new Error(`Unit ${at} of the ${view.kind} view isn't on the ${shown} side: expected a side that holds it.`);
  if (view.kind !== 'settings' && view.kind !== 'notebook') return { fields: { ...place, side: shown } };
  const lines = lineFields(file, unit.rows, shown);
  // the document's root has no path, so its comment is on its lines, or on the file over 400 lines
  if (view.kind === 'settings' && place.setting.length === 0) return { fields: lines ?? {} };
  return { fields: { ...place, side: shown, ...lines } };
}

/** A text selection's comment fields in a settings, notebook, slides or PDF view; or the notice refusing it. */
export function unitSelectionFields(view, file, runs, words) {
  const texted = runs.filter((run) => !BLANK.test(run.text));
  const side = texted.every((run) => run.deleted) ? 'old' : 'new';
  const kept = texted.filter((run) => run.deleted === (side === 'old'));
  const units = [...new Set(kept.map((run) => run.item))];
  if (units.length === 0) return { refused: words.review.selectText };
  if (view.kind === 'settings') return settingsSelection(view, file, units, side, words);
  if (units.length > 1) return { refused: words.review[REFUSALS[view.kind]] };
  const quote = quoteText(kept.map((run) => run.text).join(''));
  if (quote === '') return { refused: words.review.selectText };
  return { fields: { ...unitFields(view, file, units[0], side).fields, quote } };
}

/** Whether a setting offers Undo this and Keep this: every entry of a settings file whose status is `changed`, unless only its formatting changed. */
export function settingChanges(view, at) {
  const { status, formattingOnly, entries } = view.settings;
  return status === 'changed' && !formattingOnly && at >= 0 && at < entries.length;
}

/** A setting's Undo this or Keep this draft: its fields on its own side, and the text. */
export function settingDraft(view, file, at, action, words) {
  return { fields: unitFields(view, file, at).fields, text: action === 'undo' ? words.review.undoChange : words.review.keepChange };
}

/** A unit view's comments, the editor's among them: those at the top, and those under each unit by index. */
export function placeUnitComments(view, file, comments, rows) {
  const units = unitsOf(view);
  const result = { top: [], under: new Map() };
  const putUnder = (at, entry) => result.under.set(at, [...(result.under.get(at) ?? []), entry]);
  for (const comment of comments) {
    const placed = hasPlace(comment);
    if (!placed || comment.diffLines != null) {
      const located = rows ? locateComment(file, comment) : { state: 'unknown' };
      if (located.state !== 'inPlace' && located.state !== 'moved') {
        result.top.push({ comment, located });
        continue;
      }
      const at = unitOfRow(view, units, targetPositions(file, located.lines).positions.at(-1).index, placed ? comment : null);
      if (at === null) result.top.push({ comment, located });
      else if (placed && !quoteIn(view, units[at], comment)) result.top.push({ comment, located: CHANGED_SINCE });
      else putUnder(at, { comment, located });
      continue;
    }
    const at = unitAt(view, units, comment);
    if (at === -1 || !quoteIn(view, units[at], comment)) result.top.push({ comment, located: CHANGED_SINCE });
    else putUnder(at, { comment, located: FOUND });
  }
  return result;
}

// rule 5 of selections: the kept runs' entries give their longest common path on the side, with all their lines
function settingsSelection(view, file, units, side, words) {
  if (units.length === 1) return unitFields(view, file, units[0], side);
  const entries = units.map((at) => view.settings.entries[at]);
  const paths = entries.map((entry) => pathOn(entry.path, side));
  let length = 0;
  while (paths.every((path) => length < path.length && path[length] === paths[0][length])) length++;
  if (length === 0) return { refused: words.review.selectSettings };
  const lines = lineFields(file, entries.flatMap((entry) => entry.rows), side);
  return { fields: { setting: paths[0].slice(0, length), side, ...lines } };
}

function ownSide(view, unit) {
  return (view.kind === 'settings' ? unit.op : unit.kind) === 'removed' ? 'old' : 'new';
}

// a unit's place fields on a side, null when the unit isn't on it
function placeOn(view, unit, side) {
  switch (view.kind) {
    case 'settings': {
      const setting = pathOn(unit.path, side);
      return setting === null ? null : { setting };
    }
    case 'notebook': {
      const cell = sideOf(unit, 'cell', side);
      return cell === null ? null : { cell: unit.numbers[side], ...(cell.id === null ? {} : { cellId: cell.id }) };
    }
    case 'slides': {
      const slide = sideOf(unit, 'slide', side);
      return slide === null ? null : { slide: slide.position };
    }
    default: {
      const index = pageIndex(unit, side);
      return index === null ? null : { pdfPage: index + 1 };
    }
  }
}

// a setting's path on a side: keys, and list items by their position on it; null when an item isn't on it
function pathOn(path, side) {
  const result = path.map((segment) => ('key' in segment ? segment.key : segment[side]));
  return result.includes(null) ? null : result;
}

// a paired item's value on a side, or an added or removed item's own `field` on its side; null on a side without it
function sideOf(item, field, side) {
  if (item.kind === 'changed') return item[side];
  if (item.kind === 'unchanged') return item[field] ?? item[side];
  return item.kind === (side === 'old' ? 'added' : 'removed') ? null : item[field];
}

function pageIndex(item, side) {
  if (item.kind === 'changed' || item.kind === 'unchanged') return item[side];
  return item.kind === (side === 'old' ? 'added' : 'removed') ? null : item.index;
}

function hasPlace(comment) {
  return comment.setting != null || comment.cell != null || comment.slide != null || comment.pdfPage != null;
}

// rules 2 and 3 of placement: the entry or item holding a hunk row, the comment's own place first among units sharing it; null for a row in no setting
function unitOfRow(view, units, row, comment) {
  const own = comment === null ? -1 : unitAt(view, units, comment);
  if (own !== -1 && units[own].rows.includes(row)) return own;
  if (view.kind !== 'settings') return itemOfRow(units, row);
  const entry = entryOfRow(units, row);
  return entry === null ? null : units.indexOf(entry);
}

// rule 4 of placement: the unit at a comment's place on its side, -1 when none; a setting's group goes under its last entry
function unitAt(view, units, comment) {
  const { side } = comment;
  if (comment.setting != null) {
    const paths = units.map((entry) => pathOn(entry.path, side));
    const within = (path) => path !== null && comment.setting.every((segment, at) => path[at] === segment);
    const exact = paths.findIndex((path) => within(path) && path.length === comment.setting.length);
    return exact !== -1 ? exact : paths.findLastIndex(within);
  }
  if (comment.cell != null) {
    if (comment.cellId != null) return units.findIndex((item) => sideOf(item, 'cell', side)?.id === comment.cellId);
    return units.findIndex((item) => item.numbers[side] === comment.cell);
  }
  if (comment.slide != null) return units.findIndex((item) => sideOf(item, 'slide', side)?.position === comment.slide);
  return units.findIndex((item) => pageIndex(item, side) === comment.pdfPage - 1);
}

// rule 5 of placement: a comment's quote, cut at its "…", in its unit's text on its side, whitespace runs as one space
function quoteIn(view, unit, comment) {
  if (comment.quote == null) return true;
  const quote = comment.quote.endsWith(ELLIPSIS) ? comment.quote.slice(0, -ELLIPSIS.length) : comment.quote;
  return quote !== '' && unitText(view, unit, comment.side).includes(quote);
}

function unitText(view, unit, side) {
  let parts;
  if (view.kind === 'notebook') {
    const cell = sideOf(unit, 'cell', side);
    parts = cell === null ? [] : [cell.type === 'markdown' ? drawnText(cell.source) : cell.source, ...cell.outputs.flatMap(outputTexts)];
  } else if (view.kind === 'slides') {
    parts = [sideText(unit.content.items, side).text, sideText(unit.notes.items, side).text];
  } else if (view.kind === 'pdf') {
    const page = unit.kind === 'changed' ? unit[side === 'old' ? 'oldPage' : 'newPage'] : unit.page;
    parts = pageIndex(unit, side) === null ? [] : [page.text];
  } else {
    parts = [];
  }
  return parts.join(' ').replace(/\s+/g, ' ').trim();
}

function outputTexts(output) {
  if (output.kind === 'error') return [output.name, output.value, output.traceback];
  if (output.kind === 'markdown') return [drawnText(output.text)];
  return output.kind === 'stream' || output.kind === 'text' ? [output.text] : [];
}

// Markdown's text as the notebook view draws it, which a selection in it quotes
function drawnText(markdown) {
  const prose = proseDiff(textPatch(markdown, markdown), 'markdown');
  return prose.whole ? sideText(prose.items, 'new').text : markdown;
}
