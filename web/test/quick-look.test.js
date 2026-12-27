import { test } from 'node:test';
import assert from 'node:assert/strict';
import { imageSides } from '../js/image-compare.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { previewView, readPreview } from '../js/quick-look.js';
import { loadFixtures, recorded } from './helpers.js';

const media = loadFixtures('media');

const change = (path, status = 'M') => ({ status, path, oldPath: null });
const picture = (png, size = 2048) => ({ state: 'shown', url: `data:image/png;base64,${png}`, size, caption: '2.0 KB' });
const [before, after] = [picture('b2xk'), picture('bmV3', 4096)];
const DOCUMENTS = ['launch/brief.rtf', 'old.doc', 'letter.pages', 'talk.key', 'budget.numbers'];
const OTHERS = ['art/badge.psd', 'ad.mp4', 'print/tag.stl', 'fonts/serif.ttf'];

function recordedView(subject, path) {
  const { commits } = parseLog(recorded(media, 'log', { scope: 'all' }));
  const { hash, parents } = commits.find((commit) => commit.subject === subject);
  const parent = parents[0] ?? 'empty';
  const shown = parseChanges(recorded(media, 'changes', { hash, parent })).find((entry) => entry.path === path);
  const { old, new: updated } = imageSides(shown, { hash, parent, uncommitted: false });
  return previewView(shown, ...[old, updated].map((side) => side && readPreview(recorded(media, 'filePreview', side))));
}

test('readPreview reads a drawn picture into its data URL, with the file\'s size as its caption', () => {
  assert.deepEqual(readPreview({ state: 'drawn', png: 'iVBORw0K', width: 480, height: 320, size: 460_840, working: '460840\n' }), {
    state: 'shown',
    url: 'data:image/png;base64,iVBORw0K',
    size: 460_840,
    caption: '450.0 KB',
  });
});

test('readPreview reads each state without a picture, with the size when the file has one', () => {
  for (const state of ['noPicture', 'tookTooLong', 'tooLarge']) assert.deepEqual(readPreview({ state, size: 19, working: '19\n' }), { state, size: 19 });
  for (const state of ['absent', 'notRegular']) assert.deepEqual(readPreview({ state, working: '' }), { state });
});

test('readPreview throws naming what was expected for each malformed field', () => {
  const drawn = (fields) => ({ state: 'drawn', png: 'iVBORw0K', width: 480, height: 320, size: 12, ...fields });
  const cases = [
    [null, /readPreview: expected an object, got null/],
    [{ state: 'pages' }, /expected a state of drawn, noPicture, tookTooLong, tooLarge, absent, notRegular, got "pages"/],
    [{ png: 'iVBORw0K' }, /expected a state of drawn/],
    [drawn({ png: undefined }), /expected png to be a picture in base64/],
    [drawn({ png: '' }), /expected png to be a picture in base64/],
    [drawn({ png: '"><script>' }), /expected png to be a picture in base64/],
    [drawn({ size: undefined }), /expected size to be a whole number of bytes, got undefined/],
    [drawn({ size: -1 }), /expected size to be a whole number of bytes, got -1/],
    [{ state: 'tooLarge', size: '12' }, /expected size to be a whole number of bytes, got "12"/],
  ];
  for (const [reply, message] of cases) assert.throws(() => readPreview(reply), message);
});

test('a changed document, deck or sheet compares its pictures, saying they show the first page only', () => {
  for (const path of DOCUMENTS) {
    assert.deepEqual(previewView(change(path), before, after), {
      kind: 'image',
      compare: { state: 'changed', old: before, new: after },
      quickLook: 'firstPage',
    }, path);
  }
});

test('a changed document whose pictures are equal says that its first pages look the same', () => {
  for (const path of DOCUMENTS) assert.equal(previewView(change(path), before, picture('b2xk', 4096)).quickLook, 'sameFirstPage', path);
});

test('changed artwork, video, models and fonts compare without a line, or say that the pictures look the same', () => {
  for (const path of OTHERS) {
    assert.deepEqual(previewView(change(path), before, after), {
      kind: 'image',
      compare: { state: 'changed', old: before, new: after },
      quickLook: null,
    }, path);
    assert.equal(previewView(change(path), before, picture('b2xk', 4096)).quickLook, 'samePicture', path);
  }
});

test('an added or removed file shows alone, a document with the first page\'s line', () => {
  assert.deepEqual(previewView(change('old.doc', 'A'), null, after), { kind: 'image', compare: { state: 'added', side: after }, quickLook: 'firstPage' });
  assert.deepEqual(previewView(change('old.doc', 'D'), before, null), { kind: 'image', compare: { state: 'removed', side: before }, quickLook: 'firstPage' });
  assert.deepEqual(previewView(change('ad.mp4', 'A'), null, after), { kind: 'image', compare: { state: 'added', side: after }, quickLook: null });
  assert.deepEqual(previewView(change('ad.mp4', 'D'), before, null), { kind: 'image', compare: { state: 'removed', side: before }, quickLook: null });
});

test('a side that is gone counts as one the change lacks', () => {
  assert.deepEqual(previewView(change('ad.mp4'), before, { state: 'absent' }).compare, { state: 'removed', side: before });
});

test('a side without a picture shows the lines with its reason, whichever side it is', () => {
  for (const reason of ['tooLarge', 'notRegular', 'tookTooLong', 'noPicture']) {
    const side = { state: reason, size: 19 };
    assert.deepEqual(previewView(change('art/logo.sketch'), side, after), { kind: 'lines', quickLook: reason }, `old ${reason}`);
    assert.deepEqual(previewView(change('art/logo.sketch'), before, side), { kind: 'lines', quickLook: reason }, `new ${reason}`);
    assert.deepEqual(previewView(change('art/logo.sketch', 'A'), null, side), { kind: 'lines', quickLook: reason }, `added ${reason}`);
  }
});

test('sides with different reasons show the first of too large, not a regular file, took too long and no picture', () => {
  const order = ['tooLarge', 'notRegular', 'tookTooLong', 'noPicture'];
  order.slice(1).forEach((later, at) => {
    const [first, second] = [{ state: order[at], size: 1 }, { state: later, size: 1 }];
    assert.equal(previewView(change('launch/brief.rtf'), first, second).quickLook, order[at]);
    assert.equal(previewView(change('launch/brief.rtf'), second, first).quickLook, order[at]);
  });
});

test('the recorded launch material shows a changed first page, an equal one, equal pictures, a comparison and a file without a picture', () => {
  const shown = (subject, path) => {
    const { kind, compare, quickLook } = recordedView(subject, path);
    return [kind, compare?.state ?? null, quickLook];
  };

  assert.deepEqual(shown('Cover cats up to 15', 'launch/brief.rtf'), ['image', 'changed', 'firstPage']);
  assert.deepEqual(shown('Pay claims within 5 days', 'launch/terms.rtf'), ['image', 'changed', 'sameFirstPage']);
  assert.deepEqual(shown('Credit the badge\'s artist', 'art/badge.psd'), ['image', 'changed', 'samePicture']);
  assert.deepEqual(shown('Bigger badge', 'art/badge.psd'), ['image', 'changed', null]);
  assert.deepEqual(shown('Bigger badge', 'art/logo.sketch'), ['lines', null, 'noPicture']);
  assert.deepEqual(shown('Add the launch material', 'print/tag.stl'), ['image', 'added', null]);
  assert.deepEqual(shown('Drop the pet tag', 'print/tag.stl'), ['image', 'removed', null]);
});
