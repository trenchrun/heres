import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  SITE_FOLDERS,
  SITE_WIDTHS,
  addressPath,
  affectedPages,
  chosenRoot,
  detectRoot,
  entriesPaths,
  firstNames,
  folderMenu,
  framesRequest,
  offersPreview,
  pageAddress,
  parseEntries,
  parseMentions,
  pickerEntries,
  previewLayout,
  previewSides,
  previewURL,
  previewWidth,
  scrollLine,
  secondNames,
  siteHost,
  startAddress,
} from '../js/site-preview.js';
import { parseChanges, parseLog, parseUncommitted } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const sha1 = '3f786850e387550fdab836ed7e6dc881de23001e';
const sha256 = '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321';
const parent = 'a94a8fe5ccb19ba61c4c0873d391e987982fbbd3';
const website = loadFixtures('website');
const { commits } = parseLog(website.requests.find((entry) => entry.kind === 'log').reply.data);

const change = (path, fields = {}) => ({ status: 'M', path, oldPath: null, ...fields });
const summary = (pages) => pages.map(({ path, address, reason }) => [path, address, reason]);

function websitePages(changes, hash) {
  const names = firstNames(changes, '');
  const params = (list) => (hash === null ? { names: list } : { hash, names: list });
  const first = names.length === 0 ? null : parseMentions(recorded(website, 'mentions', params(names)), hash);
  const more = first === null ? [] : secondNames(first, names);
  const second = more.length === 0 ? null : parseMentions(recorded(website, 'mentions', params(more)), hash);
  return affectedPages(changes, '', { first, second });
}

function commitPages(subject, parentIndex = 0) {
  const commit = commits.find((candidate) => candidate.subject === subject);
  const changes = parseChanges(recorded(website, 'changes', { hash: commit.hash, parent: commit.parents[parentIndex] ?? 'empty' }));
  return websitePages(changes, commit.hash);
}

test('a version shows its parent as Before and itself as After', () => {
  assert.deepEqual(previewSides({ view: 'commit', commit: sha1, parent }), { before: { hash: parent }, after: { hash: sha1 } });
});

test('a first version has no Before side', () => {
  assert.deepEqual(previewSides({ view: 'commit', commit: sha1, parent: 'empty' }), { before: null, after: { hash: sha1 } });
});

test('the uncommitted changes show their base as Before and the working tree as After', () => {
  assert.deepEqual(previewSides({ view: 'uncommitted', base: parent }), { before: { hash: parent }, after: { hash: null } });
});

test('the uncommitted changes on an unborn HEAD have no Before side', () => {
  assert.deepEqual(previewSides({ view: 'uncommitted', base: null }), { before: null, after: { hash: null } });
  assert.deepEqual(previewSides({ view: 'uncommitted', base: 'empty' }), { before: null, after: { hash: null } });
});

test('a range to a commit shows its base and its head', () => {
  assert.deepEqual(previewSides({ view: 'range', base: parent, head: sha1 }), { before: { hash: parent }, after: { hash: sha1 } });
});

test('a range to the working tree shows the working tree as After', () => {
  assert.deepEqual(previewSides({ view: 'range', base: parent, head: null }), { before: { hash: parent }, after: { hash: null } });
});

test('previewSides refuses a view it does not know', () => {
  assert.throws(() => previewSides({ view: 'notes' }), /^Error: previewSides: expected a view of commit, uncommitted or range, got "notes"$/);
});

test('a side\'s host is GitCore\'s SiteLocation format', () => {
  assert.equal(siteHost({ hash: sha1 }, '', 0), `${sha1}.r`);
  assert.equal(siteHost({ hash: sha1 }, 'docs', 0), `${sha1}.r646f6373`);
  assert.equal(siteHost({ hash: sha1 }, 'café menu', 0), `${sha1}.r636166c3a9206d656e75`);
  assert.equal(siteHost({ hash: sha256 }, '', 0), `${sha256}.r`);
  assert.equal(siteHost({ hash: null }, '', 0), 'w0.r');
  assert.equal(siteHost({ hash: null }, 'docs', 12), 'w12.r646f6373');
});

