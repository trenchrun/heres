/** Parsers turning the bridge's raw git output into refs, commits, commit details, changed files and blob info. */

/** @typedef {{ name: string, short: string, kind: 'branch'|'remote'|'tag', hash: string, current: boolean }} Ref */
/** @typedef {{ hash: string|null, ref: string|null }} Head */
/** @typedef {{ hash: string, parents: string[], author: string, email: string, time: number, subject: string,
               coauthors: { name: string, email: string }[] }} Commit */
/** @typedef {{ hash: string, parents: string[], author: string, authorEmail: string, authorTime: number,
               committer: string, committerEmail: string, committerTime: number, message: string }} CommitDetails */
/** @typedef {{ status: 'A'|'M'|'D'|'R'|'C'|'T', path: string, oldPath: string|null, similarity: number|null,
               oldMode: string, newMode: string, oldBlob: string, newBlob: string, added: number|null, deleted: number|null }} Change */
/** @typedef {Omit<Change, 'newMode'|'oldBlob'|'newBlob'> & { newMode: string|null, oldBlob: string|null, newBlob: string|null,
               untracked: boolean, conflicted: boolean, repository: boolean }} UncommittedChange */
/** @typedef {{ id: string, type: string, size: number, lfs: { oid: string, size: number }|null }} BlobInfo */
/** @typedef {{ path: string, head: string|null, branch: string|null, detached: boolean, bare: boolean,
               locked: string|null, prunable: boolean }} Worktree */

const REF_KINDS = [
  ['refs/heads/', 'branch'],
  ['refs/remotes/', 'remote'],
  ['refs/tags/', 'tag'],
];
const LOG_FIELDS = 7;
const COAUTHOR_SEPARATOR = '\x1f';
const NAME_AND_EMAIL = /^(.*)<([^<]*)>$/s;
const RAW_ENTRY = /^:(\d{6}) (\d{6}) ([0-9a-f]{4,64}) ([0-9a-f]{4,64}) (\S)(\d*)$/;
const NUMSTAT_ENTRY = /^(\d+|-)\t(\d+|-)\t(.*)$/s;
const STATUSES = new Set(['A', 'M', 'D', 'R', 'C', 'T']);
const FULL_HASH_LINE = /^(?:[0-9a-f]{40}|[0-9a-f]{64})\n$/;
const FULL_HASH = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const UNBORN_HASH = /^(?:0{40}|0{64})$/;
const WORKTREE_PREFIX = 'worktree ';
const TRACK = /^(?:ahead (\d+)|behind (\d+)|ahead (\d+), behind (\d+)|)$/;
const TRACKED_RECORD = /^1 \S\S \S{4} \d{6} \d{6} \d{6} [0-9a-f]+ [0-9a-f]+ (.+)$/s;
const CONFLICTED_RECORD = /^u \S\S \S{4} \d{6} \d{6} \d{6} \d{6} [0-9a-f]+ [0-9a-f]+ [0-9a-f]+ (.+)$/s;
const UNTRACKED_RECORD = /^\? (.+)$/s;
// the blobs request returns the contents of the blobs up to this size, as GitClient selects them
const SMALL_BLOB_LIMIT = 1024;
const LFS_VERSION = 'version https://git-lfs.github.com/spec/v1\n';

/** Reads the branches, remote branches and tags, without symbolic refs, and the commit and branch HEAD points at. */
export function parseRefs({ forEachRef, head }) {
  const refs = [];
  for (const line of lineRecords(forEachRef, 'parseRefs')) {
    const fields = line.split('\0');
    if (fields.length !== 5) throw malformed('parseRefs', `5 NUL-separated fields per ref, got ${fields.length}`);
    const [object, peeled, name, symref, headFlag] = fields;
    if (symref !== '') continue;
    const [prefix, kind] = REF_KINDS.find(([prefix]) => name.startsWith(prefix)) ?? [];
    if (!kind) throw malformed('parseRefs', `a ref under refs/heads/, refs/remotes/ or refs/tags/, got ${JSON.stringify(name)}`);
    refs.push({ name, short: name.slice(prefix.length), kind, hash: peeled || object, current: headFlag === '*' });
  }
  if (head !== '' && !/^[0-9a-f]{4,64}\n$/.test(head)) throw malformed('parseRefs', `HEAD's hash on a line, got ${JSON.stringify(head)}`);
  return { refs, head: { hash: head.trim() || null, ref: refs.find((ref) => ref.current)?.name ?? null } };
}

