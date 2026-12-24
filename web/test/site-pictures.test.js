import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseFiles, parsePictures, pictureAt, pictureSides, picturedPages, viewedPages, wantedPages } from '../js/site-pictures.js';
import { pageFolders, routeAddresses } from '../js/site-routes.js';
import { parseLog } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const nextsite = loadFixtures('nextsite');
const { commits } = parseLog(recorded(nextsite, 'log', { scope: 'all' }));
const picturesOf = (subject) => {
  const { hash } = commits.find((commit) => commit.subject === subject);
  return parsePictures(recorded(nextsite, 'sitePictures', { hash }));
};
const pictures = (...addresses) => addresses.map((address) => ({ address, takenAt: 1_700_000_000, cut: [] }));
const numbered = (name, count) => Array.from({ length: count }, (_, index) => `/${name}${index + 1}`);
const wanted = (fields) => wantedPages({ changed: [], viewed: [], all: [], pictures: [], tried: [], ...fields });

for (const [subject, expected] of [
  ['Start the site', [['/', []], ['/pricing', []]]],
  ['Add an about page', [['/', []], ['/about', [390]], ['/pricing', []]]],
  ['Clearer prices', [['/', []], ['/pricing', []]]],
]) {
  test(`parsePictures reads the nextsite set's pictures of ${subject}`, () => {
    assert.deepEqual(picturesOf(subject).map(({ address, cut }) => [address, cut]), expected);
  });
}

test('parsePictures keeps when each picture was taken, in seconds', () => {
  assert.deepEqual(picturesOf('Start the site').map(({ takenAt }) => takenAt), [1_700_003_600, 1_700_003_660]);
});

for (const [name, reply, message] of [
  ['a reply without pictures', {}, /^parsePictures: expected a list of pictures, got undefined$/],
  ['a picture that is null', { pictures: [null] }, /^parsePictures: expected an address starting with "\/", got undefined$/],
  ['an address without its slash', { pictures: [{ address: 'about', takenAt: 1, cut: [] }] }, /expected an address starting with "\/", got "about"$/],
  ['a time that is text', { pictures: [{ address: '/', takenAt: '1', cut: [] }] }, /expected a takenAt in seconds, got "1"$/],
  ['a picture without its cut', { pictures: [{ address: '/', takenAt: 1 }] }, /expected a cut that lists widths, got undefined$/],
  ['a cut width that is text', { pictures: [{ address: '/', takenAt: 1, cut: ['390'] }] }, /expected a cut that lists widths, got \["390"\]$/],
]) {
  test(`parsePictures rejects ${name}`, () => {
    assert.throws(() => parsePictures(reply), { message });
  });
}

test('the nextsite set\'s listing of its page folders gives every page with a fixed address', () => {
  const paths = parseFiles(recorded(nextsite, 'siteFiles', { hash: commits[0].hash, folders: pageFolders('', 'next') }));

  assert.deepEqual(routeAddresses(paths, '', 'next'), ['/', '/about', '/pricing']);
});

test('parseFiles reads no files from an empty listing', () => {
  assert.deepEqual(parseFiles({ files: '' }), []);
});