test('a commit\'s host ignores the working tree\'s generation', () => {
  assert.equal(siteHost({ hash: sha1 }, 'docs', 12), `${sha1}.r646f6373`);
});

test('a preview URL is the side\'s host and the address', () => {
  assert.equal(previewURL({ hash: sha1 }, 'docs', '/plans.html', 0), `heres-site://${sha1}.r646f6373/plans.html`);
  assert.equal(previewURL({ hash: null }, '', '/', 12), 'heres-site://w12.r/');
});

for (const [address, url] of [
  ['/quotes?pet=cat', `heres-picture://${sha1}/quotes?pet=cat`],
  ['/quotes?pet=cat#top', `heres-picture://${sha1}/quotes?pet=cat`],
  ['/#top', `heres-picture://${sha1}/`],
]) {
  test(`the preview URL of a version's picture of ${address} has its query, without a fragment`, () => {
    assert.equal(previewURL({ pictures: sha1 }, null, address, 3), url);
  });
}

for (const [path, root, address] of [
  ['index.html', '', '/'],
  ['about/index.html', '', '/about/'],
  ['plans.html', '', '/plans.html'],
  ['docs/café menu.html', 'docs', '/caf%C3%A9%20menu.html'],
  ['docs/index.html', 'docs', '/'],
  ['README.md', 'docs', null],
  ['docsets/index.html', 'docs', null],
]) {
  test(`${path} in the folder ${JSON.stringify(root)} has the address ${address}`, () => {
    assert.equal(pageAddress(path, root), address);
  });
}

for (const [address, root, path] of [
  ['/', '', 'index.html'],
  ['/about/', '', 'about/index.html'],
  ['/plans.html?x=1#top', '', 'plans.html'],
  ['/plans.html#top', '', 'plans.html'],
  ['/caf%C3%A9%20menu.html', 'docs', 'docs/café menu.html'],
  ['/', 'docs', 'docs/index.html'],
  ['/caf%E9.html', '', null],
  ['/100%.html', '', null],
  ['plans.html', '', null],
]) {
  test(`the address ${address} in the folder ${JSON.stringify(root)} names ${path}`, () => {
    assert.equal(addressPath(address, root), path);
  });
}

test('entriesPaths asks for each folder\'s index.html, then a chosen folder\'s outside them, then the projects\' package.json files', () => {
  const four = ['index.html', 'docs/index.html', 'public/index.html', 'site/index.html'];
  const packages = ['package.json', 'docs/package.json', 'site/package.json'];

  assert.deepEqual(entriesPaths(null), [...four, ...packages]);
  assert.deepEqual(entriesPaths('docs'), [...four, ...packages]);
  assert.deepEqual(entriesPaths(''), [...four, ...packages]);
  assert.deepEqual(entriesPaths('website'), [...four, 'website/index.html', ...packages]);
  assert.deepEqual(SITE_FOLDERS, ['', 'docs', 'public', 'site']);
});

test('entriesPaths stays within the 8 paths an entries request takes', () => {
  assert.equal(entriesPaths('website').length, 8);
});

test('parseEntries reads the website set\'s entries at a commit', () => {
  const { hash } = commits.find((commit) => commit.subject === 'Add the dog breed list');
  const sizes = parseEntries(recorded(website, 'entries', { hash, paths: entriesPaths(null) }));

  assert.deepEqual([...sizes], [['index.html', 241]]);
});

test('parseEntries reads the website set\'s entries in the working tree', () => {
  assert.deepEqual([...parseEntries(recorded(website, 'entries', { paths: entriesPaths(null) }))], [['index.html', 241]]);
});

test('parseEntries keeps regular files and drops a symlink, a tree and a submodule', () => {
  const entries = [
    `100644 blob ${sha1} 12\tindex.html`,
    `100755 blob ${sha1} 7\tsite/index.html`,
    `120000 blob ${sha1} 10\tdocs/index.html`,
    `040000 tree ${sha1} -\tpublic/index.html`,
    `160000 commit ${sha1} -\tvendor/index.html`,
  ].map((entry) => `${entry}\0`).join('');

  assert.deepEqual([...parseEntries({ entries })], [['index.html', 12], ['site/index.html', 7]]);
});

