/** Image compare and SVG compare's model: an image change's sides, the `content` reply read into a side, the view's state and its layout. */

import { imageType } from './file-kinds.js';
import { fill } from './words.js';

/** @typedef {{ hash: string|null, path: string }} SideRequest   null hash: the working tree */
/** @typedef {{ state: 'shown', type: string, url: string, size: number } | { state: 'absent' } | { state: 'notRegular' }
             | { state: 'tooLarge', size: number }} Side */

/** The most bytes of a side the `content` request returns, as GitCore limits it. */
export const CONTENT_LIMIT = 10 * 1024 * 1024;

const LAYOUTS = new Set(['sideBySide', 'blend']);
const ENTRY = /^(\d{6}) (\w+) ([0-9a-f]{40}|[0-9a-f]{64}) (\d+|-)\0$/;
const WORKING = /^(\d+)\n$/;
const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/;
const SCHEME = /^([a-z][a-z0-9+.-]*):/i;

/** The `content` requests of an image change's sides at what's shown, `{ old, new }`, each null when that side doesn't exist. */
export function imageSides(change, { hash, parent, uncommitted }) {
  const old = change.status === 'A' || parent === 'empty' ? null : { hash: parent, path: change.oldPath ?? change.path };
  const updated = change.status === 'D' ? null : { hash: uncommitted ? null : hash, path: change.path };
  return { old, new: updated };
}

/** A `content` reply's state: the file's bytes, or why there are none; throws naming what was expected for malformed output. */
export function contentOf(reply) {
  const read = checkedContent(reply, 'contentOf');
  return read.state === 'present' ? { state: 'present', bytes: Uint8Array.from(atob(read.content), (char) => char.charCodeAt(0)) } : read;
}

/** Reads a `content` reply into a side, with a `data:` URL of the image's type; throws naming what was expected for malformed output. */
export function parseContent(reply, path) {
  const type = imageType(path);
  if (type === null) throw malformed('parseContent', `an image or SVG path, got ${JSON.stringify(path)}`);
  const read = checkedContent(reply, 'parseContent');
  return read.state === 'present' ? { state: 'shown', type, url: `data:${type};base64,${read.content}`, size: read.size } : read;
}

/** The image view's state from both sides: added, removed, changed, or info with the reason the sizes show instead. */
export function compareState(change, old, updated) {
  const sides = [old, updated].filter((side) => side !== null && side.state !== 'absent');
  if (sides.some((side) => side.state === 'tooLarge')) return { state: 'info', reason: 'tooLarge' };
  if (sides.some((side) => side.state === 'notRegular')) return { state: 'info', reason: 'notRegular' };
  const [before, after] = [old, updated].map((side) => (side?.state === 'shown' ? side : null));
  if (before !== null && after !== null) return { state: 'changed', old: before, new: after };
  if (after !== null) return { state: 'added', side: after };
  if (before !== null) return { state: 'removed', side: before };
  throw new Error(`compareState: expected a version of ${change.path} on either side`);
}

/** The image layout a stored preference names: `blend`, else `sideBySide` for a missing or unknown value. */
export function imageLayout(value) {
  return LAYOUTS.has(value) ? value : 'sideBySide';
}

/** Resolves a Markdown image's source against the document's path: a repository path of an image, or a placeholder's reason, with a web image's host. */
export function resolveImage(src, docPath) {
  const address = src.trim();
  const scheme = SCHEME.exec(address)?.[1].toLowerCase();
  if (scheme === 'http' || scheme === 'https' || address.startsWith('//')) return { reason: 'web', host: host(address) };
  if (scheme !== undefined) return { reason: 'scheme' };
  const local = decoded(address.replace(/[?#].*$/, ''));
  const base = local.startsWith('/') ? [] : docPath.split('/').slice(0, -1);
  const parts = [];
  for (const part of [...base, ...local.split('/')]) {
    if (part === '' || part === '.') continue;
    if (part !== '..') parts.push(part);
    else if (parts.pop() === undefined) return { reason: 'outside' };
  }
  const path = parts.join('/');
  return imageType(path) === null ? { reason: 'type' } : { path };
}

/** An image placeholder's reason, from an image loader's result: a web image's host, a missing path, a format, or why the image doesn't show. */
export function placeholderReason(result, words) {
  const texts = words.images;
  switch (result.reason) {
    case 'web':
      return result.host === '' ? texts.web : `${texts.web} · ${result.host}`;
    case 'notFound':
      return fill(texts.notFound, { path: result.path });
    case 'tooLarge':
      return texts.placeholderTooLarge;
    case 'notRegular':
      return texts.placeholderNotRegular;
    case 'failed':
      return fill(texts.failed, { error: result.error });
    case 'format':
      return fill(texts.format, { format: result.format });
    case 'type':
    case 'outside':
    case 'scheme':
    case 'undecodable':
      return texts[result.reason];
    default:
      throw new Error(`placeholderReason: no text for the reason ${JSON.stringify(result.reason)}`);
  }
}

// a reply's state, with its base64 content and size when present; `caller` names the function in errors
function checkedContent(reply, caller) {
  if (reply === null || typeof reply !== 'object' || typeof reply.content !== 'string' || !BASE64.test(reply.content)) {
    throw malformed(caller, 'a reply with base64 content');
  }
  const { content } = reply;
  let size;
  if (typeof reply.entry === 'string') {
    if (reply.entry === '') return absent(content, caller);
    const [, mode, kind, , objectSize] = ENTRY.exec(reply.entry) ?? [];
    if (mode === undefined) throw malformed(caller, 'an entry of a mode, type, object id and size ending in NUL');
    if (mode === '120000' || kind !== 'blob' || objectSize === '-') return { state: 'notRegular' };
    size = Number(objectSize);
  } else if (typeof reply.working === 'string') {
    if (reply.working === '') return absent(content, caller);
    const [, workingSize] = WORKING.exec(reply.working) ?? [];
    if (workingSize === undefined) throw malformed(caller, 'a working output of a size on one line');
    size = Number(workingSize);
  } else {
    throw malformed(caller, 'an entry or working output');
  }
  if (content === '' && size > CONTENT_LIMIT) return { state: 'tooLarge', size };
  if (content === '' && size > 0) throw malformed(caller, `the content of a ${size}-byte file within the limit`);
  return { state: 'present', content, size };
}

function absent(content, caller) {
  if (content !== '') throw malformed(caller, 'no content for an absent path');
  return { state: 'absent' };
}

function host(address) {
  try {
    return new URL(address, 'https://invalid/').host;
  } catch {
    return '';
  }
}

function decoded(path) {
  try {
    return decodeURIComponent(path);
  } catch {
    return path;
  }
}

function malformed(caller, expected) {
  return new Error(`${caller}: expected ${expected}`);
}
