import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compareWith, parseKeptState, parseVersions, unsavedBase, versionDetails, versionEntries, versionSummary } from '../js/kept-versions.js';
import { formatDate } from '../js/format.js';
import { WORDS } from '../js/words.js';

const FOLDER_ID = '7e3872bc71392013';
const PARENT = 'a'.repeat(40);
const hash = (digit) => digit.repeat(40);
const ref = (version) => `refs/heres/versions/${FOLDER_ID}/${version}`;
const body = (fields = {}) => {
  const record = { heres: 1, folder: '/Users/me/Website', trigger: 'settled', agent: null, changes: [['M', 'index.html']], more: 0, leftOut: 0, ...fields };
  return `Version kept by Heres\n\n${JSON.stringify(record)}\n`;
};
const record = ({ version = hash('b'), name = ref(version), parent = PARENT, time = 1_800_000_000, message = body() } = {}) =>
  `${name}\0${version}\0${parent}\0${time}\0${message}\0\n`;
const reply = (...records) => ({ versions: records.join('') });
const version = (changes, more = 0) => ({ changes: changes.map(([status, path]) => ({ status, path })), more });

test('parseVersions reads each version\'s fields from its ref, commit and record', () => {
  const message = body({ trigger: 'turn', agent: 'Claude', changes: [['M', 'index.html'], ['A', 'café/menu.md']], more: 3, leftOut: 1 });

  assert.deepEqual(parseVersions(reply(record({ message }))), [
    {
      hash: hash('b'),
      folderId: FOLDER_ID,
      folder: '/Users/me/Website',
      base: PARENT,
      time: 1_800_000_000,
      trigger: 'turn',
      agent: 'Claude',
      changes: [
        { status: 'M', path: 'index.html' },
        { status: 'A', path: 'café/menu.md' },
      ],
      more: 3,
      leftOut: 1,
    },
  ]);
});

test('parseVersions reads a version without a parent as having no base', () => {
  assert.equal(parseVersions(reply(record({ parent: '' })))[0].base, null);
});

test('parseVersions returns the versions newest first', () => {
  const records = [record({ version: hash('b'), time: 100 }), record({ version: hash('c'), time: 300 }), record({ version: hash('d'), time: 200 })];
  const versions = parseVersions(reply(...records));

  assert.deepEqual(versions.map((parsed) => parsed.hash), [hash('c'), hash('d'), hash('b')]);
});

test('parseVersions of an empty reply gives no versions', () => {
  assert.deepEqual(parseVersions(reply()), []);
});

test('parseVersions rejects a record under the prefix that isn\'t a Heres version, naming its ref', () => {
  for (const message of ['Fix the header\n', `Version kept by Heres\n\n${JSON.stringify({ heres: 2 })}\n`, `${body()}More\n`]) {
    const foreign = new RegExp(`^Error: parseVersions: expected a Heres version, got ${ref(hash('b'))}$`);
    assert.throws(() => parseVersions(reply(record({ message }))), foreign);
  }
});

test('parseVersions reads the time of the version Get back took files from, and none for other triggers', () => {
  const versions = parseVersions(
    reply(
      record({ version: hash('c'), time: 1_800_000_002, message: body({ trigger: 'undoneGetBack' }) }),
      record({ version: hash('d'), time: 1_800_000_001, message: body({ trigger: 'gotBack', from: 1_700_000_000 }) }),
      record({ version: hash('e'), time: 1_800_000_000, message: body({ trigger: 'beforeGetBack', from: 1_700_000_000 }) }),
      record({ version: hash('f'), time: 1_700_000_000, message: body({ trigger: 'opened' }) }),
    ),
  );

  assert.deepEqual(
    versions.map((version) => [version.trigger, Object.hasOwn(version, 'from') ? version.from : 'none']),
    [['undoneGetBack', 'none'], ['gotBack', 1_700_000_000], ['beforeGetBack', 1_700_000_000], ['opened', 'none']],
  );
});