test('parseEntries reads an empty reply as no files', () => {
  assert.equal(parseEntries({ entries: '' }).size, 0);
  assert.equal(parseEntries({ working: '' }).size, 0);
});

for (const [name, reply, message] of [
  ['an entry without its size', { entries: `100644 blob ${sha1}\tindex.html\0` }, /expected an entry "<mode> <type> <id> <size>\\t<path>", got /],
  ['a working entry without its tab', { working: '12 index.html\0' }, /expected a working entry "<size>\\t<path>", got "12 index.html"$/],
  ['output not ending in a NUL', { working: '12\tindex.html' }, /expected output ending in a NUL, got /],
  ['a reply with neither output', { files: '' }, /expected an entries or working output, got \{"files":""\}$/],
]) {
  test(`parseEntries refuses ${name}`, () => {
    assert.throws(() => parseEntries(reply), (error) => error.message.startsWith('parseEntries: expected ') && message.test(error.message));
  });
}

test('parseMentions drops a commit\'s prefix', () => {
  assert.deepEqual(parseMentions({ files: `${sha1}:index.html\0${sha1}:docs/a b.html\0` }, sha1), ['index.html', 'docs/a b.html']);
});

test('parseMentions reads working-tree paths as they are', () => {
  assert.deepEqual(parseMentions({ files: 'index.html\0about/index.html\0' }, null), ['index.html', 'about/index.html']);
});

test('parseMentions reads an empty reply as no files', () => {
  assert.deepEqual(parseMentions({ files: '' }, sha1), []);
});

test('parseMentions refuses a commit\'s entry without its prefix', () => {
  assert.throws(
    () => parseMentions({ files: 'index.html\0' }, sha1),
    new RegExp(`^Error: parseMentions: expected "${sha1}:" before each path, got "index.html"$`),
  );
});

test('parseMentions refuses output not ending in a NUL', () => {
  assert.throws(() => parseMentions({ files: 'index.html' }, null), /^Error: parseMentions: expected output ending in a NUL, got "index.html"$/);
});

test('detectRoot takes the top level first', () => {
  assert.equal(detectRoot(new Map([['index.html', 1], ['docs/index.html', 2]])), '');
});

test('detectRoot finds docs alone', () => {
  assert.equal(detectRoot(new Map([['docs/index.html', 2]])), 'docs');
});

test('detectRoot takes public before site', () => {
  assert.equal(detectRoot(new Map([['site/index.html', 1], ['public/index.html', 2]])), 'public');
});

test('detectRoot gives null with no index.html', () => {
  assert.equal(detectRoot(new Map()), null);
});

test('firstNames takes a changed stylesheet and image, leaving pages out', () => {
  const changes = [change('styles.css'), change('images/cat.png', { status: 'A' }), change('plans.html'), change('about/INDEX.HTML'), change('faq.htm')];

  assert.deepEqual(firstNames(changes, ''), ['cat.png', 'styles.css']);
});

test('firstNames takes both names of a renamed script', () => {
  assert.deepEqual(firstNames([change('js/site.js', { status: 'R', oldPath: 'js/main.js' })], ''), ['main.js', 'site.js']);
});

test('firstNames leaves out files outside the folder', () => {
  const changes = [change('docs/styles.css'), change('README.md'), change('docsets/a.css'), change('docs/b.css', { status: 'R', oldPath: 'src/b-old.css' })];

  assert.deepEqual(firstNames(changes, 'docs'), ['b-old.css', 'b.css', 'styles.css']);
});

test('firstNames deduplicates and sorts by UTF-16 code units', () => {
  const changes = [change('a/logo.svg'), change('b/logo.svg'), change('Zeta.css'), change('émoji.png'), change('alpha.css')];

  assert.deepEqual(firstNames(changes, ''), ['Zeta.css', 'alpha.css', 'logo.svg', 'émoji.png']);
});

