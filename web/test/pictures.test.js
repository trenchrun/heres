import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  addedPicture, editorDiscards, markBox, markFromDrag, needsOutline, pictureFiles, samePicture, withMark, withOutline,
} from '../js/pictures.js';

const PHONE = { width: 554, height: 1200 };
const MARK = { x: 10, y: 20, width: 100, height: 40 };
const OTHER = { x: 10, y: 20, width: 100, height: 41 };
const added = (name) => addedPicture({ path: `/s/${name}.png`, ...PHONE });
const outlined = (name, rect, path) => withOutline(withMark(added(name), rect), path);
const at = (x, y) => ({ x, y });

for (const [name, start, end] of [
  ['down and right', at(20, 30), at(60, 90)],
  ['up and left', at(60, 90), at(20, 30)],
  ['down and left', at(60, 30), at(20, 90)],
  ['up and right', at(20, 90), at(60, 30)],
]) {
  test(`markFromDrag marks the area between the ends of a drag ${name}`, () => {
    assert.deepEqual(markFromDrag(start, end, PHONE, PHONE), { x: 20, y: 30, width: 40, height: 60 });
  });
}

test('markFromDrag cuts a drag past the shown box at the picture\'s edges', () => {
  assert.deepEqual(markFromDrag(at(-50, -1), at(900, 1300), PHONE, PHONE), { x: 0, y: 0, width: 554, height: 1200 });
});

for (const [name, end] of [
  ['a click', at(100, 100)],
  ['a drag under 8 px on both axes', at(107, 93)],
]) {
  test(`markFromDrag marks nothing for ${name}`, () => {
    assert.equal(markFromDrag(at(100, 100), end, PHONE, PHONE), null);
  });
}

test('markFromDrag marks nothing for a drag that stays past the shown box\'s corner', () => {
  assert.equal(markFromDrag(at(-10, -10), at(-90, -60), PHONE, PHONE), null);
});

for (const [name, end, mark] of [
  ['across', at(108, 100), { x: 100, y: 100, width: 8, height: 1 }],
  ['down', at(100, 108), { x: 100, y: 100, width: 1, height: 8 }],
]) {
  test(`markFromDrag marks a thin drag of 8 px ${name}, at least a pixel thick`, () => {
    assert.deepEqual(markFromDrag(at(100, 100), end, PHONE, PHONE), mark);
  });
}

test('markFromDrag keeps a thin drag along the far edges within the picture', () => {
  assert.deepEqual(markFromDrag(at(554, 100), at(700, 300), PHONE, PHONE), { x: 553, y: 100, width: 1, height: 200 });
  assert.deepEqual(markFromDrag(at(100, 1200), at(300, 1500), PHONE, PHONE), { x: 100, y: 1199, width: 200, height: 1 });
});

test('markFromDrag scales a drag to the pixels of a picture shown at half its size', () => {
  const mark = markFromDrag(at(20, 30), at(60, 90), { width: 277, height: 600 }, PHONE);

  assert.deepEqual(mark, { x: 40, y: 60, width: 80, height: 120 });
});

test('markFromDrag scales each axis on its own', () => {
  assert.deepEqual(markFromDrag(at(10, 10), at(30, 30), { width: 100, height: 100 }, { width: 200, height: 400 }), { x: 20, y: 40, width: 40, height: 80 });
});

test('markFromDrag takes in every pixel the drag touches', () => {
  assert.deepEqual(markFromDrag(at(10.4, 20.9), at(30.1, 40.5), PHONE, PHONE), { x: 10, y: 20, width: 21, height: 21 });
});

for (const [name, rect, box] of [
  ['the top left corner', { x: 0, y: 0, width: 50, height: 100 }, { left: 0, top: 0, width: 25, height: 25 }],
  ['the bottom right corner', { x: 150, y: 300, width: 50, height: 100 }, { left: 75, top: 75, width: 25, height: 25 }],
  ['the whole picture', { x: 0, y: 0, width: 200, height: 400 }, { left: 0, top: 0, width: 100, height: 100 }],
]) {
  test(`markBox places a mark on ${name} in percent of the picture`, () => {
    assert.deepEqual(markBox(rect, { width: 200, height: 400 }), box);
  });
}

test('addedPicture has no mark, and agents read its source', () => {
  const picture = addedPicture({ path: '/s/a.png', width: 554, height: 1200, content: 'iVBORw0KGgo=' });

  assert.deepEqual(picture, { source: '/s/a.png', width: 554, height: 1200, rect: null, path: '/s/a.png' });
});