/** The ref origin/HEAD points at, such as refs/remotes/origin/main, from the refs reply's for-each-ref output; null without one. */
export function parseOriginHead({ forEachRef }) {
  for (const line of lineRecords(forEachRef, 'parseOriginHead')) {
    const fields = line.split('\0');
    if (fields.length !== 5) throw malformed('parseOriginHead', `5 NUL-separated fields per ref, got ${fields.length}`);
    if (fields[2] === 'refs/remotes/origin/HEAD' && fields[3] !== '') return fields[3];
  }
  return null;
}

/** Reads each local branch's upstream ref, or null when it has none. */
export function parseUpstreams({ upstreams }) {
  const map = new Map();
  for (const line of lineRecords(upstreams, 'parseUpstreams')) {
    const fields = line.split('\0');
    if (fields.length !== 2) throw malformed('parseUpstreams', `2 NUL-separated fields per branch, got ${fields.length}`);
    const [branch, upstream] = fields;
    if (!branch.startsWith('refs/heads/')) throw malformed('parseUpstreams', `a branch under refs/heads/, got ${JSON.stringify(branch)}`);
    map.set(branch, upstream || null);
  }
  return map;
}

/** Reads the configured remotes' names. */
export function parseRemotes({ remotes }) {
  const names = lineRecords(remotes, 'parseRemotes');
  if (names.includes('')) throw malformed('parseRemotes', 'a remote name on each line, got ""');
  return names;
}

/** Reads the refs reply's user.email: the value, or null when it's unset; throws for output that doesn't end in NUL. */
export function parseUserEmail({ userEmail }) {
  if (userEmail === '') return null;
  if (!/^[^\0]*\0$/.test(userEmail)) throw malformed('parseUserEmail', `the value followed by a NUL, got ${JSON.stringify(userEmail)}`);
  return userEmail.slice(0, -1);
}

/** Reads `worktree list --porcelain -z` output. */
export function parseWorktrees({ worktrees }) {
  const list = [];
  let current = null;
  for (const line of nulRecords(worktrees, 'parseWorktrees')) {
    if (current === null) {
      if (!line.startsWith(WORKTREE_PREFIX)) {
        throw malformed('parseWorktrees', `a record starting with "worktree <path>", got ${JSON.stringify(line)}`);
      }
      current = { path: line.slice(WORKTREE_PREFIX.length), head: null, branch: null, detached: false, bare: false, locked: null, prunable: false };
      list.push(current);
      continue;
    }
    const space = line.indexOf(' ');
    const [attribute, value] = space === -1 ? [line, null] : [line.slice(0, space), line.slice(space + 1)];
    // an empty line ends the record; git may add attributes this doesn't know
    if (line === '') current = null;
    else if (attribute === 'HEAD') current.head = worktreeHead(value);
    else if (attribute === 'branch') current.branch = value;
    else if (attribute === 'detached') current.detached = true;
    else if (attribute === 'bare') current.bare = true;
    else if (attribute === 'locked') current.locked = value ?? '';
    else if (attribute === 'prunable') current.prunable = true;
  }
  return list;
}

function worktreeHead(value) {
  if (!FULL_HASH.test(value ?? '')) {
    throw malformed('parseWorktrees', `HEAD's hash of 40 or 64 hexadecimal digits, got ${JSON.stringify(value ?? '')}`);
  }
  return UNBORN_HASH.test(value) ? null : value;
}

/** Reads how many commits HEAD has that its upstream lacks, and the reverse. */
export function parseAheadBehind({ counts }) {
  const match = /^(\d+)\t(\d+)\n$/.exec(counts);
  if (!match) throw malformed('parseAheadBehind', `2 tab-separated counts on one line, got ${JSON.stringify(counts)}`);
  return { ahead: Number(match[1]), behind: Number(match[2]) };
}

/** Reads `tracks`' output: each branch's commits ahead of and behind its upstream, or gone. */
export function parseTracks({ tracks }) {
  const map = new Map();
  for (const line of lineRecords(tracks, 'parseTracks')) {
    const fields = line.split('\0');
    if (fields.length !== 2) throw malformed('parseTracks', `2 NUL-separated fields per branch, got ${fields.length}`);
    const [branch, track] = fields;
    if (!branch.startsWith('refs/heads/')) throw malformed('parseTracks', `a branch under refs/heads/, got ${JSON.stringify(branch)}`);
    map.set(branch, readTrack(track));
  }
  return map;
}

