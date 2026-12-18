import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compareState, contentOf, imageLayout, imageSides, parseContent, placeholderReason, resolveImage } from '../js/image-compare.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const book = loadFixtures('book');
const ID = '489faf65567ada5ab3beea01fc09b89beedfc2f8';
const change = (status, path, fields = {}) => ({ status, path, oldPath: null, ...fields });
const shown = (size, type = 'image/png') => ({ state: 'shown', type, url: `data:${type};base64,AAAA`, size });
const BASE64_PNG = /^data:image\/png;base64,iVBORw0KGgo/;

function commitChange(subject, path) {
  const { commits } = parseLog(recorded(book, 'log', { scope: 'all' }));
  const commit = commits.find((candidate) => candidate.subject === subject);
  const parent = commit.parents[0] ?? 'empty';
  const found = parseChanges(recorded(book, 'changes', { hash: commit.hash, parent })).find((entry) => entry.path === path);
  return { change: found, at: { hash: commit.hash, parent, uncommitted: false } };
}

test('a modified image\'s sides are the parent\'s and the commit\'s versions', () => {
  const { change: cover, at } = commitChange('New cover and map', 'images/cover.png');

  assert.deepEqual(imageSides(cover, at), { old: { hash: at.parent, path: 'images/cover.png' }, new: { hash: at.hash, path: 'images/cover.png' } });
});

test('an added image has no old side, and a deleted one no new side', () => {
  const added = commitChange('Start the book', 'images/cover.png');
  const deleted = commitChange('New cover and map', 'images/sketch.jpg');

  assert.deepEqual(imageSides(added.change, added.at), { old: null, new: { hash: added.at.hash, path: 'images/cover.png' } });
  assert.deepEqual(imageSides(deleted.change, deleted.at), { old: { hash: deleted.at.parent, path: 'images/sketch.jpg' }, new: null });
});

test('a renamed image\'s old side reads its old path', () => {
  const renamed = change('R', 'art/cover.png', { oldPath: 'images/cover.png' });

  assert.deepEqual(imageSides(renamed, { hash: 'b'.repeat(40), parent: 'a'.repeat(40), uncommitted: false }), {
    old: { hash: 'a'.repeat(40), path: 'images/cover.png' },
    new: { hash: 'b'.repeat(40), path: 'art/cover.png' },
  });
});

test('a parent of empty gives no old side', () => {
  assert.deepEqual(imageSides(change('M', 'a.png'), { hash: 'b'.repeat(40), parent: 'empty', uncommitted: false }).old, null);
});

test('in the uncommitted changes the new side is the working tree and the old side the parent', () => {
  const at = { hash: null, parent: 'a'.repeat(40), uncommitted: true };

  assert.deepEqual(imageSides(change('M', 'images/cover.png'), at), {
    old: { hash: 'a'.repeat(40), path: 'images/cover.png' },
    new: { hash: null, path: 'images/cover.png' },
  });
  assert.deepEqual(imageSides(change('A', 'images/harbour.png', { untracked: true }), at), { old: null, new: { hash: null, path: 'images/harbour.png' } });
  assert.deepEqual(imageSides(change('M', 'images/kept.png', { untracked: true }), at), {
    old: { hash: 'a'.repeat(40), path: 'images/kept.png' },
    new: { hash: null, path: 'images/kept.png' },
  });
  assert.deepEqual(imageSides(change('D', 'images/cover.png'), at), { old: { hash: 'a'.repeat(40), path: 'images/cover.png' }, new: null });
});

test('in a range the sides are its base and its head, or the working tree for an open end', () => {
  const [base, head] = ['a'.repeat(40), 'b'.repeat(40)];

  assert.deepEqual(imageSides(change('M', 'map.svg'), { hash: head, parent: base, uncommitted: false }), {
    old: { hash: base, path: 'map.svg' },
    new: { hash: head, path: 'map.svg' },
  });
  assert.deepEqual(imageSides(change('M', 'map.svg'), { hash: null, parent: base, uncommitted: true }).new, { hash: null, path: 'map.svg' });
});

test('parseContent reads a recorded reply at a commit into a PNG data URL with its size', () => {
  const { at } = commitChange('New cover and map', 'images/cover.png');
  const side = parseContent(recorded(book, 'content', { hash: at.hash, path: 'images/cover.png' }), 'images/cover.png');

  assert.deepEqual({ ...side, url: BASE64_PNG.test(side.url) }, { state: 'shown', type: 'image/png', url: true, size: 169 });
});

test('parseContent reads a recorded working-tree reply', () => {
  const side = parseContent(recorded(book, 'content', { path: 'images/harbour.png' }), 'images/harbour.png');

  assert.deepEqual({ ...side, url: BASE64_PNG.test(side.url) }, { state: 'shown', type: 'image/png', url: true, size: 100 });
});

