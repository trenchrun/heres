import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { notesByPane, notesOn, placeNotes } from '../js/notes.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { detailsGroups, imageKey, imageURL, keptNotes, markLabel, parseMarks, parseSets } from '../js/version-notes.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded, recordedDiff } from './helpers.js';

const app = loadFixtures('app');
const { commits } = parseLog(recorded(app, 'log', { scope: 'all' }));
const commit = (subject) => commits.find((candidate) => candidate.subject === subject);
const reminder = commit('Friendlier renewal reminder');
const german = commit('Add German translations');
const onReminder = { kind: 'commit', hash: reminder.hash, parent: reminder.parents[0], firstParent: reminder.parents[0] };
const reminderChanges = parseChanges(recorded(app, 'changes', { hash: reminder.hash, parent: reminder.parents[0] }));
const reminderSets = parseSets(recorded(app, 'versionNotes', { commit: reminder.hash }), reminder.hash);
const germanSets = parseSets(recorded(app, 'versionNotes', { commit: german.hash }), german.hash);
const setID = '5E0C1A2B-3D4F-4A6B-8C9D-0E1F2A3B4C5D';
const otherID = '0E3B5D4A-1C2F-4E6B-9A8D-7F1E2D3C4B5A';
const hash = 'a'.repeat(40);

const set = (overrides = {}) => ({ id: setID, time: 100, notes: [{ text: 'A note.' }], ...overrides });
const setsReply = (...sets) => ({ sets });
const withImage = (name, type, size = 1) => set({ notes: [{ text: 'x', image: { name, type, size } }] });
const texts = (entries) => entries.map((entry) => (entry.note ?? entry).text);

test('parseMarks reads the recorded marks by commit', () => {
  const marks = parseMarks(recorded(app, 'versionNoteMarks'));

  assert.deepEqual([...marks.keys()].sort(), [reminder.hash, german.hash].sort());
  assert.deepEqual(marks.get(reminder.hash), { commit: reminder.hash, notes: 3, images: 1, unreadable: 1 });
  assert.deepEqual(marks.get(german.hash), { commit: german.hash, notes: 1, images: 1, unreadable: 0 });
});

test('parseMarks reads no marks as an empty map', () => {
  assert.deepEqual(parseMarks({ marks: [] }), new Map());
});

for (const [name, data, expected] of [
  ['no marks array', {}, /parseMarks: expected marks to be an array/],
  ['a short hash', { marks: [{ commit: 'abc1234', notes: 1, images: 0, unreadable: 0 }] }, /marks\[0\]\.commit to be a full hash/],
  ['a negative count', { marks: [{ commit: hash, notes: -1, images: 0, unreadable: 0 }] }, /marks\[0\]\.notes to be a whole number from 0/],
  ['a fractional count', { marks: [{ commit: hash, notes: 1, images: 0.5, unreadable: 0 }] }, /marks\[0\]\.images to be a whole number from 0/],
  ['a missing count', { marks: [{ commit: hash, notes: 1, images: 0 }] }, /marks\[0\]\.unreadable to be a whole number from 0/],
  ['a commit marked twice', { marks: [0, 1].map(() => ({ commit: hash, notes: 1, images: 0, unreadable: 0 })) }, /marks\[1\]\.commit to be marked once/],
]) {
  test(`parseMarks rejects ${name}, naming the field`, () => {
    assert.throws(() => parseMarks(data), expected);
  });
}

