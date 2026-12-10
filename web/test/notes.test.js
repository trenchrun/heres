import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { isShowing, keepsRange, noteLabel, notesByPane, notesOn, placeNotes, reportedNote } from '../js/notes.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { loadFixtures, recorded, recordedDiff } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const scripted = loadFixtures();
const notes = loadFixtures('scripted-notes').notes.map((note, index) => ({ ...note, number: index + 1 }));
const note = (number) => notes[number - 1];
const numbers = (list) => list.map((entry) => entry.number ?? entry.note.number);

const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const commit = (subject) => commits.find((candidate) => candidate.subject === subject);
const edit = commit('Edit main');
const rangeBase = commit('Rename util').hash;
const rangeHead = commit('Empty commit').hash;
const onEdit = { kind: 'commit', hash: edit.hash, parent: edit.parents[0], firstParent: edit.parents[0] };
const commitRange = { kind: 'range', base: rangeBase, head: rangeHead };
const workingTreeRange = { kind: 'range', base: rangeBase, head: null };
const uncommitted = { kind: 'uncommitted' };
const mainFile = { path: 'src/app/main.txt', oldPath: null };

const mainPatch = parsePatch(recordedDiff(scripted, 'Edit main', 'src/app/main.txt').diff)[0];
const editNotes = notesByPane(notesOn(notes, onEdit), parseChanges(recorded(scripted, 'changes', { hash: edit.hash, parent: edit.parents[0] })));
const placed = placeNotes(mainPatch, editNotes.byFile.get('src/app/main.txt'), true);
const underRows = Object.fromEntries(
  [...placed.under].map(([key, entries]) => {
    const [hunk, index] = key.split(':').map(Number);
    const line = mainPatch.hunks[hunk].lines[index];
    return [`${line.kind}${line.text}`, entries.map((entry) => [entry.note.number, entry.side])];
  }),
);

test('notesOn lists notes 1 to 7 for "Edit main" against its first parent', () => {
  assert.deepEqual(numbers(notesOn(notes, onEdit)), [1, 2, 3, 4, 5, 6, 7]);
});

test('notesOn lists no notes for "Edit main" against a parent other than its first', () => {
  assert.deepEqual(notesOn(notes, { ...onEdit, parent: rangeBase }), []);
});

test('notesOn lists note 8 in its commit range only, not on the range\'s head commit', () => {
  const onHead = { kind: 'commit', hash: rangeHead, parent: commit('Empty commit').parents[0], firstParent: commit('Empty commit').parents[0] };

  assert.deepEqual([commitRange, onHead, workingTreeRange].map((shown) => numbers(notesOn(notes, shown))), [[8], [], [12]]);
});

test('notesOn lists note 12 in its working-tree range only, not in the Uncommitted mode', () => {
  assert.deepEqual([workingTreeRange, uncommitted].map((shown) => numbers(notesOn(notes, shown)).includes(12)), [true, false]);
});

test('notesOn lists note 13 in the Uncommitted mode only', () => {
  assert.deepEqual(numbers(notesOn(notes, uncommitted)), [13]);
});

test('notesByPane puts "Edit main"\'s commit note and its note on an unchanged file in the details pane', () => {
  assert.deepEqual(editNotes.details, [
    { note: note(1), unchanged: false },
    { note: note(7), unchanged: true },
  ]);
});

test('notesByPane lists "Edit main"\'s notes on src/app/main.txt under that file', () => {
  assert.deepEqual([...editNotes.byFile].map(([path, list]) => [path, numbers(list)]), [['src/app/main.txt', [2, 3, 4, 5, 6]]]);
});

test('notesByPane, while the changes load, puts only the notes without a file in the details pane, none marked unchanged', () => {
  assert.deepEqual(notesByPane(notesOn(notes, onEdit), null), { details: [{ note: note(1), unchanged: false }], byFile: new Map() });
});

test('notesByPane matches a note on a renamed file\'s old path to the change, keyed by its new path', () => {
  const rename = commit('Rename util');
  const changes = parseChanges(recorded(scripted, 'changes', { hash: rename.hash, parent: rename.parents[0] }));
  const onOldPath = { number: 1, commit: rename.hash, file: 'src/util.txt', text: 'Renamed.' };

  assert.deepEqual([...notesByPane([onOldPath], changes).byFile], [['src/helpers.txt', [onOldPath]]]);
});

test('placeNotes stacks notes 2 and 3 under the added line 3, in the set\'s order', () => {
  assert.deepEqual(underRows['+let total = a + c'], [
    [2, 'new'],
    [3, 'new'],
  ]);
});

test('placeNotes puts note 4 under the removed line 3, on the old side', () => {
  assert.deepEqual(underRows['-let total = a + b'], [[4, 'old']]);
});

test('placeNotes puts note 5 on lines 5 to 9 under line 6, the last of them the diff shows', () => {
  assert.deepEqual(underRows[' line 6'], [[5, 'new']]);
});

test('placeNotes puts note 6, whose lines fall between the hunks, at the top as not in the diff', () => {
  assert.deepEqual(placed.top, [{ note: note(6), inDiff: false }]);
});

test('placeNotes puts every note at the top, in the diff, when the diff shows no rows', () => {
  const { top, under } = placeNotes(mainPatch, [note(2), note(6), note(5)], false);

  assert.deepEqual({ top: top.map((entry) => [entry.note.number, entry.inDiff]), under: under.size }, { top: [[2, true], [6, true], [5, true]], under: 0 });
});

