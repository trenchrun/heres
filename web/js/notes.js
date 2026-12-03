/** Decisions for an agent's note set: which notes are on what the window shows, where each goes, and what the report says. */

import { targetPositions } from './diff-selection.js';

/** @typedef {{ number: number, commit?: string, uncommitted?: true, base?: string, file?: string,
               lines?: { side: 'old' | 'new', start: number, end: number }, text: string }} Note */
/** @typedef {{ kind: 'commit', hash: string, parent: string, firstParent: string } | { kind: 'uncommitted' }
             | { kind: 'range', base: string, head: string | null }} Shown */

const PLACES = { commit: 'this commit', uncommitted: 'the uncommitted changes', range: 'this range' };
const UNCHANGED = { commit: "which this commit doesn't change", uncommitted: 'which has no uncommitted changes', range: "which this range doesn't change" };

/** Returns the notes on what the window shows, in set order: a commit against its first parent, the uncommitted changes, or a range. */
export function notesOn(notes, shown) {
  return notes.filter((note) => isOn(note, shown));
}

/** Sorts notes into the details pane's (no file, or a file the changes don't list) and each listed file's; while changes are null, only the file-less ones. */
export function notesByPane(notes, changes) {
  const details = [];
  const byFile = new Map();
  for (const note of notes) {
    if (note.file == null) {
      details.push({ note, unchanged: false });
      continue;
    }
    if (changes === null) continue;
    const change = changes.find((entry) => entry.path === note.file) ?? changes.find((entry) => entry.oldPath === note.file);
    if (change === undefined) details.push({ note, unchanged: true });
    else byFile.set(change.path, [...(byFile.get(change.path) ?? []), note]);
  }
  return { details, byFile };
}

/** Places a file's notes in its diff: at the top, or under the row of the last line each one's diff shows; `rows` is false when it shows no rows. */
export function placeNotes(file, notes, rows) {
  const top = [];
  const under = new Map();
  for (const note of notes) {
    if (!rows || note.lines == null) {
      top.push({ note, inDiff: true });
      continue;
    }
    const last = targetPositions(file, note.lines).positions.at(-1);
    if (last === undefined) {
      top.push({ note, inDiff: false });
      continue;
    }
    const key = `${last.hunk}:${last.index}`;
    under.set(key, [...(under.get(key) ?? []), { note, side: note.lines.side }]);
  }
  return { top, under };
}

/** Names where a note is, for its card. */
export function noteLabel(note, { placement, kind, inDiff }) {
  const lines = note.lines == null ? null : linesLabel(note.lines);
  if (placement === 'details') {
    if (note.file == null) return `On ${PLACES[kind]}`;
    const unchanged = `${note.file}, ${UNCHANGED[kind]}`;
    return lines === null ? unchanged : `${unchanged} · ${lines}`;
  }
  if (lines === null) return 'File';
  return placement === 'top' && !inDiff ? `${lines}, not in the diff` : lines;
}

/** Whether the window shows what a note is on: its place, and its file when it has one, matched by path or old path. */
export function isShowing(note, shown, file) {
  if (!isOn(note, shown)) return false;
  return note.file == null || (file != null && (file.path === note.file || file.oldPath === note.file));
}

/** The report's note: the current note's number, count and text while the window shows what it is on, or null. */
export function reportedNote(notes, current, shown, file) {
  const note = notes.find((candidate) => candidate.number === current);
  if (note === undefined || !isShowing(note, shown, file)) return null;
  return { number: note.number, count: notes.length, text: note.text };
}

/** Whether showing a note keeps the open range: true for a note on a commit, without a base, that the range's log has loaded. */
export function keepsRange(note, { range, isLoaded }) {
  return range != null && note.commit != null && note.base == null && isLoaded(note.commit);
}

function isOn(note, shown) {
  switch (shown?.kind) {
    case 'commit':
      return note.base == null && note.commit === shown.hash && shown.parent === shown.firstParent;
    case 'uncommitted':
      return note.base == null && note.uncommitted === true;
    case 'range':
      return note.base === shown.base && (shown.head === null ? note.uncommitted === true : note.commit === shown.head);
    default:
      return false;
  }
}

function linesLabel({ side, start, end }) {
  const span = start === end ? `line ${start}` : `lines ${start}–${end}`;
  return side === 'old' ? `Old ${span}` : span[0].toUpperCase() + span.slice(1);
}
