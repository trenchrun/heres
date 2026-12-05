import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DEFAULT_COLUMNS, columnWidths, dragBorder, storedColumns } from '../js/log-columns.js';

const WIDE = 1000;

test('storedColumns gives the defaults without a stored value', () => {
  assert.deepEqual(storedColumns(undefined), DEFAULT_COLUMNS);
  assert.deepEqual(storedColumns(null), DEFAULT_COLUMNS);
});

test('storedColumns replaces string, NaN, infinite, zero and negative widths by their defaults', () => {
  assert.deepEqual(storedColumns({ author: '200', date: Number.NaN, hash: -5 }), { author: 160, date: 136, hash: 74 });
  assert.deepEqual(storedColumns({ author: Infinity, date: 0, hash: 80 }), { author: 160, date: 136, hash: 80 });
});

test('storedColumns raises a width under its column minimum to it', () => {
  assert.deepEqual(storedColumns({ author: 10, date: 70, hash: 47 }), { author: 48, date: 70, hash: 48 });
});

test('storedColumns keeps valid widths', () => {
  assert.deepEqual(storedColumns({ author: 200, date: 100, hash: 60 }), { author: 200, date: 100, hash: 60 });
});

test('columnWidths keeps the default widths at a wide width', () => {
  assert.deepEqual(columnWidths(DEFAULT_COLUMNS, WIDE), { subject: 630, author: 160, date: 136, hash: 74 });
});

test('columnWidths gives Subject what the fixed columns leave', () => {
  assert.deepEqual(columnWidths({ author: 200, date: 100, hash: 60 }, 600), { subject: 240, author: 200, date: 100, hash: 60 });
});

test('columnWidths shrinks the fixed columns in proportion until Subject reaches its minimum', () => {
  assert.deepEqual(columnWidths({ author: 200, date: 200, hash: 100 }, 370), { subject: 120, author: 100, date: 100, hash: 50 });
});

test('columnWidths stops each shrinking column at its minimum while the others take the rest', () => {
  assert.deepEqual(columnWidths({ author: 300, date: 64, hash: 100 }, 352), { subject: 120, author: 120, date: 64, hash: 48 });
});

test('columnWidths puts every column at its minimum when the minimums do not fit', () => {
  const minimums = { subject: 120, author: 48, date: 64, hash: 48 };

  assert.deepEqual(columnWidths(DEFAULT_COLUMNS, 280), minimums);
  assert.deepEqual(columnWidths(DEFAULT_COLUMNS, 200), minimums);
});

test('dragBorder moves border 0 by narrowing or widening Author against Subject', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 0, 30), { author: 130, date: 136, hash: 74 });
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 0, -30), { author: 190, date: 136, hash: 74 });
});

test('dragBorder moves border 1 between Author and Date', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 1, 20), { author: 180, date: 116, hash: 74 });
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 1, -20), { author: 140, date: 156, hash: 74 });
});

test('dragBorder moves border 2 between Date and Hash', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 2, 10), { author: 160, date: 146, hash: 64 });
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 2, -10), { author: 160, date: 126, hash: 84 });
});

test('dragBorder stops at the right column minimum', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 1, 200), { author: 232, date: 64, hash: 74 });
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 0, 500), { author: 48, date: 136, hash: 74 });
});

test('dragBorder stops at the left column minimum', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 2, -200), { author: 160, date: 64, hash: 146 });
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, WIDE, 1, -200), { author: 48, date: 248, hash: 74 });
});

test('dragBorder stops border 0 at Subject minimum', () => {
  assert.deepEqual(dragBorder(DEFAULT_COLUMNS, 600, 0, -500), { author: 270, date: 136, hash: 74 });
});

test('dragBorder starts from the shrunk widths shown and stores them', () => {
  assert.deepEqual(dragBorder({ author: 200, date: 200, hash: 100 }, 370, 1, 10), { author: 110, date: 90, hash: 50 });
});