test('parseSets reads a recorded set with its title, its notes in order and its unreadable set after it', () => {
  assert.deepEqual(reminderSets.map(({ kind, id }) => [kind, id]), [['set', setID], ['unreadable', '2C3D4E5F-6A7B-4C8D-9E0F-1A2B3C4D5E6F']]);
  const [kept, unreadable] = reminderSets;
  assert.equal(kept.title, 'Renewal reminder');
  assert.equal(kept.time, recorded(app, 'versionNotes', { commit: reminder.hash }).sets[0].time);
  assert.match(unreadable.error, /Invalid version: 2 isn't one this version of Heres reads\.$/);
  assert.deepEqual(kept.notes.map(({ kept: isKept, commit: on, set: setOf, index }) => [isKept, on, setOf, index]), [0, 1, 2].map((index) => [
    true, reminder.hash, setID, index,
  ]));
});

test('parseSets gives a note its file, lines and image only when the reply has them', () => {
  const [screen, email, checks] = reminderSets[0].notes;

  assert.deepEqual(screen.image, { name: `${setID}-1.png`, type: 'image/png', size: screen.image.size });
  assert.ok(screen.image.size > 0);
  assert.equal(screen.file, undefined);
  assert.deepEqual([email.file, email.lines, email.image], ['server/reminders.py', { side: 'new', start: 9, end: 9 }, null]);
  assert.match(email.text, /^An example reminder email.*\n\n```\nSubject: Good news/s);
  assert.deepEqual([checks.file, checks.lines, checks.image, checks.text], [undefined, undefined, null, 'Checks: the 12 reminder tests pass.']);
});

test('parseSets reads a set without a title as a null title', () => {
  assert.deepEqual(germanSets.map(({ kind, title, notes }) => [kind, title, texts(notes)]), [['set', null, ['The renewal screen in German.']]]);
});

test('parseSets reads a JPEG image', () => {
  const [parsed] = parseSets(setsReply(withImage(`${setID}-1.jpg`, 'image/jpeg', 10)), hash);

  assert.deepEqual(parsed.notes[0].image, { name: `${setID}-1.jpg`, type: 'image/jpeg', size: 10 });
});

for (const [name, sets, expected] of [
  ['no sets array', null, /parseSets: expected sets to be an array/],
  ['an id that isn\'t a UUID', [set({ id: 'set-1' })], /sets\[0\]\.id to be a UUID/],
  ['a negative time', [set({ time: -1 })], /sets\[0\]\.time to be a whole number of seconds/],
  ['a title that isn\'t a string', [set({ title: 3 })], /sets\[0\]\.title to be a string/],
  ['no notes', [set({ notes: [] })], /sets\[0\]\.notes to be an array of 1 or more notes/],
  ['a note without text', [set({ notes: [{ file: 'a.txt' }] })], /sets\[0\]\.notes\[0\]\.text to be a string/],
  ['lines without a file', [set({ notes: [{ text: 'x', lines: { side: 'new', start: 1, end: 1 } }] })], /sets\[0\]\.notes\[0\]\.lines to come with a file/],
  ['lines on no side', [set({ notes: [{ text: 'x', file: 'a', lines: { side: 'both', start: 1, end: 1 } }] })], /notes\[0\]\.lines\.side to be old or new/],
  ['lines ending before they start', [set({ notes: [{ text: 'x', file: 'a', lines: { side: 'old', start: 3, end: 2 } }] })], /notes\[0\]\.lines to be/],
  ['an unknown image type', [withImage(`${setID}-1.png`, 'image/gif')], /image\.type to be image\/png or image\/jpeg/],
  ['an image named for another note', [withImage(`${setID}-2.png`, 'image/png')], /image\.name to be/],
  ['an image named for another set', [withImage(`${otherID}-1.png`, 'image/png')], /image\.name to be/],
  ['an image whose type isn\'t its name\'s', [withImage(`${setID}-1.png`, 'image/jpeg')], /image\.name to be/],
  ['a negative image size', [withImage(`${setID}-1.png`, 'image/png', -1)], /image\.size to be a whole number from 0/],
  ['an unreadable set without a message', [{ id: setID, error: 3 }], /sets\[0\]\.error to be a message/],
]) {
  test(`parseSets rejects ${name}, naming the field`, () => {
    assert.throws(() => parseSets(sets === null ? {} : setsReply(...sets), hash), expected);
  });
}

test('parseSets rejects a commit that isn\'t a full hash', () => {
  assert.throws(() => parseSets(setsReply(set()), 'abc1234'), /parseSets: expected the commit to be a full hash/);
});

test('keptNotes lists the readable sets\' notes in set order, skipping unreadable sets', () => {
  const sets = parseSets(setsReply(set({ id: otherID, notes: [{ text: 'First.' }, { text: 'Second.' }] }), { id: setID, error: 'bad' }, set()), hash);

  assert.deepEqual(texts(keptNotes(sets)), ['First.', 'Second.', 'A note.']);
});

test('kept notes are on their commit against its first parent only', () => {
  const notes = keptNotes(reminderSets);

  assert.equal(notesOn(notes, onReminder).length, 3);
  assert.deepEqual(notesOn(notes, { ...onReminder, parent: german.hash }), []);
  assert.deepEqual(notesOn(notes, { kind: 'commit', hash: german.hash, parent: german.parents[0], firstParent: german.parents[0] }), []);
});

test('notesByPane puts file-less kept notes in the details and a note on a listed file in its file', () => {
  const { details, byFile } = notesByPane(notesOn(keptNotes(reminderSets), onReminder), reminderChanges);

  assert.deepEqual(details.map(({ note, unchanged }) => [note.text, unchanged]), [
    ['The reminder now leads with the good news and asks before renewing.', false], ['Checks: the 12 reminder tests pass.', false],
  ]);
  assert.deepEqual([...byFile.keys()], ['server/reminders.py']);
});

test('placeNotes puts a kept note with lines under its row, and one without lines at the top of its file', () => {
  const sets = parseSets(setsReply(set({ notes: [
    { text: 'On the file.', file: 'server/reminders.py' },
    { text: 'On the subject.', file: 'server/reminders.py', lines: { side: 'new', start: 9, end: 9 } },
  ] })), reminder.hash);
  const patch = parsePatch(recordedDiff(app, 'Friendlier renewal reminder', 'server/reminders.py').diff)[0];
  const { byFile } = notesByPane(notesOn(keptNotes(sets), onReminder), reminderChanges);

  const { top, under } = placeNotes(patch, byFile.get('server/reminders.py'), true);

  assert.deepEqual(top.map(({ note, inDiff }) => [note.text, inDiff]), [['On the file.', true]]);
  const rows = [...under].map(([key, entries]) => {
    const [hunk, index] = key.split(':').map(Number);
    return [patch.hunks[hunk].lines[index].text, texts(entries)];
  });
  assert.deepEqual(rows, [['SUBJECT = "Good news: you can renew your pet\'s cover"', ['On the subject.']]]);
});

test('notesByPane puts a kept note on a file the commit doesn\'t change in the details as unchanged', () => {
  const sets = parseSets(setsReply(set({ notes: [{ text: 'On the readme.', file: 'README.md' }] })), reminder.hash);

  const { details } = notesByPane(notesOn(keptNotes(sets), onReminder), reminderChanges);

  assert.deepEqual(details.map(({ note, unchanged }) => [note.text, unchanged]), [['On the readme.', true]]);
});

test('detailsGroups groups the details entries by set in set order, with the unreadable set and without entries', () => {
  const { details } = notesByPane(notesOn(keptNotes(reminderSets), onReminder), reminderChanges);

  const groups = detailsGroups(reminderSets, details);

  assert.deepEqual(groups.map(({ set: group, notes }) => [group.kind, group.id, notes.map(({ note }) => note.index)]), [
    ['set', setID, [0, 2]], ['unreadable', '2C3D4E5F-6A7B-4C8D-9E0F-1A2B3C4D5E6F', []],
  ]);
});

test('detailsGroups drops a readable set without details entries and keeps entries in their order', () => {
  const sets = parseSets(setsReply(
    set({ id: otherID, time: 1, notes: [{ text: 'On the file.', file: 'server/reminders.py' }] }),
    set({ time: 2, notes: [{ text: 'Second.', file: 'README.md' }, { text: 'First.' }] }),
  ), reminder.hash);
  const { details } = notesByPane(notesOn(keptNotes(sets), onReminder), reminderChanges);

  const groups = detailsGroups(sets, details);

  assert.deepEqual(groups.map(({ set: group, notes }) => [group.id, notes.map(({ note, unchanged }) => [note.text, unchanged])]), [
    [setID, [['Second.', true], ['First.', false]]],
  ]);
});

test('detailsGroups leaves out walk-through notes among the entries', () => {
  const walkThrough = { note: { number: 1, commit: reminder.hash, text: 'A walk-through note.' }, unchanged: false };
  const { details } = notesByPane(notesOn(keptNotes(reminderSets), onReminder), reminderChanges);

  assert.deepEqual(detailsGroups(reminderSets, [walkThrough, ...details])[0].notes, details);
});

test('imageKey names a note\'s image by commit, set and name, and is null without an image', () => {
  const [screen, email] = reminderSets[0].notes;

  assert.equal(imageKey(screen), `${reminder.hash}/${setID}/${setID}-1.png`);
  assert.equal(imageKey(email), null);
});

const mark = (notes, unreadable) => ({ commit: hash, notes, images: 0, unreadable });

for (const [vocabulary, title] of [
  ['gitTerms', 'Notes your agent kept with this commit'],
  ['plainWords', 'Notes your agent kept with this version'],
]) {
  for (const [notes, unreadable, text] of [
    [1, 0, '1 note'],
    [1, 2, '1 note'],
    [3, 0, '3 notes'],
    [3, 1, '3 notes'],
    [0, 1, 'Unreadable notes'],
  ]) {
    test(`markLabel words ${notes} notes and ${unreadable} unreadable sets as "${text}" in ${vocabulary}`, () => {
      assert.deepEqual(markLabel(mark(notes, unreadable), WORDS[vocabulary]), { text, title });
    });
  }

  test(`markLabel is null without notes or unreadable sets in ${vocabulary}`, () => {
    assert.equal(markLabel(mark(0, 0), WORDS[vocabulary]), null);
  });
}

test('imageURL turns the recorded image reply into a data URL of its type', () => {
  const [screen] = reminderSets[0].notes;
  const reply = recorded(app, 'versionNoteImage', { commit: reminder.hash, set: setID, name: screen.image.name });

  assert.equal(imageURL(reply), `data:image/png;base64,${reply.content}`);
});

for (const [name, data, expected] of [
  ['another type', { type: 'image/gif', content: 'R0lG' }, /imageURL: expected type to be image\/png or image\/jpeg, got "image\/gif"/],
  ['no content', { type: 'image/jpeg' }, /imageURL: expected content to be base64, got undefined/],
]) {
  test(`imageURL rejects ${name}, naming the field`, () => {
    assert.throws(() => imageURL(data), expected);
  });
}
