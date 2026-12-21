/** The notes agents keep with commits: reading the store's replies, and turning kept sets into notes that `notes.js` places. */

import { fill } from './words.js';

/** @typedef {{ commit: string, notes: number, images: number, unreadable: number }} Mark */
/** @typedef {{ name: string, type: 'image/png' | 'image/jpeg', size: number }} ImageRef */
/** @typedef {{ kept: true, commit: string, file?: string, lines?: { side: 'old' | 'new', start: number, end: number }, text: string,
               image: ImageRef | null, set: string, index: number }} KeptNote */
/** @typedef {{ kind: 'set', id: string, time: number, title: string | null, notes: KeptNote[] }
             | { kind: 'unreadable', id: string, error: string }} KeptSet */

const FULL_HASH = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const UUID = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/;
const EXTENSIONS = { 'image/png': 'png', 'image/jpeg': 'jpg' };

/** Reads the `versionNoteMarks` reply into a map from commit to its mark; throws naming the field at fault. */
export function parseMarks(data) {
  const marks = data?.marks;
  if (!Array.isArray(marks)) throw malformed('parseMarks', 'marks to be an array');
  const byCommit = new Map();
  marks.forEach((mark, index) => {
    const field = `marks[${index}]`;
    if (typeof mark !== 'object' || mark === null) throw malformed('parseMarks', `${field} to be an object`);
    if (!FULL_HASH.test(mark.commit)) throw malformed('parseMarks', `${field}.commit to be a full hash, got ${JSON.stringify(mark.commit)}`);
    if (byCommit.has(mark.commit)) throw malformed('parseMarks', `${field}.commit to be marked once, got ${mark.commit} again`);
    for (const count of ['notes', 'images', 'unreadable']) {
      if (!isCount(mark[count])) throw malformed('parseMarks', `${field}.${count} to be a whole number from 0, got ${JSON.stringify(mark[count])}`);
    }
    byCommit.set(mark.commit, { commit: mark.commit, notes: mark.notes, images: mark.images, unreadable: mark.unreadable });
  });
  return byCommit;
}

/** Reads the `versionNotes` reply of `commit` into kept sets in reply order, each note carrying the commit, its set's id and its index. */
export function parseSets(data, commit) {
  if (!FULL_HASH.test(commit)) throw malformed('parseSets', `the commit to be a full hash, got ${JSON.stringify(commit)}`);
  const sets = data?.sets;
  if (!Array.isArray(sets)) throw malformed('parseSets', 'sets to be an array');
  return sets.map((set, index) => parseSet(set, `sets[${index}]`, commit));
}

/** The readable sets' notes in order, as `notesOn`, `notesByPane` and `placeNotes` take them. */
export function keptNotes(sets) {
  return sets.flatMap((set) => (set.kind === 'set' ? set.notes : []));
}

/** Groups `notesByPane`'s details entries of kept notes by set, in set order: readable sets with entries, and every unreadable set. */
export function detailsGroups(sets, entries) {
  return sets.flatMap((set) => {
    if (set.kind === 'unreadable') return [{ set, notes: [] }];
    const notes = entries.filter(({ note }) => note.kept === true && note.set === set.id);
    return notes.length === 0 ? [] : [{ set, notes }];
  });
}

/** The page's cache key for a note's image, `<commit>/<set>/<name>`, or null when the note has none. */
export function imageKey(note) {
  return note.image === null ? null : `${note.commit}/${note.set}/${note.image.name}`;
}

/** The timeline marker of a commit's mark: its notes' count, or that its sets are unreadable, with the tooltip; null for neither. */
export function markLabel(mark, words) {
  const texts = words.versionNotes;
  let text = null;
  if (mark.notes === 1) text = texts.markOne;
  else if (mark.notes > 1) text = fill(texts.mark, { count: mark.notes });
  else if (mark.unreadable > 0) text = texts.markUnreadable;
  return text === null ? null : { text, title: texts.markTitle };
}

