import { test } from 'node:test';
import assert from 'node:assert/strict';
import { draftName, draftWords, folderPlace } from '../js/drafts.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;

test('draftWords drops a leading worktree- and reads - and _ as spaces', () => {
  assert.deepEqual(
    [draftWords('worktree-bright-running-fox'), draftWords('new_pricing_page'), draftWords('spring-sale')],
    ['bright running fox', 'new pricing page', 'spring sale'],
  );
});

test('draftWords keeps the last / part of a name', () => {
  assert.deepEqual([draftWords('sam/feature/dark-theme'), draftWords('refs/heads/worktree-quiet-river')], ['dark theme', 'quiet river']);
});

test('draftWords keeps worktree- inside a name and a name without separators', () => {
  assert.deepEqual([draftWords('my-worktree-tools'), draftWords('footer')], ['my worktree tools', 'footer']);
});

test('draftWords returns the name itself when nothing is left', () => {
  assert.deepEqual([draftWords('worktree-'), draftWords('--'), draftWords('feature/')], ['worktree-', '--', 'feature/']);
});

test('draftName names a branch\'s draft in plain words and by its short name in git terms', () => {
  const draft = { branch: 'refs/heads/worktree-new-pricing-page', folder: null };

  assert.deepEqual([draftName(draft, plain), draftName(draft, git)], ['Draft: new pricing page', 'worktree-new-pricing-page']);
});

test('draftName keeps a branch\'s folders in git terms', () => {
  assert.equal(draftName({ branch: 'refs/heads/sam/new-footer', folder: null }, git), 'sam/new-footer');
});

test('draftName names a detached folder\'s draft by the folder, marked detached in git terms', () => {
  const draft = { branch: null, folder: 'quiet-river' };

  assert.deepEqual([draftName(draft, plain), draftName(draft, git)], ['Draft: quiet river', 'quiet-river (detached)']);
});

test('draftName prefers the branch to the folder', () => {
  assert.equal(draftName({ branch: 'refs/heads/spring-sale', folder: 'sale' }, plain), 'Draft: spring sale');
});

test('folderPlace names the main worktree by its folder in both vocabularies', () => {
  const folder = { path: '/sites/website', branch: 'refs/heads/main', main: true };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['website', 'website']);
});

test('folderPlace names a branch\'s folder by its draft', () => {
  const folder = { path: '/sites/pricing', branch: 'refs/heads/worktree-new-pricing-page', main: false };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['Draft: new pricing page', 'worktree-new-pricing-page']);
});

test('folderPlace names a detached folder by its folder\'s draft', () => {
  const folder = { path: '/sites/quiet-river', branch: null, main: false };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['Draft: quiet river', 'quiet-river (detached)']);
});