test('firstNames gives at most 100 names', () => {
  const changes = Array.from({ length: 120 }, (_, index) => change(`assets/file${String(index).padStart(3, '0')}.css`));
  const names = firstNames(changes, '');

  assert.equal(names.length, 100);
  assert.equal(names.at(-1), 'file099.css');
});

test('secondNames takes the non-page files found, not searched yet, sorted', () => {
  const files = ['index.html', 'css/theme.css', 'js/app.js', 'css/styles.css', 'other/theme.css'];

  assert.deepEqual(secondNames(files, ['styles.css']), ['app.js', 'theme.css']);
});

test('Make the footer smaller on phones affects the pages naming its stylesheet', () => {
  assert.deepEqual(summary(commitPages('Make the footer smaller on phones')), [
    ['index.html', '/', 'uses'],
    ['plans.html', '/plans.html', 'uses'],
  ]);
});

test('Redesign the footer affects its changed page', () => {
  assert.deepEqual(summary(commitPages('Redesign the footer')), [['footer.html', '/footer.html', 'changed']]);
});

test('Add the plans page affects its new page', () => {
  assert.deepEqual(summary(commitPages('Add the plans page')), [['plans.html', '/plans.html', 'new']]);
});

test('the merge of new-footer against its first parent lists its changed page, then the pages naming its stylesheet', () => {
  assert.deepEqual(summary(commitPages('Merge pull request #3 from sam/new-footer')), [
    ['footer.html', '/footer.html', 'changed'],
    ['index.html', '/', 'uses'],
    ['plans.html', '/plans.html', 'uses'],
  ]);
});

test('the uncommitted changes affect their changed page', () => {
  const { changes } = parseUncommitted(recorded(website, 'uncommitted'));

  assert.deepEqual(summary(websitePages(changes, null)), [['plans.html', '/plans.html', 'changed']]);
});

test('a page both changed and found is listed once, as changed, with the folder\'s index.html first in each group', () => {
  const changes = [change('docs/a.html'), change('docs/index.html'), change('docs/site.css')];
  const first = ['docs/z.html', 'docs/a.html', 'docs/index.html', 'docs/theme.css'];
  const second = ['docs/b/index.html', 'docs/z.html'];

  assert.deepEqual(summary(affectedPages(changes, 'docs', { first, second })), [
    ['docs/index.html', '/', 'changed'],
    ['docs/a.html', '/a.html', 'changed'],
    ['docs/b/index.html', '/b/', 'uses'],
    ['docs/z.html', '/z.html', 'uses'],
  ]);
});

test('a removed page and a renamed page are listed by their paths, the rename by its new one', () => {
  const changes = [change('old.html', { status: 'D' }), change('new.html', { status: 'R', oldPath: 'was.html' }), change('docs/x.html')];

  assert.deepEqual(summary(affectedPages(changes, '', { first: null, second: null })), [
    ['docs/x.html', '/docs/x.html', 'changed'],
    ['new.html', '/new.html', 'changed'],
    ['old.html', '/old.html', 'removed'],
  ]);
});

test('affectedPages leaves out pages outside the folder', () => {
  const changes = [change('index.html'), change('docs/a.html', { status: 'A' })];

  assert.deepEqual(summary(affectedPages(changes, 'docs', { first: ['notes/b.html'], second: null })), [['docs/a.html', '/a.html', 'new']]);
});

test('startAddress opens the first page listed', () => {
  assert.equal(startAddress([{ path: 'a.html', address: '/a.html', reason: 'changed' }], { current: '/b.html', lastViewed: '/c.html' }), '/a.html');
});

test('startAddress keeps the address shown with no page listed', () => {
  assert.equal(startAddress([], { current: '/b.html', lastViewed: '/c.html' }), '/b.html');
});

test('startAddress opens the first page with a picture, else the first page', () => {
  const pages = ['/', '/about', '/pricing'].map((address) => ({ path: `app${address}/page.tsx`, address, reason: 'changed' }));
  const start = (...pictures) => startAddress(pages, { current: null, lastViewed: null, pictures: pictures.map((address) => ({ address })) });

  assert.equal(start('/contact', '/pricing/', '/about'), '/about');
  assert.equal(start('/contact'), '/');
});

