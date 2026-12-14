import { test } from 'node:test';
import assert from 'node:assert/strict';
import { archiveName, cardActions, fileActions, getBackNotice, offersFileActions, saveNotice, undoNotice, versionLabel } from '../js/version-actions.js';
import { formatDate } from '../js/format.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;
const hash = '1f2e3d4c5b6a79881f2e3d4c5b6a79881f2e3d4c';
const now = Date.UTC(2026, 11, 13, 15, 0);
const time = now / 1000 - 3600;
const bytes = (text) => new TextEncoder().encode(text).length;
const tools = (on, history = 'timeline') => ({ mode: 'product', own: false, choices: { history }, on: new Set(on), error: null });
const open = { getBack: { enabled: true, reason: null }, saveCopy: { enabled: true, reason: null } };
const busy = { getBack: { enabled: false, reason: 'A fetch is running.' }, saveCopy: { enabled: false, reason: 'A fetch is running.' } };

test('versionLabel names a commit by its short hash and subject in git terms', () => {
  assert.equal(versionLabel({ hash, subject: 'Fix the header', time }, now, git), `1f2e3d4c “Fix the header” (${formatDate(time, now)})`);
});

test('versionLabel names a version by its summary and date in plain words', () => {
  assert.equal(versionLabel({ hash, subject: 'Fix the header', time }, now, plain), `“Fix the header” from ${formatDate(time, now)}`);
});

test('versionLabel names a commit without a message by the log\'s placeholder', () => {
  assert.deepEqual(
    [versionLabel({ hash, subject: '', time }, now, git), versionLabel({ hash, subject: '', time }, now, plain)],
    [`1f2e3d4c “(no message)” (${formatDate(time, now)})`, `“(no description)” from ${formatDate(time, now)}`],
  );
});

test('versionLabel cuts a long subject to 100 characters with an ellipsis, so the label stays within 200', () => {
  const label = versionLabel({ hash, subject: '✓'.repeat(300), time }, now, git);

  assert.equal(label, `1f2e3d4c “${'✓'.repeat(100)}…” (${formatDate(time, now)})`);
  assert.ok([...label].length <= 200);
});

test('archiveName is the folder\'s name and the first 7 of the hash, as a zip', () => {
  assert.equal(archiveName('site', hash), 'site-1f2e3d4.zip');
});

test('archiveName replaces slashes, colons and NUL with dashes', () => {
  assert.equal(archiveName('a/b:c\0d', hash), 'a-b-c-d-1f2e3d4.zip');
});

test('archiveName trims spaces and leading dots', () => {
  assert.deepEqual([archiveName('  .config  ', hash), archiveName('..hidden', hash), archiveName('. x', hash)], [
    'config-1f2e3d4.zip',
    'hidden-1f2e3d4.zip',
    'x-1f2e3d4.zip',
  ]);
});

test('archiveName falls back to version when nothing is left', () => {
  assert.deepEqual([archiveName('', hash), archiveName(' ... ', hash)], ['version-1f2e3d4.zip', 'version-1f2e3d4.zip']);
});

test('archiveName cuts a long name at a character boundary so the whole name fits 255 UTF-8 bytes', () => {
  const name = archiveName('é'.repeat(200), hash);

  assert.equal(name, `${'é'.repeat(121)}-1f2e3d4.zip`);
  assert.ok(bytes(name) <= 255);
});

test('archiveName keeps a name exactly at the byte limit, and never splits a character of several code points', () => {
  const exact = 'a'.repeat(243);
  const family = '👩‍👩‍👧';

  assert.equal(archiveName(exact, hash), `${exact}-1f2e3d4.zip`);
  const cut = archiveName(`${'a'.repeat(240)}${family}`, hash);
  assert.equal(cut, `${'a'.repeat(240)}-1f2e3d4.zip`);
  assert.ok(bytes(cut) <= 255);
});

test('cardActions shows both buttons on a commit while both tools are active and nothing blocks them', () => {
  assert.deepEqual(cardActions(tools(['getBack', 'saveCopy']), { kind: 'commit' }, open), open);
});

test('cardActions shows no button on the uncommitted changes or a range', () => {
  const none = { getBack: null, saveCopy: null };

  assert.deepEqual(
    [cardActions(tools(['getBack', 'saveCopy']), { kind: 'uncommitted' }, open), cardActions(tools(['getBack', 'saveCopy']), { kind: 'range' }, open)],
    [none, none],
  );
});