/** Reads the `versionNoteImage` reply into a data URL of its type; throws naming the field at fault. */
export function imageURL(data) {
  const type = data?.type;
  if (!Object.hasOwn(EXTENSIONS, type)) throw malformed('imageURL', `type to be image/png or image/jpeg, got ${JSON.stringify(type)}`);
  if (typeof data.content !== 'string') throw malformed('imageURL', `content to be base64, got ${JSON.stringify(data.content)}`);
  return `data:${type};base64,${data.content}`;
}

function parseSet(set, field, commit) {
  if (typeof set !== 'object' || set === null) throw malformed('parseSets', `${field} to be an object`);
  if (typeof set.id !== 'string' || !UUID.test(set.id)) throw malformed('parseSets', `${field}.id to be a UUID, got ${JSON.stringify(set.id)}`);
  if ('error' in set) {
    if (typeof set.error !== 'string') throw malformed('parseSets', `${field}.error to be a message, got ${JSON.stringify(set.error)}`);
    return { kind: 'unreadable', id: set.id, error: set.error };
  }
  if (!isCount(set.time)) throw malformed('parseSets', `${field}.time to be a whole number of seconds, got ${JSON.stringify(set.time)}`);
  const title = set.title ?? null;
  if (title !== null && typeof title !== 'string') throw malformed('parseSets', `${field}.title to be a string, got ${JSON.stringify(title)}`);
  if (!Array.isArray(set.notes) || set.notes.length === 0) throw malformed('parseSets', `${field}.notes to be an array of 1 or more notes`);
  const notes = set.notes.map((note, index) => parseNote(note, `${field}.notes[${index}]`, { commit, set: set.id, index }));
  return { kind: 'set', id: set.id, time: set.time, title, notes };
}

function parseNote(note, field, { commit, set, index }) {
  if (typeof note !== 'object' || note === null) throw malformed('parseSets', `${field} to be an object`);
  if (typeof note.text !== 'string') throw malformed('parseSets', `${field}.text to be a string, got ${JSON.stringify(note.text)}`);
  const parsed = { kept: true, commit, text: note.text, image: null, set, index };
  if (note.file != null) {
    if (typeof note.file !== 'string' || note.file === '') throw malformed('parseSets', `${field}.file to be a path, got ${JSON.stringify(note.file)}`);
    parsed.file = note.file;
  }
  if (note.lines != null) {
    if (parsed.file === undefined) throw malformed('parseSets', `${field}.lines to come with a file`);
    parsed.lines = parseLines(note.lines, `${field}.lines`);
  }
  if (note.image != null) parsed.image = parseImage(note.image, `${field}.image`, `${set}-${index + 1}`);
  return parsed;
}

function parseLines(lines, field) {
  if (typeof lines !== 'object') throw malformed('parseSets', `${field} to be an object`);
  const { side, start, end } = lines;
  if (side !== 'old' && side !== 'new') throw malformed('parseSets', `${field}.side to be old or new, got ${JSON.stringify(side)}`);
  if (!Number.isInteger(start) || !Number.isInteger(end) || start < 1 || end < start) {
    throw malformed('parseSets', `${field} to be lines from 1 with an end from the start, got ${JSON.stringify({ start, end })}`);
  }
  return { side, start, end };
}

function parseImage(image, field, stem) {
  if (typeof image !== 'object') throw malformed('parseSets', `${field} to be an object`);
  const { name, type, size } = image;
  const extension = EXTENSIONS[type];
  if (extension === undefined) throw malformed('parseSets', `${field}.type to be image/png or image/jpeg, got ${JSON.stringify(type)}`);
  if (name !== `${stem}.${extension}`) throw malformed('parseSets', `${field}.name to be ${stem}.${extension}, got ${JSON.stringify(name)}`);
  if (!isCount(size)) throw malformed('parseSets', `${field}.size to be a whole number from 0, got ${JSON.stringify(size)}`);
  return { name, type, size };
}

function isCount(value) {
  return Number.isInteger(value) && value >= 0;
}

function malformed(parser, expected) {
  return new Error(`${parser}: expected ${expected}`);
}