test('startAddress falls back to the last page viewed', () => {
  assert.equal(startAddress([], { current: null, lastViewed: '/c.html' }), '/c.html');
});

test('startAddress ignores a last page viewed that is not an address, and opens /', () => {
  assert.equal(startAddress([], { current: null, lastViewed: 'c.html' }), '/');
  assert.equal(startAddress([], { current: null, lastViewed: null }), '/');
});

test('detectRoot takes a chosen folder whose index.html is a file', () => {
  assert.equal(detectRoot(new Map([['index.html', 1], ['website/index.html', 2]]), 'website'), 'website');
  assert.equal(detectRoot(new Map([['index.html', 1]]), ''), '');
});

test('detectRoot gives null for a chosen folder without index.html, whatever else is found', () => {
  assert.equal(detectRoot(new Map([['index.html', 1]]), 'docs'), null);
});

const rect = (x, width) => ({ x, y: 40, width, height: 300 });
const commitSides = { before: { hash: parent }, after: { hash: sha1 } };
const frames = (fields) =>
  framesRequest({
    sides: commitSides,
    root: '',
    addresses: { before: '/', after: '/' },
    generation: 0,
    layout: 'sideBySide',
    shownSide: 'after',
    boxes: { before: rect(0, 400), after: rect(410, 400) },
    covered: false,
    width: 'desktop',
    ...fields,
  });

test('side by side shows both sides, each at its box', () => {
  assert.deepEqual(frames({}), {
    frames: [
      { side: 'before', url: `heres-site://${parent}.r/`, x: 0, y: 40, width: 400, height: 300, visible: true },
      { side: 'after', url: `heres-site://${sha1}.r/`, x: 410, y: 40, width: 400, height: 300, visible: true },
    ],
    siteWidth: 1280,
  });
});

test('one at a time places both sides at the shown box, the other not visible', () => {
  const request = frames({ layout: 'single', shownSide: 'before', boxes: { before: rect(0, 810), after: null } });

  assert.deepEqual(
    request.frames.map(({ side, x, width, visible }) => [side, x, width, visible]),
    [
      ['before', 0, 810, true],
      ['after', 0, 810, false],
    ],
  );
});

test('a covered view keeps both sides loaded, neither visible', () => {
  assert.deepEqual(frames({ covered: true }).frames.map(({ side, visible }) => [side, visible]), [['before', false], ['after', false]]);
});

test('with no Before side, only After is reported, at its box', () => {
  const sides = { before: null, after: { hash: sha1 } };
  const request = frames({ sides, layout: 'single', shownSide: 'before', boxes: { before: null, after: rect(0, 810) } });

  assert.deepEqual(request.frames, [{ side: 'after', url: `heres-site://${sha1}.r/`, x: 0, y: 40, width: 810, height: 300, visible: true }]);
});

test('each side loads its own address, the working tree at its generation, in the site\'s folder', () => {
  const sides = { before: { hash: parent }, after: { hash: null } };
  const request = frames({ sides, root: 'docs', addresses: { before: '/a.html', after: '/b.html' }, generation: 3 });

  assert.deepEqual(request.frames.map(({ url }) => url), [`heres-site://${parent}.r646f6373/a.html`, 'heres-site://w3.r646f6373/b.html']);
});

test('a closed view, or one without a site, reports no frames', () => {
  assert.deepEqual(frames({ sides: null }), { frames: [], siteWidth: 1280 });
  assert.deepEqual(frames({ root: null }), { frames: [], siteWidth: 1280 });
});

test('a server\'s site shows After alone at the server\'s address, whatever the layout, without a folder', () => {
  const sides = { before: null, after: { origin: 'http://localhost:3000' } };
  const addresses = { before: '/', after: '/quotes?pet=cat#top' };
  const boxes = { before: null, after: rect(0, 810) };
  const url = 'http://localhost:3000/quotes?pet=cat#top';
  const expected = [{ side: 'after', url, x: 0, y: 40, width: 810, height: 300, visible: true }];

  for (const layout of ['sideBySide', 'single']) {
    assert.deepEqual(frames({ sides, root: null, layout, shownSide: 'before', addresses, boxes }).frames, expected);
  }
});

