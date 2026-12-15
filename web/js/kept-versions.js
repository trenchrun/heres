/** Heres' versions: reading the versions reply, and a version's summary. */

import { changesSummary } from './changes-summary.js';
import { formatDate } from './format.js';
import { fill } from './words.js';

/** @typedef {{ hash: string, folderId: string, folder: string, base: string|null, time: number, trigger: string, from?: number,
               agent: string|null, changes: { status: string, path: string }[], more: number, leftOut: number }} Version */

const REF = /^refs\/heres\/versions\/([0-9a-f]{16})\/(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const FULL_HASH = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const SUBJECT = 'Version kept by Heres';
const TRIGGERS = new Set(['settled', 'continuing', 'turn', 'opened', 'beforeGetBack', 'gotBack', 'undoneGetBack']);
// the triggers of Get back's versions, which hold `from`: the time of the version it got back
const FROM_TRIGGERS = new Set(['beforeGetBack', 'gotBack']);
const STATUSES = new Set(['A', 'D', 'M', 'T']);
const FIELDS = 5;

/** Reads a versions reply, newest first; throws naming the ref of a record that isn't a Heres version. */
export function parseVersions({ versions }) {
  if (versions === '') return [];
  if (!versions.endsWith('\0\n')) throw malformed('records each ending in NUL and a newline');
  return versions
    .slice(0, -2)
    .split('\0\n')
    .map(parseVersion)
    .sort((a, b) => b.time - a.time);
}

/** Checks the `keptVersions` reply: whether the folder keeps versions, whether it is a folder without git, and the latest failure or null. */
export function parseKeptState(reply) {
  const { on, folder, failure } = reply ?? {};
  for (const [field, value] of [['on', on], ['folder', folder]]) {
    if (typeof value !== 'boolean') throw new Error(`parseKeptState: expected ${field} to be true or false, got ${JSON.stringify(value)}`);
  }
  if (failure !== null && typeof failure !== 'string') {
    throw new Error(`parseKeptState: expected failure to be a message or null, got ${JSON.stringify(failure)}`);
  }
  return { on, folder, failure };
}

/** A version's one-line summary in the window's words, from its recorded changes, counting those beyond them. */
export function versionSummary(version, words) {
  const changes = version.changes.map(({ status, path }) => ({ status, path, oldPath: null }));
  return changesSummary(changes, words, version.more);
}

/** The hash a version compares with: the folder's version recorded just before it on the same base, else its base, else 'empty'. */
export function compareWith(version, versions) {
  let previous = null;
  for (const other of versions) {
    if (other.folderId === version.folderId && other.time < version.time && (previous === null || other.time > previous.time)) previous = other;
  }
  if (previous !== null && previous.base === version.base) return previous.hash;
  return version.base ?? 'empty';
}

/** The versions as log commits, each with `kept` holding its version: its parent is what it compares with, none for the empty tree. */
export function versionEntries(versions, words) {
  return versions.map((version) => {
    const compared = compareWith(version, versions);
    const parents = compared === 'empty' ? [] : [compared];
    const subject = versionSummary(version, words);
    return { hash: version.hash, parents, author: version.agent ?? words.timeline.heres, time: version.time, coauthors: [], subject, kept: version };
  });
}

/** A version's details for its timeline card: who made it, why Heres recorded it, and the large files left out, null without any. */
export function versionDetails(version, words, now) {
  const texts = words.keptVersions;
  return {
    who: version.agent ?? words.timeline.heres,
    why: FROM_TRIGGERS.has(version.trigger) ? fill(texts[version.trigger], { date: formatDate(version.from, now) }) : texts[version.trigger],
    leftOut: version.leftOut === 0 ? null : fill(texts.leftOut, { count: version.leftOut }),
  };
}

/** The version a folder's unsaved changes compare with, or null: its newest on `head`, a null head matching no base, or a history's (`heres`) HEAD. */
export function unsavedBase(versions, { folder, head, history = 'git' }) {
  if (history === 'heres') return versions.find((version) => version.hash === head) ?? null;
  let newest = null;
  for (const version of versions) {
    if (version.folder === folder && version.base === head && (newest === null || version.time > newest.time)) newest = version;
  }
  return newest;
}

function parseVersion(text) {
  const fields = text.split('\0');
  if (fields.length !== FIELDS) throw malformed(`${FIELDS} NUL-separated fields per version, got ${fields.length}`);
  const [ref, hash, parent, time, message] = fields;
  const match = REF.exec(ref);
  if (!match) throw malformed(`a ref under refs/heres/versions/<folder id>/<hash>, got ${JSON.stringify(ref)}`);
  if (!FULL_HASH.test(hash)) throw malformed(`a full commit hash in ${ref}, got ${JSON.stringify(hash)}`);
  if (parent !== '' && !FULL_HASH.test(parent)) throw malformed(`one parent or none in ${ref}, got ${JSON.stringify(parent)}`);
  if (!/^\d+$/.test(time)) throw malformed(`a Unix time in seconds in ${ref}, got ${JSON.stringify(time)}`);
  const record = readRecord(message, ref);
  return { hash, folderId: match[1], base: parent || null, time: Number(time), ...record };
}

// the message's subject, a blank line and one JSON line holding `heres: 1`
function readRecord(message, ref) {
  const lines = message.split('\n');
  let record = null;
  if (lines.length === 4 && lines[0] === SUBJECT && lines[1] === '' && lines[3] === '') {
    try {
      record = JSON.parse(lines[2]);
    } catch {
      record = null;
    }
  }
  if (record?.heres !== 1) throw malformed(`a Heres version, got ${ref}`);
  const { folder, trigger, from, agent, changes, more, leftOut } = record;
  check(typeof folder === 'string' && folder !== '', 'folder', 'a path', folder, ref);
  check(TRIGGERS.has(trigger), 'trigger', 'settled, continuing, turn, opened, beforeGetBack, gotBack or undoneGetBack', trigger, ref);
  if (FROM_TRIGGERS.has(trigger)) check(Number.isInteger(from) && from >= 0, 'from', `a Unix time for ${trigger}`, from, ref);
  check(agent === null || typeof agent === 'string', 'agent', 'a name or null', agent, ref);
  check(Array.isArray(changes) && changes.every(isChange), 'changes', 'a list of statuses A, D, M or T with paths', changes, ref);
  check(Number.isInteger(more) && more >= 0, 'more', 'a count', more, ref);
  check(Number.isInteger(leftOut) && leftOut >= 0, 'leftOut', 'a count', leftOut, ref);
  return {
    folder,
    trigger,
    ...(FROM_TRIGGERS.has(trigger) && { from }),
    agent,
    changes: changes.map(([status, path]) => ({ status, path })),
    more,
    leftOut,
  };
}

function isChange(change) {
  return Array.isArray(change) && change.length === 2 && STATUSES.has(change[0]) && typeof change[1] === 'string' && change[1] !== '';
}

function check(valid, field, expected, value, ref) {
  if (!valid) throw malformed(`${field} to be ${expected} in ${ref}, got ${JSON.stringify(value)}`);
}

function malformed(expected) {
  return new Error(`parseVersions: expected ${expected}`);
}
