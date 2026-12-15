/** The diff pane's model: which state a file's diff shows, and its rows in the unified and side-by-side layouts. */

import { shortHash } from './format.js';
import { pairLines } from './word-diff.js';

/** @typedef {import('./diff-parse.js').FilePatch} FilePatch */
/** @typedef {import('./diff-parse.js').Line} Line */
/** @typedef {{ line: Line, ranges: [number, number][] }} Side */

const MAX_LINES = 3000;
const MAX_SIZE = 1024 * 1024;
const NO_OBJECT = /^0+$/;
const SUBMODULE = '160000';

/** Returns the ids of a change's blobs for the `blobs` request: each side that exists and isn't a submodule commit. */
export function blobIds(change) {
  const sides = [
    [change.oldBlob, change.oldMode],
    [change.newBlob, change.newMode],
  ];
  return sides.filter(([id, mode]) => !NO_OBJECT.test(id) && mode !== SUBMODULE).map(([id]) => id);
}

/** Returns the ids of an uncommitted change's blobs for the `blobs` request: its old side, when that is an object and not a submodule commit. */
export function uncommittedBlobIds(change) {
  const { oldBlob, oldMode } = change;
  return oldBlob === null || NO_OBJECT.test(oldBlob) || oldMode === SUBMODULE ? [] : [oldBlob];
}

/** True for an uncommitted change that is an untracked file the base lacks, whose `untrackedDiff` patch adds the whole file. */
export function addsWholeFile(change) {
  return change.untracked && change.status === 'A';
}

/** Picks the state a change's diff shows from its patch, its blobs by id and the raw patch's length, with that state's details. */
export function classify(change, file, blobs, rawSize, working = undefined) {
  if (file.submodule) return { state: 'submodule', oldCommit: objectId(change.oldBlob), newCommit: objectId(change.newBlob) };
  const oldBlob = blobs.get(change.oldBlob) ?? null;
  // an uncommitted change's new side is the working file, a `parseWorking` result, rather than a blob
  const newBlob = working === undefined ? (blobs.get(change.newBlob) ?? null) : working;
  if (oldBlob?.lfs || newBlob?.lfs) return { state: 'lfs', old: lfsSide(oldBlob), new: lfsSide(newBlob) };
  if (file.binary) return { state: 'binary', oldSize: oldBlob?.size ?? null, newSize: newBlob?.size ?? null };
  const noHunks = file.hunks.length === 0;
  if (noHunks && file.oldMode !== null && file.newMode !== null && file.oldMode !== file.newMode) {
    return { state: 'modeOnly', oldMode: file.oldMode, newMode: file.newMode };
  }
  if (noHunks && (change.status === 'R' || change.status === 'C') && change.similarity === 100) return { state: 'unchangedRename' };
  if (noHunks && (change.status === 'A' || change.status === 'D')) return { state: 'empty' };
  const lines = file.hunks.reduce((total, hunk) => total + hunk.lines.length, 0);
  if (lines > MAX_LINES || rawSize > MAX_SIZE) return { state: 'large', lines, size: rawSize };
  return { state: 'text' };
}

/** Lists each hunk's header followed by its lines, each with the word ranges to highlight. */
export function unifiedRows(file) {
  const rows = [];
  for (const hunk of file.hunks) {
    rows.push({ type: 'hunk', header: hunk.header });
    const pairs = pairLines(hunk);
    hunk.lines.forEach((line, index) => rows.push({ type: 'line', line, ranges: pairs.get(index)?.ranges ?? [] }));
  }
  return rows;
}

/** Lists each hunk's header followed by rows of old and new sides: context on both, a change block's k-th removed and added lines. */
export function splitRows(file) {
  const rows = [];
  for (const hunk of file.hunks) {
    rows.push({ type: 'hunk', header: hunk.header });
    const { lines } = hunk;
    const pairs = pairLines(hunk);
    const side = (index) => ({ line: lines[index], ranges: pairs.get(index)?.ranges ?? [] });
    let at = 0;
    while (at < lines.length) {
      if (lines[at].kind === ' ') {
        rows.push({ type: 'pair', left: side(at), right: side(at) });
        at++;
        continue;
      }
      const removedStart = at;
      while (at < lines.length && lines[at].kind === '-') at++;
      const addedStart = at;
      while (at < lines.length && lines[at].kind === '+') at++;
      const [removed, added] = [addedStart - removedStart, at - addedStart];
      for (let k = 0; k < Math.max(removed, added); k++) {
        rows.push({ type: 'pair', left: k < removed ? side(removedStart + k) : null, right: k < added ? side(addedStart + k) : null });
      }
    }
  }
  return rows;
}

function objectId(id) {
  return NO_OBJECT.test(id) ? null : id;
}

// a side that isn't an LFS pointer shows its blob's own size
function lfsSide(blob) {
  if (blob === null) return null;
  return blob.lfs ? { size: blob.lfs.size, oid: shortHash(blob.lfs.oid) } : { size: blob.size, oid: null };
}