// no upstream and an up-to-date one both print nothing
function readTrack(track) {
  if (track === 'gone') return { ahead: 0, behind: 0, gone: true };
  const match = TRACK.exec(track);
  if (match === null) {
    throw malformed('parseTracks', `a track of "ahead N", "behind N", "ahead N, behind M", "gone" or nothing, got ${JSON.stringify(track)}`);
  }
  const [, ahead, behind, both, bothBehind] = match;
  return { ahead: Number(ahead ?? both ?? 0), behind: Number(behind ?? bothBehind ?? 0), gone: false };
}

/** Reads a log's commits, keeping the first `limit` and flagging a longer log as truncated. */
export function parseLog({ log, limit }) {
  if (!Number.isInteger(limit)) throw malformed('parseLog', `an integer limit, got ${JSON.stringify(limit)}`);
  const fields = nulRecords(log, 'parseLog');
  if (fields.length % LOG_FIELDS !== 0) {
    throw malformed('parseLog', `groups of ${LOG_FIELDS} NUL-separated fields, got ${fields.length} fields`);
  }
  const total = fields.length / LOG_FIELDS;
  const commits = new Array(Math.min(total, limit));
  for (let index = 0; index < commits.length; index++) {
    const at = index * LOG_FIELDS;
    commits[index] = {
      hash: fields[at],
      parents: hashList(fields[at + 1]),
      author: fields[at + 2],
      email: fields[at + 3],
      time: unixTime(fields[at + 4], 'parseLog'),
      subject: fields[at + 5],
      coauthors: coauthorList(fields[at + 6]),
    };
  }
  return { commits, truncated: total > limit };
}

function coauthorList(text) {
  if (text === '') return [];
  return text.split(COAUTHOR_SEPARATOR).map((value) => {
    const match = NAME_AND_EMAIL.exec(value);
    return match ? { name: match[1].trim(), email: match[2] } : { name: value, email: '' };
  });
}

/** Reads a commit's parents, author, committer and full message. */
export function parseCommit({ show }) {
  const fields = show.split('\0');
  if (fields.length !== 9) throw malformed('parseCommit', `9 NUL-separated fields, got ${fields.length}`);
  const [hash, parents, author, authorEmail, authorTime, committer, committerEmail, committerTime, message] = fields;
  return {
    hash,
    parents: hashList(parents),
    author,
    authorEmail,
    authorTime: unixTime(authorTime, 'parseCommit'),
    committer,
    committerEmail,
    committerTime: unixTime(committerTime, 'parseCommit'),
    message: message.replace(/\n+$/, ''),
  };
}

/** Splits a commit message into its subject, the first paragraph as git takes it, and the body after it. */
export function splitMessage(message) {
  const separator = /\n[ \t]*\n/.exec(message);
  if (!separator) return { subject: message, body: '' };
  return { subject: message.slice(0, separator.index), body: message.slice(separator.index + separator[0].length).replace(/^(?:[ \t]*\n)+/, '') };
}

/** Reads the files a commit changes from `--raw` entries, joined by path with their `--numstat` line counts. */
export function parseChanges({ diffTree }) {
  const { changes, uncounted } = readChanges(diffTree, 'parseChanges');
  if (uncounted.length > 0) throw malformed('parseChanges', `a numstat entry for ${JSON.stringify(uncounted[0].path)}`);
  return changes;
}