test('the data URL takes the path\'s image type', () => {
  const { at } = commitChange('New cover and map', 'images/map.svg');
  const svg = parseContent(recorded(book, 'content', { hash: at.hash, path: 'images/map.svg' }), 'images/map.svg');
  const jpg = parseContent(recorded(book, 'content', { hash: at.parent, path: 'images/sketch.jpg' }), 'images/sketch.jpg');
  const upper = parseContent({ working: '3\n', content: 'AAAA' }, 'Photo.JPEG');

  assert.deepEqual(
    [svg, jpg, upper].map(({ url }) => url.slice(0, url.indexOf(',') + 1)),
    ['data:image/svg+xml;base64,', 'data:image/jpeg;base64,', 'data:image/jpeg;base64,'],
  );
});

test('an absent path reads as absent, at a commit and in the working tree', () => {
  assert.deepEqual(parseContent({ entry: '', content: '' }, 'a.png'), { state: 'absent' });
  assert.deepEqual(parseContent({ working: '', content: '' }, 'a.png'), { state: 'absent' });
});

test('a symlink, a tree and a submodule read as not regular', () => {
  for (const entry of [`120000 blob ${ID} 12\0`, `040000 tree ${ID} -\0`, `160000 commit ${ID} -\0`]) {
    assert.deepEqual(parseContent({ entry, content: '' }, 'a.png'), { state: 'notRegular' }, entry);
  }
});

test('a side over 10 MiB without content reads as too large', () => {
  assert.deepEqual(parseContent({ entry: `100644 blob ${ID} 10485761\0`, content: '' }, 'a.png'), { state: 'tooLarge', size: 10485761 });
  assert.deepEqual(parseContent({ working: '20000000\n', content: '' }, 'a.png'), { state: 'tooLarge', size: 20000000 });
});

test('an empty file reads as shown, with an empty data URL', () => {
  assert.deepEqual(parseContent({ entry: `100755 blob ${ID} 0\0`, content: '' }, 'a.gif'), {
    state: 'shown',
    type: 'image/gif',
    url: 'data:image/gif;base64,',
    size: 0,
  });
});

const malformed = [
  ['an entry without its NUL', { entry: `100644 blob ${ID} 12`, content: 'AAAA' }, /an entry of a mode, type, object id and size ending in NUL/],
  ['an entry without its size', { entry: `100644 blob ${ID}\0`, content: 'AAAA' }, /an entry of a mode/],
  ['an entry with a short id', { entry: '100644 blob 489faf 12\0', content: 'AAAA' }, /an entry of a mode/],
  ['a working output without its newline', { working: '12', content: 'AAAA' }, /a working output of a size on one line/],
  ['neither output', { content: 'AAAA' }, /an entry or working output/],
  ['a reply without content', { working: '12\n' }, /a reply with base64 content/],
  ['content that isn\'t base64', { working: '12\n', content: 'not base64!' }, /a reply with base64 content/],
  ['content for an absent path', { entry: '', content: 'AAAA' }, /no content for an absent path/],
  ['no content within the limit', { entry: `100644 blob ${ID} 12\0`, content: '' }, /the content of a 12-byte file within the limit/],
];

for (const [name, reply, message] of malformed) {
  test(`parseContent refuses ${name}`, () => {
    assert.throws(() => parseContent(reply, 'a.png'), (error) => error.message.startsWith('parseContent: expected ') && message.test(error.message));
  });
}

test('parseContent refuses a path without an image type', () => {
  assert.throws(() => parseContent({ working: '3\n', content: 'AAAA' }, 'notes.txt'), /parseContent: expected an image or SVG path, got "notes.txt"/);
});

test('contentOf reads a reply\'s base64 content into its bytes', () => {
  assert.deepEqual(contentOf({ entry: `100644 blob ${ID} 3\0`, content: 'PHA+' }), { state: 'present', bytes: new Uint8Array([60, 112, 62]) });
  assert.deepEqual(contentOf({ working: '0\n', content: '' }), { state: 'present', bytes: new Uint8Array([]) });
});

test('contentOf reads an absent, irregular or too large file as parseContent does', () => {
  assert.deepEqual(contentOf({ working: '', content: '' }), { state: 'absent' });
  assert.deepEqual(contentOf({ entry: `120000 blob ${ID} 12\0`, content: '' }), { state: 'notRegular' });
  assert.deepEqual(contentOf({ entry: `100644 blob ${ID} 10485761\0`, content: '' }), { state: 'tooLarge', size: 10485761 });
});

for (const [name, reply, message] of malformed) {
  test(`contentOf refuses ${name}`, () => {
    assert.throws(() => contentOf(reply), (error) => error.message.startsWith('contentOf: expected ') && message.test(error.message));
  });
}

test('both shown sides make a changed state', () => {
  assert.deepEqual(compareState(change('M', 'a.png'), shown(133), shown(169)), { state: 'changed', old: shown(133), new: shown(169) });
});

test('one shown side makes an added or removed state', () => {
  assert.deepEqual(compareState(change('A', 'a.png'), null, shown(100)), { state: 'added', side: shown(100) });
  assert.deepEqual(compareState(change('D', 'a.png'), shown(669), null), { state: 'removed', side: shown(669) });
});