test('cardActions shows only the buttons whose tools are active', () => {
  assert.deepEqual(
    [cardActions(tools(['getBack']), { kind: 'commit' }, open), cardActions(tools(['saveCopy']), { kind: 'commit' }, open)],
    [
      { getBack: { enabled: true, reason: null }, saveCopy: null },
      { getBack: null, saveCopy: { enabled: true, reason: null } },
    ],
  );
});

test('cardActions disables the buttons with the gate\'s reason while it blocks them', () => {
  assert.deepEqual(cardActions(tools(['getBack', 'saveCopy']), { kind: 'commit' }, busy), busy);
});

test('getBackNotice says what came back and carries Undo with the reply\'s id', () => {
  const reply = { gotBack: true, stash: null, undo: 'u1' };

  assert.deepEqual(
    [getBackNotice(reply, '1f2e3d4c “Fix”', git), getBackNotice(reply, '“Fix” from Today 14:00', plain)],
    [
      { text: 'Restored files from 1f2e3d4c “Fix”.', failure: false, action: { title: 'Undo', undo: 'u1' } },
      { text: 'Got back “Fix” from Today 14:00.', failure: false, action: { title: 'Undo', undo: 'u1' } },
    ],
  );
});

test('getBackNotice says where the changes were set aside', () => {
  const reply = { gotBack: true, stash: 'stash@{0}', undo: 'u1' };

  assert.deepEqual(
    [getBackNotice(reply, '1f2e3d4c “Fix”', git).text, getBackNotice(reply, '“Fix” from Today 14:00', plain).text],
    [
      'Restored files from 1f2e3d4c “Fix”; uncommitted changes are in stash@{0}.',
      'Got back “Fix” from Today 14:00; changes not saved as a version yet are set aside.',
    ],
  );
});

test('getBackNotice names a file that came back, and says its own changes were set aside', () => {
  const clean = { gotBack: true, stash: null, undo: 'u1' };
  const stashed = { gotBack: true, stash: 'stash@{0}', undo: 'u1' };

  assert.deepEqual(
    [
      getBackNotice(clean, '1f2e3d4c “Fix”', git, 'src/a.js').text,
      getBackNotice(stashed, '1f2e3d4c “Fix”', git, 'src/a.js').text,
      getBackNotice(clean, '“Fix” from Today 14:00', plain, 'notes.md').text,
      getBackNotice(stashed, '“Fix” from Today 14:00', plain, 'notes.md').text,
    ],
    [
      'Restored src/a.js from 1f2e3d4c “Fix”.',
      'Restored src/a.js from 1f2e3d4c “Fix”; its uncommitted changes are in stash@{0}.',
      'Got back notes.md as it was in “Fix” from Today 14:00.',
      'Got back notes.md as it was in “Fix” from Today 14:00; its unsaved changes are set aside.',
    ],
  );
});

test('getBackNotice for a file carries Undo with the reply\'s id', () => {
  assert.deepEqual(getBackNotice({ gotBack: true, stash: null, undo: 'u2' }, 'x', plain, 'a.md').action, { title: 'Undo', undo: 'u2' });
});

test('getBackNotice where versions keep the files says they were kept, and carries Undo with the time of the version before', () => {
  const reply = { gotBack: true, stash: null, undo: 'u1', before: time };

  assert.deepEqual(
    [
      getBackNotice(reply, '1f2e3d4c “Fix”', git),
      getBackNotice(reply, '“Fix” from Today 14:00', plain).text,
      getBackNotice(reply, '1f2e3d4c “Fix”', git, 'src/a.js').text,
      getBackNotice(reply, '“Fix” from Today 14:00', plain, 'notes.md').text,
    ],
    [
      {
        text: 'Restored files from 1f2e3d4c “Fix”; the files before are kept as a Heres version.',
        failure: false,
        action: { title: 'Undo', undo: 'u1', before: time },
      },
      'Got back “Fix” from Today 14:00. Your files as they were are kept as a version.',
      'Restored src/a.js from 1f2e3d4c “Fix”; the files before are kept as a Heres version.',
      'Got back notes.md as it was in “Fix” from Today 14:00. Your files as they were are kept as a version.',
    ],
  );
});