test('a server\'s page beside an earlier version\'s pictures shows both sides, or one at a time', () => {
  const sides = { before: { pictures: parent }, after: { origin: 'http://localhost:3000' } };
  const addresses = { before: '/quotes#top', after: '/quotes#top' };
  const shown = (fields) => frames({ sides, root: null, addresses, ...fields }).frames.map(({ side, url, visible }) => [side, url, visible]);
  const before = `heres-picture://${parent}/quotes`;
  const after = 'http://localhost:3000/quotes#top';

  assert.deepEqual(shown({}), [['before', before, true], ['after', after, true]]);
  assert.deepEqual(shown({ layout: 'single', shownSide: 'before' }), [['before', before, true], ['after', after, false]]);
});

test('a version\'s pictures show without a folder, alone or beside an earlier version\'s', () => {
  const after = { pictures: sha1 };
  const urls = (before) => frames({ sides: { before, after }, root: null }).frames.map(({ url }) => url);

  assert.deepEqual(urls(null), [`heres-picture://${sha1}/`]);
  assert.deepEqual(urls({ pictures: parent }), [`heres-picture://${parent}/`, `heres-picture://${sha1}/`]);
});

test('a side without a picture of its page stays loaded, not visible', () => {
  const sides = { before: { pictures: parent }, after: { pictures: sha1 } };
  const visible = (missing) => frames({ sides, root: null, missing }).frames.map((frame) => [frame.side, frame.visible]);

  assert.deepEqual(visible(['before']), [['before', false], ['after', true]]);
  assert.deepEqual(visible([]), [['before', true], ['after', true]]);
});

test('a box with no area reports its side as not visible, at least 1 px wide and high', () => {
  const request = frames({ boxes: { before: { x: 5, y: 6, width: 0, height: 0 }, after: null } });

  assert.deepEqual(
    request.frames.map(({ side, x, y, width, height, visible }) => [side, x, y, width, height, visible]),
    [
      ['before', 5, 6, 1, 1, false],
      ['after', 0, 0, 1, 1, false],
    ],
  );
});

test('the phone width lays pages out at 390 CSS px', () => {
  assert.equal(frames({ width: 'phone' }).siteWidth, 390);
  assert.deepEqual(SITE_WIDTHS, { desktop: 1280, phone: 390 });
});

test('previewWidth keeps desktop and phone, and reads anything else as desktop', () => {
  assert.deepEqual(['desktop', 'phone', 'tablet', undefined, 390].map(previewWidth), ['desktop', 'phone', 'desktop', 'desktop', 'desktop']);
});

test('previewLayout keeps side by side and one at a time, and reads anything else as side by side', () => {
  assert.deepEqual(['sideBySide', 'single', 'blend', null].map(previewLayout), ['sideBySide', 'single', 'sideBySide', 'sideBySide']);
});

test('chosenRoot keeps a folder path and the top level, and reads null or a number as automatic', () => {
  assert.deepEqual(['docs', 'site/www', '', null, 4].map(chosenRoot), ['docs', 'site/www', '', null, null]);
});

test('chosenRoot reads a path that isn\'t a relative folder path as automatic', () => {
  assert.deepEqual(['/docs', 'docs/', '../docs', 'a/./b', 'a//b', 'a\0b'].map(chosenRoot), [null, null, null, null, null, null]);
});

const listed = [
  { path: 'index.html', address: '/', reason: 'uses' },
  { path: 'plans.html', address: '/plans.html', reason: 'changed' },
];

test('pickerEntries lists the affected pages, marking the current one, the folder\'s index.html as /', () => {
  assert.deepEqual(pickerEntries(listed, '/plans.html', ''), [
    { address: '/', label: '/', reason: 'uses', current: false },
    { address: '/plans.html', label: 'plans.html', reason: 'changed', current: true },
  ]);
});

test('pickerEntries puts a current address that isn\'t listed first, decoded, without a reason', () => {
  assert.deepEqual(pickerEntries(listed, '/caf%C3%A9/', '').map(({ address, label, reason, current }) => [address, label, reason, current]), [
    ['/caf%C3%A9/', 'café/', null, true],
    ['/', '/', 'uses', false],
    ['/plans.html', 'plans.html', 'changed', false],
  ]);
});