test('withMark leaves a picture as it is for the mark it has, or none for none', () => {
  const [marked, unmarked] = [outlined('a', MARK, '/s/a-marked.png'), added('a')];

  assert.deepEqual(withMark(marked, { ...MARK }), marked);
  assert.deepEqual(withMark(unmarked, null), unmarked);
});

test('withMark with a new mark waits for its outlined copy', () => {
  assert.deepEqual(withMark(added('a'), MARK), { ...added('a'), rect: MARK, path: null });
  assert.deepEqual(withMark(outlined('a', MARK, '/s/a-marked.png'), OTHER), { ...added('a'), rect: OTHER, path: null });
});

test('withMark without a mark gives agents the source again', () => {
  assert.deepEqual(withMark(outlined('a', MARK, '/s/a-marked.png'), null), added('a'));
  assert.deepEqual(withMark(withMark(added('a'), MARK), null), added('a'));
});

test('needsOutline is true only while a mark waits for its outlined copy', () => {
  const marked = withMark(added('a'), MARK);

  assert.deepEqual([null, added('a'), marked, withOutline(marked, '/s/a-marked.png')].map(needsOutline), [false, false, true, false]);
});

for (const [name, a, b, same] of [
  ['no picture and no picture', null, null, true],
  ['a picture and none', added('a'), null, false],
  ['none and a picture', null, added('a'), false],
  ['two readings of one picture', added('a'), added('a'), true],
  ['pictures of different sources', added('a'), added('b'), false],
  ['a marked picture and the unmarked one', withMark(added('a'), MARK), added('a'), false],
  ['pictures with different marks', withMark(added('a'), MARK), withMark(added('a'), OTHER), false],
  ['a mark drawn again and the outlined one', withMark(added('a'), MARK), outlined('a', { ...MARK }, '/s/a-marked.png'), true],
]) {
  test(`samePicture is ${same} for ${name}`, () => {
    assert.equal(samePicture(a, b), same);
  });
}

test('pictureFiles lists the source, and the outlined copy once written', () => {
  assert.deepEqual(pictureFiles(null), []);
  assert.deepEqual(pictureFiles(added('a')), ['/s/a.png']);
  assert.deepEqual(pictureFiles(withMark(added('a'), MARK)), ['/s/a.png']);
  assert.deepEqual(pictureFiles(outlined('a', MARK, '/s/a-marked.png')), ['/s/a.png', '/s/a-marked.png']);
});

const kept = outlined('a', MARK, '/s/a-marked.png');
for (const [name, { before = null, after, written }, discarded] of [
  ['a new comment saved with its picture', { after: added('a'), written: ['/s/a.png'] }, []],
  ['a new comment saved with its marked picture', { after: kept, written: ['/s/a.png', '/s/a-marked.png'] }, []],
  ['a new comment saved with its second picture', { after: added('b'), written: ['/s/a.png', '/s/b.png'] }, ['/s/a.png']],
  ['a draft saved with its picture kept', { before: kept, after: kept, written: [] }, []],
  ['a draft saved with its picture replaced', { before: kept, after: added('b'), written: ['/s/b.png'] }, ['/s/a-marked.png', '/s/a.png']],
  [
    'a draft saved with its picture marked again', { before: kept, after: outlined('a', OTHER, '/s/a-again.png'), written: ['/s/a-again.png'] },
    ['/s/a-marked.png'],
  ],
  ['a draft saved with its mark cleared', { before: kept, after: added('a'), written: [] }, ['/s/a-marked.png']],
  ['a draft saved with its picture removed', { before: kept, after: null, written: [] }, ['/s/a-marked.png', '/s/a.png']],
  ['a new comment cancelled after adding two pictures', { after: null, written: ['/s/a.png', '/s/b.png'] }, ['/s/a.png', '/s/b.png']],
  ['a draft\'s edit cancelled after adding two pictures', { before: kept, after: kept, written: ['/s/b.png', '/s/c.png'] }, ['/s/b.png', '/s/c.png']],
]) {
  test(`editorDiscards for ${name} is ${discarded.length === 0 ? 'nothing' : discarded.join(' and ')}`, () => {
    assert.deepEqual(editorDiscards({ before, after, written }).toSorted(), discarded);
  });
}