test('getBackNotice without an Undo says the files were already as in the version, and offers no Undo', () => {
  const reply = { gotBack: true, stash: null, undo: null, before: time };

  assert.deepEqual(
    [getBackNotice(reply, '“Fix” from Today 14:00', plain), getBackNotice(reply, '1f2e3d4c “Fix”', git, 'src/a.js').text],
    [{ text: 'Your files were already as in “Fix” from Today 14:00.', failure: false, action: null }, 'src/a.js was already as in 1f2e3d4c “Fix”.'],
  );
});

test('getBackNotice is null when the sheet was cancelled', () => {
  assert.equal(getBackNotice({ gotBack: false }, 'x', git), null);
});

test('undoNotice where versions kept the files says they are back, and a failure names the version holding them', () => {
  const kept = { before: time, now };
  const failed = { error: 'Files changed since Heres got the version back.' };
  const date = formatDate(time, now);

  assert.deepEqual(
    [
      undoNotice({ reply: { stash: null } }, plain, kept),
      undoNotice({ reply: { stash: null } }, git, kept),
      undoNotice(failed, plain, kept),
      undoNotice(failed, git, kept),
    ],
    [
      { text: 'Your files are back as they were.', failure: false },
      { text: 'Undid the restore; the files are back as they were.', failure: false },
      { text: `Files changed since Heres got the version back. Your earlier files are the version from ${date} in the timeline.`, failure: true },
      { text: `Files changed since Heres got the version back. The earlier files are the Heres version from ${date}.`, failure: true },
    ],
  );
});

test('undoNotice says the restore was undone, and whether the changes came back', () => {
  assert.deepEqual(
    [
      undoNotice({ reply: { stash: null } }, git),
      undoNotice({ reply: { stash: { restored: true } } }, git),
      undoNotice({ reply: { stash: null } }, plain),
      undoNotice({ reply: { stash: { restored: true } } }, plain),
    ],
    [
      { text: 'Undid the restore.', failure: false },
      { text: 'Undid the restore and brought back your changes.', failure: false },
      { text: 'Undid getting the version back.', failure: false },
      { text: 'Put everything back as it was.', failure: false },
    ],
  );
});

test('undoNotice reports a stash that couldn\'t apply as a failure naming it and git\'s message', () => {
  const reply = { stash: { restored: false, name: 'stash@{0}', message: 'CONFLICT (content): Merge conflict in a.txt' } };

  assert.deepEqual(
    [undoNotice({ reply }, git), undoNotice({ reply }, plain)],
    [
      { text: 'Undid the restore; your changes are still in stash@{0}: CONFLICT (content): Merge conflict in a.txt', failure: true },
      { text: "Put the files back, but your other changes couldn't come back: CONFLICT (content): Merge conflict in a.txt", failure: true },
    ],
  );
});

test('undoNotice reports a refusal\'s message as a failure', () => {
  const error = 'Files changed since Heres got the version back. Your earlier changes are in stash@{0}.';

  assert.deepEqual(undoNotice({ error }, plain), { text: error, failure: true });
});

test('saveNotice names the saved file and carries Show in Finder with the reply\'s id', () => {
  assert.deepEqual(saveNotice({ saved: 's1', name: 'site-1f2e3d4.zip' }, plain), {
    text: 'Saved site-1f2e3d4.zip.',
    failure: false,
    action: { title: 'Show in Finder', saved: 's1' },
  });
});

test('saveNotice is null when the Save panel was cancelled', () => {
  assert.equal(saveNotice({ saved: null }, git), null);
});

const parent = '9a8b7c6d5e4f30219a8b7c6d5e4f30219a8b7c6d';
const commitPlace = { kind: 'commit', hash, parent, firstParent: parent };
const shown = { place: commitPlace, parent };
const both = tools(['getBack', 'saveCopy']);
const changeOf = (status, fields = {}) => ({ status, path: 'docs/guide.md', oldPath: null, oldMode: '100644', newMode: '100644', ...fields });
const offered = (source, path, name) => ({
  getBack: { source, path, enabled: true, reason: null },
  saveCopy: { source, path, name, enabled: true, reason: null },
});

