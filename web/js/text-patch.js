/** Builds a whole-file patch from two texts, for content git doesn't diff itself, such as a notebook cell's source. */

import { editScript } from './word-diff.js';

/** A pathless file as `parsePatch` gives it: one hunk of both whole texts by the shortest edit script of their lines; none when both are empty. */
export function textPatch(oldText, newText) {
  const [oldLines, newLines] = [linesOf(oldText), linesOf(newText)];
  const file = { oldPath: null, newPath: null, oldMode: null, newMode: null, binary: false, submodule: false, hunks: [] };
  if (oldLines.length === 0 && newLines.length === 0) return file;
  const ids = new Map();
  const keys = (lines) => lines.map(({ text, noNewline }) => {
    // a last line without a line break differs from the same text with one, as in git's patches
    const key = noNewline ? `${text}\n` : text;
    if (!ids.has(key)) ids.set(key, ids.size);
    return ids.get(key);
  });
  const { removed, added } = editScript(keys(oldLines), keys(newLines));
  const lines = [];
  let [oldIndex, newIndex] = [0, 0];
  const push = (kind, { text, noNewline }) => {
    lines.push({ kind, text, oldLine: kind === '+' ? null : oldIndex + 1, newLine: kind === '-' ? null : newIndex + 1, noNewline });
    if (kind !== '+') oldIndex++;
    if (kind !== '-') newIndex++;
  };
  while (oldIndex < oldLines.length || newIndex < newLines.length) {
    if (oldIndex < oldLines.length && removed[oldIndex]) push('-', oldLines[oldIndex]);
    else if (newIndex < newLines.length && added[newIndex]) push('+', newLines[newIndex]);
    else push(' ', newLines[newIndex]);
  }
  const range = (count) => (count === 0 ? '0,0' : count === 1 ? '1' : `1,${count}`);
  const header = `@@ -${range(oldLines.length)} +${range(newLines.length)} @@`;
  file.hunks.push({ header, oldStart: oldLines.length === 0 ? 0 : 1, oldCount: oldLines.length, newStart: newLines.length === 0 ? 0 : 1,
    newCount: newLines.length, lines });
  return file;
}

function linesOf(text) {
  if (text === '') return [];
  const ended = text.endsWith('\n');
  const lines = (ended ? text.slice(0, -1) : text).split('\n').map((line) => ({ text: line.endsWith('\r') ? line.slice(0, -1) : line, noNewline: false }));
  if (!ended) lines.at(-1).noNewline = true;
  return lines;
}