/** Merges `status` and `diffIndex` into the changes against `head`, or, given `treeDiff`, against the base, with each untracked file it kept as one change. */
export function parseUncommitted({ head, status, diffIndex, treeDiff, keptUntracked = '' }) {
  if (head !== '' && !FULL_HASH_LINE.test(head)) throw malformed('parseUncommitted', `HEAD's full hash on a line, got ${JSON.stringify(head)}`);
  if (treeDiff !== undefined && treeDiff !== '' && !treeDiff.endsWith('\0')) {
    throw malformed('parseUncommitted', "treeDiff's paths, each followed by a NUL");
  }
  const sinceBase = new Set(treeDiff?.split('\0').slice(0, -1));
  const tracked = new Set();
  const conflicted = new Set();
  const untracked = [];
  for (const record of nulRecords(status, 'parseUncommitted')) {
    const [, conflictedPath] = CONFLICTED_RECORD.exec(record) ?? [];
    const [, trackedPath = conflictedPath] = TRACKED_RECORD.exec(record) ?? [];
    const [, untrackedPath] = UNTRACKED_RECORD.exec(record) ?? [];
    if (conflictedPath !== undefined) conflicted.add(conflictedPath);
    if (trackedPath !== undefined) tracked.add(trackedPath);
    else if (untrackedPath !== undefined) untracked.push(untrackedPath);
    else throw malformed('parseUncommitted', `a status record "1 …", "u …" or "? <path>", got ${JSON.stringify(record)}`);
  }

  // a raw entry without line counts is a file whose content and mode match HEAD's or the base's, such as a stat-dirty one
  const { changes } = readChanges(diffIndex, 'parseUncommitted');
  // diffs run without Git LFS's filter, so a touched LFS file gets line counts: keep only the paths status lists or HEAD changed since the base
  const listed = changes
    .filter((change) => tracked.has(change.path) || sinceBase.has(change.path))
    .map((change) => ({ ...change, untracked: false, conflicted: conflicted.has(change.path), repository: false }));
  const kept = keptPairs(keptUntracked, listed, untracked);
  const added = untracked.filter((entry) => !kept.has(entry)).map((entry) => {
    const repository = entry.endsWith('/');
    return {
      status: 'A',
      path: repository ? entry.slice(0, -1) : entry,
      oldPath: null,
      similarity: null,
      oldMode: '000000',
      newMode: null,
      oldBlob: null,
      newBlob: null,
      added: null,
      deleted: null,
      untracked: true,
      conflicted: false,
      repository,
    };
  });
  const merged = listed.flatMap((change) => {
    const pair = change.status === 'D' ? kept.get(change.path) : undefined;
    if (pair === undefined) return [change];
    if (pair.working === change.oldBlob) return [];
    return [{ ...change, status: 'M', newMode: null, newBlob: null, added: null, deleted: null, untracked: true }];
  });
  return { head: head.trim() || null, changes: [...merged, ...added] };
}

// the kept untracked files by path, each checked against the deleted change and the untracked file it pairs
function keptPairs(keptUntracked, listed, untracked) {
  const expected = "keptUntracked's base blob, working blob and path, each followed by a NUL";
  if (keptUntracked !== '' && !keptUntracked.endsWith('\0')) throw malformed('parseUncommitted', expected);
  const fields = nulRecords(keptUntracked, 'parseUncommitted');
  const pairs = new Map();
  for (let at = 0; at < fields.length; at += 3) {
    const [base, working, path] = fields.slice(at, at + 3);
    if (!FULL_HASH.test(base) || !FULL_HASH.test(working ?? '') || !path) throw malformed('parseUncommitted', expected);
    const deleted = listed.find((change) => change.status === 'D' && change.path === path);
    if (deleted === undefined || !untracked.includes(path)) {
      throw malformed('parseUncommitted', `a kept untracked file both deleted from the base and untracked, got ${JSON.stringify(path)}`);
    }
    if (deleted.oldBlob !== base) throw malformed('parseUncommitted', `the deleted file's blob as the base blob of ${JSON.stringify(path)}`);
    pairs.set(path, { working });
  }
  return pairs;
}

/** Counts the records in an uncommitted reply's `status` output, as GitCore counts a worktree's uncommitted paths. */
export function statusCount({ status }) {
  return nulRecords(status, 'statusCount').length;
}

/** Reads a diff request's `working` output: the working file's size and LFS pointer, or null when it is absent or not a regular file. */
export function parseWorking({ working }) {
  if (working === '') return null;
  const newline = working.indexOf('\n');
  const size = newline === -1 ? working : working.slice(0, newline);
  if (newline === -1 || !/^\d+$/.test(size)) {
    throw malformed('parseWorking', `the file's size in bytes on the first line, got ${JSON.stringify(size)}`);
  }
  const content = working.slice(newline + 1);
  if (Number(size) > SMALL_BLOB_LIMIT && content !== '') {
    throw malformed('parseWorking', `no content after a size over ${SMALL_BLOB_LIMIT} bytes`);
  }
  return { size: Number(size), lfs: lfsPointer(content) };
}