for (const [name, reply, message] of [
  ['a reply without files', {}, /^parseFiles: expected files output ending in a NUL, got undefined$/],
  ['a listing cut short', { files: 'app/page.tsx\0app/lay' }, /^parseFiles: expected files output ending in a NUL, got "app\/page\.tsx/],
]) {
  test(`parseFiles rejects ${name}`, () => {
    assert.throws(() => parseFiles(reply), { message });
  });
}

for (const [name, fields, expected] of [
  ['home alone when nothing else is known', {}, ['/']],
  ['the changed pages, then home, the viewed pages and the site\'s others',
    { changed: ['/about', '/pricing'], viewed: ['/claims/7'], all: ['/', '/about', '/contact', '/pricing'] },
    ['/about', '/pricing', '/', '/claims/7', '/contact']],
  ['a changed home first', { changed: ['/', '/pricing'], all: ['/', '/about'] }, ['/', '/pricing', '/about']],
  ['a page of several groups once', { changed: ['/about'], viewed: ['/about', '/', '/pricing'], all: ['/about', '/pricing'] }, ['/about', '/', '/pricing']],
  ['nine of more than 10 changed pages, and home', { changed: numbered('p', 12) }, [...numbered('p', 9), '/']],
  ['viewed pages before the site\'s others at the limit', { viewed: numbered('v', 6), all: numbered('a', 9) }, ['/', ...numbered('v', 6), ...numbered('a', 3)]],
  ['none of a version with 10 pictures', { changed: ['/about'], pictures: pictures(...numbered('p', 10)) }, []],
  ['none of a version with more than 10 pictures', { changed: ['/about'], pictures: pictures(...numbered('p', 11)) }, []],
  ['as many as a version with pictures still lacks',
    { changed: ['/p1', '/about'], all: ['/contact', '/pricing'], pictures: pictures(...numbered('p', 8)) }, ['/about', '/']],
  ['no page already tried, and the next in its place', { changed: numbered('p', 10), tried: new Set(['/', '/p2']) },
    ['/p1', '/p3', '/p4', '/p5', '/p6', '/p7', '/p8', '/p9', '/p10']],
  ['pages that differ by their query', { viewed: ['/search?q=cat', '/search?q=dog', '/search'] }, ['/', '/search?q=cat', '/search?q=dog', '/search']],
  ['one page for addresses that differ by their fragment', { changed: ['/about'], viewed: ['/about#team', '/pricing#dogs', '/pricing'] },
    ['/about', '/', '/pricing']],
  ['one page for addresses that differ by the slash their path ends with',
    { changed: ['/about'], viewed: ['/about/', '/search/?q=cat', '/search?q=cat'] }, ['/about', '/', '/search/?q=cat']],
  ['no page whose picture a redirect filed with or without a last slash',
    { changed: ['/about'], all: ['/pricing/'], pictures: pictures('/about/', '/pricing') }, ['/']],
  ['no viewed pages from a stored value that isn\'t a list', { viewed: '/about', all: ['/pricing'] }, ['/', '/pricing']],
]) {
  test(`wantedPages gives ${name}`, () => {
    assert.deepEqual(wanted(fields), expected);
  });
}

test('viewedPages puts an address first, without its fragment and with its query', () => {
  assert.deepEqual(viewedPages(['/about'], '/claims?page=2#top'), ['/claims?page=2', '/about']);
});

test('viewedPages moves an address viewed again to the front', () => {
  assert.deepEqual(viewedPages(['/about', '/pricing', '/'], '/pricing#dogs'), ['/pricing', '/about', '/']);
});

test('viewedPages drops the oldest for an 11th address', () => {
  assert.deepEqual(viewedPages(numbered('p', 10), '/new'), ['/new', ...numbered('p', 9)]);
});

for (const stored of [undefined, null, '/about', { 0: '/about' }, ['/about', 7], ['about']]) {
  test(`viewedPages starts over from the stored value ${JSON.stringify(stored)}`, () => {
    assert.deepEqual(viewedPages(stored, '/pricing'), ['/pricing']);
  });
}

const server = { origin: 'http://localhost:3000' };
const versions = { before: { hash: 'aaaa' }, after: { hash: 'bbbb' } };

for (const [name, fields, expected] of [
  ['the live page beside the earlier version\'s pictures', { live: true, sides: { ...versions, after: server }, before: pictures('/') },
    { state: 'live', sides: { before: { pictures: 'aaaa' }, after: server } }],
  ['the live page alone when the earlier version has no pictures', { live: true, sides: { ...versions, after: server } },
    { state: 'live', sides: { before: null, after: server } }],
  ['the live page, not the version\'s own pictures', { live: true, sides: { ...versions, after: server }, after: pictures('/') },
    { state: 'live', sides: { before: null, after: server } }],
  ['both versions\' pictures', { sides: versions, before: pictures('/'), after: pictures('/') },
    { state: 'pictures', sides: { before: { pictures: 'aaaa' }, after: { pictures: 'bbbb' } } }],
  ['a version\'s pictures alone when the earlier one has none', { sides: versions, after: pictures('/') },
    { state: 'pictures', sides: { before: null, after: { pictures: 'bbbb' } } }],
  ['a first version\'s pictures alone', { sides: { before: null, after: { hash: 'bbbb' } }, after: pictures('/') },
    { state: 'pictures', sides: { before: null, after: { pictures: 'bbbb' } } }],
  ['nothing of a version without pictures, whatever the earlier one has', { sides: versions, before: pictures('/') }, { state: 'none', sides: null }],
  ['nothing of the working tree without a server', { sides: { ...versions, after: { hash: null } }, before: pictures('/') }, { state: 'none', sides: null }],
]) {
  test(`pictureSides shows ${name}`, () => {
    assert.deepEqual(pictureSides({ live: false, before: [], after: [], ...fields }), expected);
  });
}

const page = (address, reason = 'changed') => ({ path: `app${address}/page.tsx`, address, reason });
const unchanged = (address) => ({ path: null, address, reason: null });

test('picturedPages lists the changed pages, then the others with a picture on either side, Home first', () => {
  const changed = [page('/about', 'new'), page('/pricing')];

  assert.deepEqual(picturedPages(changed, pictures('/pricing', '/old'), pictures('/contact', '/about', '/')), [
    ...changed, unchanged('/'), unchanged('/contact'), unchanged('/old'),
  ]);
});

test('picturedPages lists a page pictured on both sides once', () => {
  assert.deepEqual(picturedPages([], pictures('/', '/about'), pictures('/about')), [unchanged('/'), unchanged('/about')]);
});

test('picturedPages lists a page once whether or not a slash ends its path', () => {
  const changed = [page('/pricing')];

  assert.deepEqual(picturedPages(changed, pictures('/pricing/', '/about/'), pictures('/about')), [...changed, unchanged('/about/')]);
});

test('picturedPages keeps a changed page without a picture', () => {
  assert.deepEqual(picturedPages([page('/pricing')], [], []), [page('/pricing')]);
});

for (const [name, address, taken] of [
  ['its address', '/about', '/about'],
  ['its address with a fragment', '/about#team', '/about'],
  ['the address a redirect ended at', '/pricing', '/pricing/'],
  ['its query', '/search?q=cat', '/search?q=cat'],
]) {
  test(`pictureAt finds a page's picture by ${name}`, () => {
    const kept = pictures('/', '/about', '/pricing/', '/search?q=dog', '/search?q=cat');

    assert.deepEqual(pictureAt(address, kept, new Map([[address, 'It took too long.']])), { picture: kept.find((picture) => picture.address === taken), failure: null });
  });
}

test('pictureAt gives why a page without a picture has none, when taking it failed', () => {
  const failures = new Map([['/about', 'The page took too long to load.']]);

  assert.deepEqual(pictureAt('/about/#team', pictures('/'), failures), { picture: null, failure: 'The page took too long to load.' });
  assert.deepEqual(pictureAt('/contact', pictures('/'), failures), { picture: null, failure: null });
});