test('pickerEntries takes a current address with a query as the listed page it names', () => {
  assert.deepEqual(pickerEntries(listed, '/plans.html?tab=2#top', '').map(({ address, current }) => [address, current]), [
    ['/', false],
    ['/plans.html', true],
  ]);
});

test('pickerEntries labels pages in a folder by their path in it, and a current address with its query', () => {
  const pages = [{ path: 'docs/b/index.html', address: '/b/', reason: 'new' }];

  assert.deepEqual(pickerEntries(pages, '/x.html?q=1', 'docs').map(({ label }) => label), ['x.html?q=1', 'b/']);
});

test('pickerEntries marks nothing current without an address', () => {
  assert.deepEqual(pickerEntries(listed, null, '').map(({ current }) => current), [false, false]);
});

for (const [current, marked] of [
  ['/pricing', '/pricing'],
  ['/pricing/', '/pricing'],
  ['/pricing?plan=cat#top', '/pricing'],
  ['/@team', '/%40team'],
  ['/', '/'],
]) {
  test(`pickerEntries without a root takes a server's ${current} as its page ${marked}`, () => {
    const pages = ['/', '/%40team', '/pricing'].map((address) => ({ path: `app${address}/page.tsx`, address, reason: 'changed' }));

    assert.deepEqual(pickerEntries(pages, current, null).filter((entry) => entry.current).map(({ address }) => address), [marked]);
  });
}

for (const [current, marked] of [
  ['/search?q=cat', '/search?q=cat'],
  ['/search?q=dog#top', '/search?q=dog'],
  ['/search?q=bird', '/search'],
  ['/claims?page=3', '/claims?page=3'],
]) {
  test(`pickerEntries without a root tells pages apart by their query, ${current} being ${marked}`, () => {
    const pages = ['/search', '/search?q=cat', '/search?q=dog', '/claims?page=2'].map((address) => ({ path: null, address, reason: null }));

    assert.deepEqual(pickerEntries(pages, current, null).filter((entry) => entry.current).map(({ address }) => address), [marked]);
  });
}

test('pickerEntries without a root puts a server\'s unlisted address first', () => {
  const pages = [{ path: 'app/page.tsx', address: '/', reason: 'changed' }];

  assert.deepEqual(pickerEntries(pages, '/claims/4', null).map(({ label, current }) => [label, current]), [['claims/4', true], ['/', false]]);
});

const automatic = { kind: 'automatic' };
const folderChoice = (folder) => ({ kind: 'folder', folder });
const files = { servers: [], source: 'files' };

test('folderMenu with no folder found offers Automatic and Other Folder…', () => {
  assert.deepEqual(folderMenu(new Map(), automatic, { servers: [], source: 'none' }), [
    { kind: 'automatic', folder: null, source: 'none', checked: true },
    { kind: 'other', folder: null, checked: false },
  ]);
});

test('folderMenu lists the folders found, Automatic naming the one it picks', () => {
  assert.deepEqual(folderMenu(new Map([['docs/index.html', 1], ['index.html', 2]]), folderChoice('docs'), files), [
    { kind: 'automatic', folder: '', source: 'files', checked: false },
    { kind: 'folder', folder: '', checked: false },
    { kind: 'folder', folder: 'docs', checked: true },
    { kind: 'other', folder: null, checked: false },
  ]);
});

test('folderMenu lists a chosen folder that wasn\'t found after the found ones', () => {
  assert.deepEqual(folderMenu(new Map([['docs/index.html', 1]]), folderChoice('website'), files), [
    { kind: 'automatic', folder: 'docs', source: 'files', checked: false },
    { kind: 'folder', folder: 'docs', checked: false },
    { kind: 'folder', folder: 'website', checked: true },
    { kind: 'other', folder: null, checked: false },
  ]);
});