test('fileActions takes a file the commit adds, changes, renames, copies or retypes from the commit, by its path', () => {
  const statuses = ['A', 'M', 'R', 'C', 'T'];
  const changes = statuses.map((status) => changeOf(status, status === 'R' || status === 'C' ? { oldPath: 'docs/old.md' } : {}));

  assert.deepEqual(
    changes.map((change) => fileActions(change, shown, both, open)),
    statuses.map(() => offered(hash, 'docs/guide.md', 'guide.md')),
  );
});

test('fileActions takes a file the commit deletes from the parent the page compares with', () => {
  const deleted = changeOf('D', { path: 'images/sketch.jpg', newMode: '000000' });

  assert.deepEqual(fileActions(deleted, shown, both, open), offered(parent, 'images/sketch.jpg', 'sketch.jpg'));
});

test('fileActions offers both actions for regular and executable files, and only Get back for a symbolic link', () => {
  assert.deepEqual(
    [
      fileActions(changeOf('M', { newMode: '100755' }), shown, both, open),
      fileActions(changeOf('A', { path: 'link', oldMode: '000000', newMode: '120000' }), shown, both, open),
    ],
    [offered(hash, 'docs/guide.md', 'guide.md'), { getBack: { source: hash, path: 'link', enabled: true, reason: null }, saveCopy: null }],
  );
});

test('fileActions offers nothing for a submodule', () => {
  assert.deepEqual(fileActions(changeOf('M', { path: 'vendor/lib', oldMode: '160000', newMode: '160000' }), shown, both, open), {
    getBack: null,
    saveCopy: null,
  });
});

test('fileActions judges a deleted file by its mode in the parent, and a retyped one by its mode in the commit', () => {
  const deletedLink = changeOf('D', { path: 'link', oldMode: '120000', newMode: '000000' });
  const linkToFile = changeOf('T', { path: 'link', oldMode: '120000', newMode: '100644' });
  const fileToSubmodule = changeOf('T', { path: 'lib', oldMode: '100644', newMode: '160000' });

  assert.deepEqual(
    [fileActions(deletedLink, shown, both, open), fileActions(linkToFile, shown, both, open), fileActions(fileToSubmodule, shown, both, open)],
    [
      { getBack: { source: parent, path: 'link', enabled: true, reason: null }, saveCopy: null },
      offered(hash, 'link', 'link'),
      { getBack: null, saveCopy: null },
    ],
  );
});

test('fileActions is null on the uncommitted changes, a range, or no shown place', () => {
  const change = changeOf('M');

  assert.deepEqual(
    [
      fileActions(change, { place: { kind: 'uncommitted' }, parent }, both, open),
      fileActions(change, { place: { kind: 'range', base: parent, head: hash }, parent }, both, open),
      fileActions(change, { place: null, parent }, both, open),
    ],
    [null, null, null],
  );
});

test('fileActions leaves out an action whose tool is off', () => {
  assert.deepEqual(
    [fileActions(changeOf('M'), shown, tools(['getBack']), open), fileActions(changeOf('M'), shown, tools(['saveCopy']), open)],
    [
      { getBack: { source: hash, path: 'docs/guide.md', enabled: true, reason: null }, saveCopy: null },
      { getBack: null, saveCopy: { source: hash, path: 'docs/guide.md', name: 'guide.md', enabled: true, reason: null } },
    ],
  );
});

test('fileActions disables the actions with the gate\'s reason while it blocks them', () => {
  assert.deepEqual(fileActions(changeOf('M'), shown, both, busy), {
    getBack: { source: hash, path: 'docs/guide.md', enabled: false, reason: 'A fetch is running.' },
    saveCopy: { source: hash, path: 'docs/guide.md', name: 'guide.md', enabled: false, reason: 'A fetch is running.' },
  });
});

test('offersFileActions is whether a file offers either action while its tool is on, by its side\'s mode', () => {
  const link = changeOf('A', { oldMode: '000000', newMode: '120000' });
  const deletedSubmodule = changeOf('D', { oldMode: '160000', newMode: '000000' });

  assert.deepEqual(
    [
      offersFileActions(changeOf('M'), both),
      offersFileActions(link, tools(['saveCopy'])),
      offersFileActions(link, tools(['getBack'])),
      offersFileActions(deletedSubmodule, both),
      offersFileActions(changeOf('M'), tools([])),
    ],
    [true, false, true, false, false],
  );
});