test('an absent side counts as no side', () => {
  assert.deepEqual(compareState(change('M', 'a.png'), { state: 'absent' }, shown(100)), { state: 'added', side: shown(100) });
});

test('a side too large or not regular gives the info state with its reason', () => {
  assert.deepEqual(compareState(change('M', 'a.png'), { state: 'tooLarge', size: 20000000 }, shown(100)), { state: 'info', reason: 'tooLarge' });
  assert.deepEqual(compareState(change('T', 'a.png'), { state: 'notRegular' }, shown(100)), { state: 'info', reason: 'notRegular' });
  assert.deepEqual(compareState(change('A', 'a.png'), null, { state: 'tooLarge', size: 20000000 }), { state: 'info', reason: 'tooLarge' });
});

test('compareState throws when neither side shows', () => {
  assert.throws(
    () => compareState(change('M', 'a.png'), { state: 'absent' }, { state: 'absent' }),
    /compareState: expected a version of a\.png on either side/,
  );
});

test('the image layout preference reads blend, else side by side', () => {
  assert.equal(imageLayout('blend'), 'blend');
  assert.equal(imageLayout('sideBySide'), 'sideBySide');
  for (const value of [undefined, null, 'split', 'Blend', 1]) assert.equal(imageLayout(value), 'sideBySide', String(value));
});

test('a relative image source resolves against the document\'s folder, and a root one against the repository', () => {
  const doc = 'chapters/02-the-harbour.md';
  assert.deepEqual(resolveImage('../images/map.svg', doc), { path: 'images/map.svg' });
  assert.deepEqual(resolveImage('./art/a.png', doc), { path: 'chapters/art/a.png' });
  assert.deepEqual(resolveImage('a.png', 'README.md'), { path: 'a.png' });
  assert.deepEqual(resolveImage('/images/cover.png', doc), { path: 'images/cover.png' });
});

test('an image source drops its query and fragment and decodes percent escapes', () => {
  assert.deepEqual(resolveImage('my%20map.png?raw=1#top', 'chapters/one.md'), { path: 'chapters/my map.png' });
});

test('web image sources give their host, and other schemes aren\'t loaded', () => {
  assert.deepEqual(resolveImage('https://example.com/gull.jpg', 'a.md'), { reason: 'web', host: 'example.com' });
  assert.deepEqual(resolveImage('HTTP://Example.org:8080/a.png', 'a.md'), { reason: 'web', host: 'example.org:8080' });
  assert.deepEqual(resolveImage('//cdn.example.net/a.png', 'a.md'), { reason: 'web', host: 'cdn.example.net' });
  assert.deepEqual(resolveImage('data:image/png;base64,AAAA', 'a.md'), { reason: 'scheme' });
  assert.deepEqual(resolveImage('file:///etc/a.png', 'a.md'), { reason: 'scheme' });
});

test('a source above the repository\'s root is outside, and an empty one or one of another type has no image type', () => {
  assert.deepEqual(resolveImage('../../a.png', 'chapters/one.md'), { reason: 'outside' });
  assert.deepEqual(resolveImage('notes.txt', 'chapters/one.md'), { reason: 'type' });
  assert.deepEqual(resolveImage('', 'chapters/one.md'), { reason: 'type' });
});

test('a placeholder names a web image\'s host, a missing path, or why the image doesn\'t show, in the window\'s words', () => {
  const reasons = [
    { reason: 'web', host: 'example.com' },
    { reason: 'web', host: '' },
    { reason: 'notFound', path: 'images/gull.jpg' },
    { reason: 'type' },
    { reason: 'outside' },
    { reason: 'scheme' },
    { reason: 'tooLarge' },
    { reason: 'notRegular' },
    { reason: 'undecodable' },
    { reason: 'failed', error: 'contents not downloaded' },
  ];

  assert.deepEqual(
    reasons.map((result) => placeholderReason(result, WORDS.gitTerms)),
    [
      "Image from the web isn't loaded · example.com",
      "Image from the web isn't loaded",
      'Image not found: images/gull.jpg',
      'Not an image Heres shows',
      'Outside the repository',
      "Heres shows only the repository's images",
      'Over 10 MiB',
      'Not a regular file',
      "Heres can't show this image",
      "Couldn't load: contents not downloaded",
    ],
  );
  assert.equal(placeholderReason({ reason: 'outside' }, WORDS.plainWords), 'Outside the project folder');
});

test('placeholderReason names a picture\'s format that doesn\'t show, in both vocabularies', () => {
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(placeholderReason({ reason: 'format', format: 'EMF' }, words), "EMF pictures don't show in Heres");
  }
});

test('placeholderReason throws naming an unknown reason', () => {
  assert.throws(() => placeholderReason({ reason: 'lost' }, WORDS.gitTerms), /placeholderReason: no text for the reason "lost"/);
});