test('parseVersions rejects a version\'s record that isn\'t JSON', () => {
  const message = 'Version kept by Heres\n\n{"heres":1,"folder":\n';

  assert.throws(() => parseVersions(reply(record({ message }))), /^Error: parseVersions: expected a Heres version, got refs\/heres\/versions\//);
});

test('parseVersions rejects a record\'s fields of the wrong kind, naming the field and the ref', () => {
  const cases = [
    [{ folder: '' }, 'folder'],
    [{ trigger: 'saved' }, 'trigger'],
    [{ agent: 1 }, 'agent'],
    [{ changes: [['R', 'a.txt']] }, 'changes'],
    [{ changes: [['M']] }, 'changes'],
    [{ more: -1 }, 'more'],
    [{ leftOut: 1.5 }, 'leftOut'],
    [{ trigger: 'gotBack' }, 'from'],
    [{ trigger: 'beforeGetBack', from: '1700000000' }, 'from'],
  ];
  for (const [fields, field] of cases) {
    const naming = new RegExp(`^Error: parseVersions: expected ${field} to be .+ in ${ref(hash('b'))}, got `);
    assert.throws(() => parseVersions(reply(record({ message: body(fields) }))), naming, field);
  }
});

test('parseVersions rejects malformed records, naming what was expected', () => {
  const cases = [
    [{ versions: record().slice(0, -1) }, /expected records each ending in NUL and a newline/],
    [{ versions: `${ref(hash('b'))}\0${hash('b')}\0${PARENT}\0${body()}\0\n` }, /expected 5 NUL-separated fields per version, got 4/],
    [reply(record({ name: 'refs/heres/versions/elsewhere/v1' })), /expected a ref under .+, got "refs\/heres\/versions\/elsewhere\/v1"/],
    [reply(record({ version: 'b'.repeat(12), name: ref(hash('b')) })), /expected a full commit hash in refs\/heres\/versions\//],
    [reply(record({ parent: `${PARENT} ${hash('c')}` })), /expected one parent or none in refs\/heres\/versions\//],
    [reply(record({ time: 'soon' })), /expected a Unix time in seconds in refs\/heres\/versions\//],
  ];
  for (const [raw, message] of cases) assert.throws(() => parseVersions(raw), message);
});

test('versionSummary sums up the recorded changes by kind of file, in both vocabularies', () => {
  const versions = [
    version([['M', 'index.html']]),
    version([['M', 'chapters/01-start.md'], ['A', 'notes.txt'], ['M', 'b.md']]),
    version([['A', 'images/a.png'], ['A', 'images/b.png']]),
    version([['M', 'site.css'], ['D', 'old.css']]),
  ];
  const summaries = ['index.html changed', '01-start and 2 other documents changed', '2 images added', '2 files changed'];

  for (const words of [WORDS.gitTerms, WORDS.plainWords]) assert.deepEqual(versions.map((each) => versionSummary(each, words)), summaries);
});

test('versionSummary counts the changes beyond those recorded as other files, in both vocabularies', () => {
  const versions = [
    version([['M', 'index.html']], 2),
    version([['M', 'a.md']], 1),
    version([['M', 'a.md'], ['A', 'site.css']], 4),
    version([], 1),
    version([], 3),
  ];
  const summaries = ['3 files changed', 'a changed and 1 other file changed', 'a changed and 5 other files changed', '1 file changed', '3 files changed'];

  for (const words of [WORDS.gitTerms, WORDS.plainWords]) assert.deepEqual(versions.map((each) => versionSummary(each, words)), summaries);
});

const kept = (hash, base, time, folderId = FOLDER_ID) => ({ hash, folderId, base, time });

test('compareWith gives the folder\'s version recorded just before, when it was recorded on the same base', () => {
  const versions = [kept('v3', 'c1', 300), kept('v2', 'c1', 200), kept('w1', 'c1', 250, 'ffffffffffffffff'), kept('v1', 'c1', 100)];

  assert.deepEqual([compareWith(versions[0], versions), compareWith(versions[1], versions)], ['v2', 'v1']);
});

test('compareWith gives the base when the folder\'s version recorded just before is on another base', () => {
  const versions = [kept('v2', 'c2', 200), kept('v1', 'c1', 100)];

  assert.equal(compareWith(versions[0], versions), 'c2');
});

test('compareWith gives the base for a folder\'s first version', () => {
  const versions = [kept('v1', 'c1', 100), kept('w1', 'c1', 50, 'ffffffffffffffff')];

  assert.equal(compareWith(versions[0], versions), 'c1');
});

test('compareWith gives the empty tree for a first version without a base, and the version before for a later one', () => {
  const versions = [kept('v2', null, 200), kept('v1', null, 100)];

  assert.deepEqual([compareWith(versions[1], versions), compareWith(versions[0], versions)], ['empty', 'v1']);
});

const full = (fields) => ({
  hash: hash('b'), folderId: FOLDER_ID, folder: '/Users/me/Website', base: PARENT, time: 1_800_000_000, trigger: 'settled', agent: null,
  changes: [{ status: 'M', path: 'index.html' }], more: 0, leftOut: 0, ...fields,
});

test('versionEntries gives each version as a commit whose parent is what it compares with, by Heres or its agent, with its summary', () => {
  const first = full({ hash: hash('c'), base: null, time: 100 });
  const second = full({ hash: hash('d'), base: null, time: 200, agent: 'Claude' });

  assert.deepEqual(versionEntries([second, first], WORDS.plainWords), [
    { hash: hash('d'), parents: [hash('c')], author: 'Claude', time: 200, coauthors: [], subject: 'index.html changed', kept: second },
    { hash: hash('c'), parents: [], author: 'Heres', time: 100, coauthors: [], subject: 'index.html changed', kept: first },
  ]);
});

test('versionDetails says why Heres recorded the version, for each trigger, in both vocabularies', () => {
  const why = (words) => ['settled', 'continuing', 'turn', 'opened'].map((trigger) => versionDetails(full({ trigger }), words).why);
  const expected = ['When the files settled', 'While the files kept changing', 'When Claude finished', 'When Heres opened'];

  assert.deepEqual([why(WORDS.gitTerms), why(WORDS.plainWords)], [expected, expected]);
});

test('versionDetails says when Get back kept the version, with the time of the version it got back, in both vocabularies', () => {
  const now = Date.UTC(2026, 11, 13, 15, 0);
  const from = Date.UTC(2026, 11, 13, 9, 30) / 1000;
  const versions = [full({ trigger: 'beforeGetBack', from }), full({ trigger: 'gotBack', from }), full({ trigger: 'undoneGetBack' })];
  const why = (words) => versions.map((version) => versionDetails(version, words, now).why);
  const date = formatDate(from, now);

  assert.deepEqual(
    [why(WORDS.gitTerms), why(WORDS.plainWords)],
    [
      [`Before restoring the version from ${date}`, `After restoring the version from ${date}`, 'After undoing the restore'],
      [`Before getting back the version from ${date}`, `After getting back the version from ${date}`, 'After undoing getting a version back'],
    ],
  );
});

test('versionDetails counts the large files left out, and has no line without any', () => {
  const leftOut = (count) => versionDetails(full({ leftOut: count }), WORDS.plainWords).leftOut;

  assert.deepEqual([leftOut(0), leftOut(1), leftOut(3)], [null, '1 file over 50 MB wasn\'t kept', '3 files over 50 MB weren\'t kept']);
});

test('versionDetails credits the version to its agent, else to Heres', () => {
  const who = (agent) => versionDetails(full({ agent }), WORDS.gitTerms).who;

  assert.deepEqual([who('Claude'), who(null)], ['Claude', 'Heres']);
});

test('unsavedBase gives the folder\'s newest version recorded on its HEAD', () => {
  const versions = [
    full({ hash: hash('f'), folder: '/other', time: 400 }),
    full({ hash: hash('e'), base: hash('9'), time: 300 }),
    full({ hash: hash('d'), time: 200 }),
    full({ hash: hash('c'), time: 100 }),
  ];

  assert.equal(unsavedBase(versions, { folder: '/Users/me/Website', head: PARENT }).hash, hash('d'));
});

test('unsavedBase gives null without a version on HEAD, and the newest without a base while HEAD is unborn', () => {
  const versions = [full({ hash: hash('d'), base: null, time: 200 }), full({ hash: hash('c'), time: 100 })];

  assert.deepEqual(
    [unsavedBase(versions, { folder: '/Users/me/Website', head: hash('9') }), unsavedBase(versions, { folder: '/Users/me/Website', head: null })?.hash],
    [null, hash('d')],
  );
});

test('unsavedBase in a folder\'s history gives the version its HEAD is, its newest, or null when none is', () => {
  const versions = [full({ hash: hash('d'), base: null, time: 200 }), full({ hash: hash('c'), base: null, time: 100 })];
  const base = (head) => unsavedBase(versions, { folder: '/Users/me/Website', head, history: 'heres' });

  assert.deepEqual([base(hash('d'))?.hash, base(hash('c'))?.hash, base(hash('9'))], [hash('d'), hash('c'), null]);
});

test('parseKeptState reads whether the folder keeps versions, whether it has no git, and the failure', () => {
  assert.deepEqual(
    [parseKeptState({ on: true, folder: false, failure: null }), parseKeptState({ on: false, folder: true, failure: 'fatal: no space' })],
    [{ on: true, folder: false, failure: null }, { on: false, folder: true, failure: 'fatal: no space' }],
  );
});

test('parseKeptState rejects a malformed reply, naming the field', () => {
  assert.throws(() => parseKeptState({ on: 'yes', folder: false, failure: null }), /parseKeptState: expected on to be true or false, got "yes"/);
  assert.throws(() => parseKeptState({ on: true, folder: false, failure: 3 }), /parseKeptState: expected failure to be a message or null, got 3/);
});
