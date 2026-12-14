import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compareWith, parseVersions, versionSummary } from '../js/kept-versions.js';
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
    version([['M', 'site.js'], ['D', 'old.css']]),
  ];
  const summaries = ['index.html changed', '01-start and 2 other documents changed', '2 images added', '2 files changed'];

  for (const words of [WORDS.gitTerms, WORDS.plainWords]) assert.deepEqual(versions.map((each) => versionSummary(each, words)), summaries);
});

test('versionSummary counts the changes beyond those recorded as other files, in both vocabularies', () => {
  const versions = [
    version([['M', 'index.html']], 2),
    version([['M', 'a.md']], 1),
    version([['M', 'a.md'], ['A', 'site.js']], 4),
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
