/** The Preview view's model: reads the `filePreview` request's replies and decides what a change shows, its pictures with a line or why there are none. */

import { fileKind } from './file-kinds.js';
import { formatSize } from './format.js';
import { compareState } from './image-compare.js';

/** @typedef {{ state: 'shown', url: string, size: number, caption: string } | { state: 'noPicture'|'tookTooLong'|'tooLarge', size: number }
             | { state: 'absent' } | { state: 'notRegular' }} PreviewSide */

const SIZED_STATES = ['noPicture', 'tookTooLong', 'tooLarge'];
const BARE_STATES = ['absent', 'notRegular'];
const REASONS = ['tooLarge', 'notRegular', 'tookTooLong', 'noPicture'];
const PAGED_KINDS = new Set(['richText', 'document', 'deck', 'sheet']);
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

/** Reads a `filePreview` reply into a side, with the picture's `data:` URL and the file's size as its caption; throws naming what was expected. */
export function readPreview(reply) {
  if (typeof reply !== 'object' || reply === null) throw new Error(`readPreview: expected an object, got ${JSON.stringify(reply)}`);
  const { state } = reply;
  if (BARE_STATES.includes(state)) return { state };
  if (state !== 'drawn' && !SIZED_STATES.includes(state)) {
    throw new Error(`readPreview: expected a state of ${['drawn', ...SIZED_STATES, ...BARE_STATES].join(', ')}, got ${JSON.stringify(state)}`);
  }
  const { png, size } = reply;
  if (!Number.isInteger(size) || size < 0) throw new Error(`readPreview: expected size to be a whole number of bytes, got ${JSON.stringify(size)}`);
  if (state !== 'drawn') return { state, size };
  if (typeof png !== 'string' || !BASE64.test(png)) throw new Error('readPreview: expected png to be a picture in base64');
  return { state: 'shown', url: `data:image/png;base64,${png}`, size, caption: formatSize(size) };
}

/** The view of a change's sides, null for one it lacks: the comparison with its line, or the reason there's none. */
export function previewView(change, old, updated) {
  const reason = REASONS.find((state) => old?.state === state || updated?.state === state);
  if (reason !== undefined) return { kind: 'lines', quickLook: reason };
  const compare = compareState(change, old, updated);
  return { kind: 'image', compare, quickLook: lineOf(change, compare) };
}

function lineOf(change, compare) {
  const paged = PAGED_KINDS.has(fileKind(change));
  if (compare.state === 'changed' && compare.old.url === compare.new.url) return paged ? 'sameFirstPage' : 'samePicture';
  return paged ? 'firstPage' : null;
}
