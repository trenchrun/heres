import { test } from 'node:test';
import assert from 'node:assert/strict';
import { followTarget, navigationStep } from '../js/navigate.js';

const HEAD = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
const OLD_HEAD = 'ffee0011223344556677889900aabbccddeeff00';
const loaded = (...hashes) => (hash) => hashes.includes(hash);
const visible = () => false;
const hidden = () => true;

test('navigationStep selects a loaded, visible commit without clearing the filter', () => {
  const step = navigationStep(HEAD, { isLoaded: loaded(HEAD), scope: 'head', isFilteredOut: visible });
  assert.deepEqual(step, { kind: 'select', clearFilter: false });
});

test('navigationStep selects a loaded commit the filter hides and clears the filter', () => {
  const step = navigationStep(HEAD, { isLoaded: loaded(HEAD), scope: 'all', isFilteredOut: hidden });
  assert.deepEqual(step, { kind: 'select', clearFilter: true });
});

test('navigationStep widens a branch scope that does not load the commit', () => {
  const step = navigationStep(HEAD, { isLoaded: loaded(), scope: 'refs/heads/main', isFilteredOut: visible });
  assert.deepEqual(step, { kind: 'widen' });
});

test('navigationStep reports a commit missing from all branches', () => {
  const step = navigationStep(HEAD, { isLoaded: loaded(), scope: 'all', isFilteredOut: visible });
  assert.deepEqual(step, { kind: 'missing' });
});

test('followTarget follows nothing when disabled', () => {
  assert.equal(followTarget({ enabled: false, previousHead: OLD_HEAD, head: HEAD, isLoaded: loaded(HEAD) }), null);
});

test('followTarget follows nothing on the first load', () => {
  assert.equal(followTarget({ enabled: true, previousHead: null, head: HEAD, isLoaded: loaded(HEAD) }), null);
});

test('followTarget follows nothing when HEAD did not move', () => {
  assert.equal(followTarget({ enabled: true, previousHead: HEAD, head: HEAD, isLoaded: loaded(HEAD) }), null);
});

test('followTarget follows HEAD that moved to a loaded commit', () => {
  assert.equal(followTarget({ enabled: true, previousHead: OLD_HEAD, head: HEAD, isLoaded: loaded(HEAD, OLD_HEAD) }), HEAD);
});

test('followTarget follows nothing when HEAD moved to a commit that is not loaded', () => {
  assert.equal(followTarget({ enabled: true, previousHead: OLD_HEAD, head: HEAD, isLoaded: loaded(OLD_HEAD) }), null);
});

test('followTarget follows nothing when HEAD became unborn', () => {
  assert.equal(followTarget({ enabled: true, previousHead: OLD_HEAD, head: null, isLoaded: loaded(OLD_HEAD) }), null);
});

test('followTarget follows nothing while a range\'s combined changes show, even when HEAD moved to a loaded commit', () => {
  assert.equal(followTarget({ enabled: true, previousHead: OLD_HEAD, head: HEAD, isLoaded: loaded(HEAD, OLD_HEAD), rangeShown: true }), null);
});
