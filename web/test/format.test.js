import { test } from 'node:test';
import assert from 'node:assert/strict';
import { formatDate } from '../js/format.js';

const utc = { locale: 'en-US', timeZone: 'UTC' };
const now = Date.UTC(2023, 10, 14, 15, 0);
const seconds = (...parts) => Date.UTC(...parts) / 1000;

test('formatDate shows a time on the same day as Today', () => {
  assert.equal(formatDate(seconds(2023, 10, 14, 9, 5), now, utc), 'Today 09:05');
});

test('formatDate shows a time on the day before as Yesterday', () => {
  assert.equal(formatDate(seconds(2023, 10, 13, 23, 59), now, utc), 'Yesterday 23:59');
});

test('formatDate shows a time two days before as the short date and time', () => {
  assert.match(formatDate(seconds(2023, 10, 12, 22, 15), now, utc), /^11\/12\/23, 10:15\sPM$/);
});

test('formatDate counts a time just after midnight as that day', () => {
  assert.equal(formatDate(seconds(2023, 10, 14, 0, 1), now, utc), 'Today 00:01');
});

test('formatDate counts the last day of the previous month as Yesterday', () => {
  assert.equal(formatDate(seconds(2024, 1, 29, 18, 0), Date.UTC(2024, 2, 1, 10, 0), utc), 'Yesterday 18:00');
});

test('formatDate computes days in the given time zone', () => {
  const lateEvening = Date.UTC(2023, 10, 14, 3, 0);

  assert.equal(formatDate(seconds(2023, 10, 13, 14, 0), lateEvening, { locale: 'en-US', timeZone: 'America/New_York' }), 'Today 09:00');
});