test('placeNotes puts a note on a file without lines at the top, in the diff', () => {
  const onFile = { number: 1, commit: edit.hash, file: 'src/app/main.txt', text: 'The file.' };

  assert.deepEqual(placeNotes(mainPatch, [onFile], true).top, [{ note: onFile, inDiff: true }]);
});

test('noteLabel names a single new line', () => {
  assert.equal(noteLabel(note(2), { placement: 'under', kind: 'commit', inDiff: true }, git), 'Line 3');
});

test('noteLabel names a range of new lines with an en dash', () => {
  assert.equal(noteLabel(note(5), { placement: 'under', kind: 'commit', inDiff: true }, git), 'Lines 5–9');
});

test('noteLabel names an old line', () => {
  assert.equal(noteLabel(note(4), { placement: 'under', kind: 'commit', inDiff: true }, git), 'Old line 3');
});

test('noteLabel marks lines at the top that the diff doesn\'t show', () => {
  assert.equal(noteLabel(note(6), { placement: 'top', kind: 'commit', inDiff: false }, git), 'Lines 9–10, not in the diff');
});

test('noteLabel names a note on a file without lines', () => {
  assert.equal(noteLabel(note(9), { placement: 'top', kind: 'commit', inDiff: true }, git), 'File');
});

test('noteLabel names a note without a file in the details pane by what it is on', () => {
  assert.equal(noteLabel(note(1), { placement: 'details', kind: 'commit', inDiff: true }, git), 'On this commit');
});

test('noteLabel names places and lines outside the diff in plain words', () => {
  const plain = WORDS.plainWords;
  const onUnchanged = { number: 1, uncommitted: true, file: 'README.md', text: 'Unchanged.' };

  assert.deepEqual(
    [
      noteLabel(note(1), { placement: 'details', kind: 'commit', inDiff: true }, plain),
      noteLabel(onUnchanged, { placement: 'details', kind: 'uncommitted', inDiff: true }, plain),
      noteLabel(note(6), { placement: 'top', kind: 'commit', inDiff: false }, plain),
    ],
    ['On this version', 'README.md, which has no unsaved changes', 'Lines 9–10, not in what changed'],
  );
});

test('noteLabel names a range\'s note on a file it doesn\'t change, followed by its lines', () => {
  const onUnchanged = { number: 1, commit: rangeHead, base: rangeBase, file: 'README.md', lines: { side: 'old', start: 5, end: 9 }, text: 'Unchanged.' };

  assert.equal(
    noteLabel(onUnchanged, { placement: 'details', kind: 'range', inDiff: true }, git),
    "README.md, which this range doesn't change · Old lines 5–9",
  );
});

test('isShowing holds for note 2 while "Edit main" shows src/app/main.txt', () => {
  assert.equal(isShowing(note(2), onEdit, mainFile), true);
});

test('isShowing holds for a renamed file\'s note on its old path while the file shows', () => {
  const rename = commit('Rename util');
  const shown = { kind: 'commit', hash: rename.hash, parent: rename.parents[0], firstParent: rename.parents[0] };
  const onOldPath = { number: 1, commit: rename.hash, file: 'src/util.txt', text: 'Renamed.' };

  assert.equal(isShowing(onOldPath, shown, { path: 'src/helpers.txt', oldPath: 'src/util.txt' }), true);
});

test('isShowing holds for note 1, on the commit, whichever file shows', () => {
  assert.deepEqual([isShowing(note(1), onEdit, mainFile), isShowing(note(1), onEdit, null)], [true, true]);
});

test('isShowing fails for note 2 while another file or none shows', () => {
  assert.deepEqual([isShowing(note(2), onEdit, { path: 'README.md', oldPath: null }), isShowing(note(2), onEdit, null)], [false, false]);
});

test('isShowing fails for note 2 on another commit', () => {
  const other = commit('Copy main');
  const shown = { kind: 'commit', hash: other.hash, parent: other.parents[0], firstParent: other.parents[0] };

  assert.equal(isShowing(note(2), shown, mainFile), false);
});

test('reportedNote gives the current note\'s number, the count and its text while it is showing', () => {
  assert.deepEqual(reportedNote(notes, 2, onEdit, mainFile), { number: 2, count: 13, text: note(2).text });
});

test('reportedNote is null while the current note isn\'t showing', () => {
  assert.equal(reportedNote(notes, 2, onEdit, { path: 'README.md', oldPath: null }), null);
});

test('reportedNote is null without a current note', () => {
  assert.equal(reportedNote(notes, null, onEdit, mainFile), null);
});

test('keepsRange holds for note 9 while the commit range is open and its log has loaded "Copy main"', () => {
  const copy = commit('Copy main').hash;

  assert.equal(keepsRange(note(9), { range: commitRange, isLoaded: (hash) => hash === copy }), true);
});

test('keepsRange fails without an open range', () => {
  assert.equal(keepsRange(note(9), { range: null, isLoaded: () => true }), false);
});

test('keepsRange fails for a note with a base', () => {
  assert.equal(keepsRange(note(8), { range: commitRange, isLoaded: () => true }), false);
});

test('keepsRange fails for a commit the range\'s log hasn\'t loaded', () => {
  assert.equal(keepsRange(note(2), { range: commitRange, isLoaded: () => false }), false);
});