// the changes of `--raw` entries joined with `--numstat` counts, and the changes no numstat entry counts
function readChanges(output, parser) {
  const tokens = nulRecords(output, parser);
  const changes = [];
  let at = 0;
  while (at < tokens.length && tokens[at].startsWith(':')) {
    const entry = RAW_ENTRY.exec(tokens[at]);
    if (!entry) {
      throw malformed(parser, `a raw entry ":<mode> <mode> <blob> <blob> <status>", got ${JSON.stringify(tokens[at])}`);
    }
    const [, oldMode, newMode, oldBlob, newBlob, status, score] = entry;
    if (!STATUSES.has(status)) throw malformed(parser, `a status of A, M, D, R, C or T, got ${JSON.stringify(status)}`);
    const paired = status === 'R' || status === 'C';
    if (paired && score === '') throw malformed(parser, `a similarity score after ${status}`);
    const paths = tokens.slice(at + 1, at + (paired ? 3 : 2));
    if (paths.length !== (paired ? 2 : 1)) throw malformed(parser, `the paths of the raw entry ${JSON.stringify(tokens[at])}`);
    changes.push({
      status,
      path: paths.at(-1),
      oldPath: paired ? paths[0] : null,
      similarity: paired ? Number(score) : null,
      oldMode,
      newMode,
      oldBlob,
      newBlob,
      added: null,
      deleted: null,
    });
    at += 1 + paths.length;
  }

  const counts = new Map();
  while (at < tokens.length) {
    const entry = NUMSTAT_ENTRY.exec(tokens[at]);
    if (!entry) {
      throw malformed(parser, `a numstat entry "<added>\\t<deleted>\\t<path>", got ${JSON.stringify(tokens[at])}`);
    }
    const [, added, deleted, path] = entry;
    // a rename or copy leaves the path empty and follows it with the old and new paths
    const key = path === '' ? tokens[at + 2] : path;
    if (key === undefined) throw malformed(parser, 'the old and new paths after a numstat entry with an empty path');
    counts.set(key, { added: lineCount(added), deleted: lineCount(deleted) });
    at += path === '' ? 3 : 1;
  }
  const counted = [];
  const uncounted = [];
  for (const change of changes) {
    const count = counts.get(change.path);
    if (count) counted.push(Object.assign(change, count));
    else uncounted.push(change);
    counts.delete(change.path);
  }
  const [unmatched] = counts.keys();
  if (unmatched !== undefined) throw malformed(parser, `a raw entry for ${JSON.stringify(unmatched)}`);
  return { changes: counted, uncounted };
}

/** Reads each object's type and size by id, marking small blobs that are Git LFS pointers; missing objects are left out. */
export function parseBlobs({ check, small }) {
  const blobs = new Map();
  const withContent = [];
  for (const line of lineRecords(check, 'parseBlobs')) {
    const fields = line.split(' ');
    if (fields.length === 2 && fields[1] === 'missing') continue;
    if (fields.length !== 3 || !/^\d+$/.test(fields[2])) {
      throw malformed('parseBlobs', `"<id> <type> <size>" or "<id> missing", got ${JSON.stringify(line)}`);
    }
    const blob = { id: fields[0], type: fields[1], size: Number(fields[2]), lfs: null };
    blobs.set(blob.id, blob);
    if (blob.type === 'blob' && blob.size <= SMALL_BLOB_LIMIT) withContent.push(blob);
  }

  // contents are UTF-8 decoded with invalid bytes replaced, so each one ends at the next header rather than after its size in bytes
  const header = (blob) => `${blob.id} blob ${blob.size}\n`;
  let at = 0;
  withContent.forEach((blob, index) => {
    if (!small.startsWith(header(blob), at)) throw malformed('parseBlobs', `the contents of ${blob.id} at offset ${at}`);
    const start = at + header(blob).length;
    const next = withContent[index + 1];
    const end = next ? small.indexOf(`\n${header(next)}`, start) : small.length - 1;
    if (end < start || small[end] !== '\n') throw malformed('parseBlobs', `the contents of ${blob.id} to end with a newline`);
    blob.lfs = lfsPointer(small.slice(start, end));
    at = end + 1;
  });
  if (at !== small.length) throw malformed('parseBlobs', `no contents after offset ${at}`);
  return blobs;
}

function lfsPointer(text) {
  if (!text.startsWith(LFS_VERSION)) return null;
  const oid = /^oid sha256:([0-9a-f]{64})$/m.exec(text);
  const size = /^size (\d+)$/m.exec(text);
  return oid && size ? { oid: oid[1], size: Number(size[1]) } : null;
}

function lineCount(text) {
  return text === '-' ? null : Number(text);
}

function nulRecords(text, parser) {
  if (text === '') return [];
  const fields = text.split('\0');
  if (fields.pop() !== '') throw malformed(parser, 'output ending in a NUL');
  return fields;
}

function lineRecords(text, parser) {
  if (text === '') return [];
  const lines = text.split('\n');
  if (lines.pop() !== '') throw malformed(parser, 'output ending in a newline');
  return lines;
}

function hashList(text) {
  return text === '' ? [] : text.split(' ');
}

function unixTime(text, parser) {
  if (!/^\d+$/.test(text)) throw malformed(parser, `a Unix time in seconds, got ${JSON.stringify(text)}`);
  return Number(text);
}

function malformed(parser, expected) {
  return new Error(`${parser}: expected ${expected}`);
}