const siteServer = (name, port, state) => ({ name, origin: `http://localhost:${port}`, state, place: null, html: null, instance: null });
const servers = [
  siteServer('web', 3000, 'elsewhere'),
  siteServer('docs', 3001, 'notRunning'),
  siteServer('admin', 3002, 'otherWorktree'),
  siteServer(null, 5173, 'running'),
];

test('folderMenu lists the servers running here or in another folder after the folders, Automatic saying it shows one', () => {
  assert.deepEqual(folderMenu(new Map([['index.html', 1]]), automatic, { servers, source: 'server' }), [
    { kind: 'automatic', folder: '', source: 'server', checked: true },
    { kind: 'folder', folder: '', checked: false },
    { kind: 'server', key: 'name:web', name: 'web', origin: 'http://localhost:3000', checked: false },
    { kind: 'server', key: 'port:5173', name: null, origin: 'http://localhost:5173', checked: false },
    { kind: 'other', folder: null, checked: false },
  ]);
});

test('folderMenu checks the chosen server alone', () => {
  const menu = folderMenu(new Map([['index.html', 1]]), { kind: 'server', key: 'port:5173' }, { servers, source: 'files' });

  assert.deepEqual(menu.filter(({ checked }) => checked).map(({ key }) => key), ['port:5173']);
});

for (const [name, key, item] of [
  ['that isn\'t running', 'name:docs', { name: 'docs', origin: 'http://localhost:3001' }],
  ['that launch.json no longer names', 'name:shop', { name: 'shop', origin: null }],
  ['whose port nothing listens on', 'port:4000', { name: null, origin: 'http://localhost:4000' }],
]) {
  test(`folderMenu keeps a chosen server ${name}, checked`, () => {
    const menu = folderMenu(new Map(), { kind: 'server', key }, { servers, source: 'server' });

    assert.deepEqual(menu.filter(({ checked }) => checked), [{ kind: 'server', key, ...item, checked: true }]);
  });
}

for (const [name, fields, offered] of [
  ['an .html page', { path: 'plans.html' }, true],
  ['an .HTM page, ignoring case', { path: 'docs/OLD.HTM' }, true],
  ['a deleted page', { status: 'D', path: 'about.html' }, true],
  ['a page renamed to another page', { status: 'R', path: 'pricing.html', oldPath: 'plans.htm' }, true],
  ['a page renamed to a Markdown file', { status: 'R', path: 'plans.md', oldPath: 'plans.html' }, false],
  ['a Markdown file', { path: 'README.md' }, false],
  ['an extensionless file', { path: 'html' }, false],
  ['a file ending in html without a dot', { path: 'xhtml' }, false],
]) {
  test(`offersPreview ${offered ? 'offers' : 'doesn\'t offer'} Preview for ${name}`, () => {
    assert.equal(offersPreview(change(fields.path, fields)), offered);
  });
}

const page = (path, address, reason = 'changed') => ({ path, address, reason });

test('scrollLine names a single page by its picker label', () => {
  const pages = [page('plans.html', '/plans.html')];

  assert.equal(scrollLine(pages, WORDS.gitTerms), 'Site: plans.html');
  assert.equal(scrollLine(pages, WORDS.plainWords), 'Website: plans.html');
});

test('scrollLine names the first page and counts the others', () => {
  const pages = [page('plans.html', '/plans.html'), page('about.html', '/about.html', 'uses'), page('b/index.html', '/b/', 'uses')];

  assert.equal(scrollLine(pages, WORDS.gitTerms), 'Site: plans.html and 2 other pages');
  assert.equal(scrollLine(pages, WORDS.plainWords), 'Website: plans.html and 2 other pages');
});

test('scrollLine counts one other page in the singular, and names the folder\'s index.html Home', () => {
  const pages = [page('index.html', '/', 'uses'), page('plans.html', '/plans.html', 'uses')];

  assert.equal(scrollLine(pages, WORDS.gitTerms), 'Site: Home and 1 other page');
  assert.equal(scrollLine(pages, WORDS.plainWords), 'Website: Home and 1 other page');
});

test('scrollLine gives null with no page affected, in either words', () => {
  assert.equal(scrollLine([], WORDS.gitTerms), null);
  assert.equal(scrollLine([], WORDS.plainWords), null);
});
