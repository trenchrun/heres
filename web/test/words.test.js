import { test } from 'node:test';
import assert from 'node:assert/strict';
import { GIT_TERMS, WORDS, fill, vocabulary } from '../js/words.js';
import { CHECK_COMMENTS } from '../js/review-message.js';

const PLACEHOLDER = /\{(\w+)\}/g;
const forms = (text) => (typeof text === 'string' ? [text] : [text.one, text.other]);
const placeholders = (text) => new Set(forms(text).flatMap((form) => [...form.matchAll(PLACEHOLDER)].map(([, name]) => name)));
const entries = (words) => Object.entries(words).flatMap(([group, texts]) => Object.entries(texts).map(([key, text]) => [`${group}.${key}`, text]));
const tools = (choices) => ({ mode: 'product', own: false, choices, on: new Set(), error: null });

test('both vocabularies hold the same groups and keys', () => {
  assert.deepEqual(Object.keys(WORDS).sort(), ['gitTerms', 'plainWords']);
  assert.deepEqual(Object.keys(WORDS.plainWords).sort(), Object.keys(WORDS.gitTerms).sort());
  for (const group of Object.keys(WORDS.gitTerms)) {
    assert.deepEqual(Object.keys(WORDS.plainWords[group]).sort(), Object.keys(WORDS.gitTerms[group]).sort(), group);
  }
});

test('every text is a string or a plural pair of strings', () => {
  for (const [name, text] of [...entries(WORDS.gitTerms), ...entries(WORDS.plainWords)]) {
    const pair = typeof text === 'object' && text !== null && Object.keys(text).sort().join() === 'one,other';
    assert.ok(typeof text === 'string' || (pair && forms(text).every((form) => typeof form === 'string')), name);
  }
});

test('each plain text is of its git-terms text\'s kind and fills from its values', () => {
  for (const [name, git] of entries(WORDS.gitTerms)) {
    const [group, key] = name.split('.');
    const plain = WORDS.plainWords[group][key];
    assert.equal(typeof plain, typeof git, name);
    for (const placeholder of placeholders(plain)) assert.ok(placeholders(git).has(placeholder), `${name} {${placeholder}}`);
  }
});

test('no plain text contains a git term', () => {
  const terms = new RegExp(`\\b(${GIT_TERMS.join('|')})\\b`, 'i');
  for (const [name, text] of entries(WORDS.plainWords)) {
    for (const form of forms(text)) assert.doesNotMatch(form.replace(PLACEHOLDER, ''), terms, name);
  }
});

test('the git terms hold every listed word in its forms', () => {
  const terms = new RegExp(`^(${GIT_TERMS.join('|')})$`, 'i');
  const words = ['commit', 'Commits', 'branch', 'branches', 'merge', 'merged', 'diff', 'diffs', 'repository', 'repositories', 'repo'];
  const more = ['uncommitted', 'worktree', 'worktrees', 'HEAD', 'hash', 'upstream', 'remote', 'remotes', 'fetch', 'fetched', 'pull', 'pulled'];
  const rest = ['stash', 'stashed', 'checkout', 'check out', 'untracked', 'staged', 'detached', 'rebase', 'ref', 'refs'];
  for (const word of [...words, ...more, ...rest]) assert.match(word, terms);
});

test('Send Review\'s notice in each vocabulary fills in the sentence that makes an agent read the review', () => {
  const sent = (words) => fill(WORDS[words].review.reviewSent, { sentence: CHECK_COMMENTS });

  assert.deepEqual([sent('gitTerms'), sent('plainWords')], [
    'Review sent. Without Heres\' hook, tell your agent: “Check my Heres comments”',
    'Comments sent. Tell Claude: “Check my Heres comments”',
  ]);
});

test('the copy notices count their comments, screenshots, pictures and images in each vocabulary', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const { messageCopied, screenshotsCopied, picturesCopied, imagesCopied } = WORDS[words].review;
    assert.deepEqual([fill(messageCopied, { count: 1 }), fill(messageCopied, { count: 3 })], [
      'Copied 1 comment as a message. Paste it where you talk to your agent.',
      'Copied 3 comments as a message. Paste it where you talk to your agent.',
    ], words);
    assert.deepEqual([fill(screenshotsCopied, { count: 1 }), fill(screenshotsCopied, { count: 2 })], [
      'Copied 1 screenshot. Paste it after the message.',
      'Copied 2 screenshots. Paste them after the message.',
    ], words);
    assert.deepEqual([fill(picturesCopied, { count: 1 }), fill(picturesCopied, { count: 2 })], [
      'Copied 1 picture. Paste it after the message.',
      'Copied 2 pictures. Paste them after the message.',
    ], words);
    assert.deepEqual([fill(imagesCopied, { count: 1 }), fill(imagesCopied, { count: 2 })], [
      'Copied 1 image. Paste it after the message.',
      'Copied 2 images. Paste them after the message.',
    ], words);
  }
});

test('the activity sentences are the same in both vocabularies', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const { changed, changedNow } = WORDS[words].plainStatus;
    assert.deepEqual([fill(changed, { place: 'website', duration: '2 min' }), fill(changedNow, { place: 'website' })], [
      'website changed 2 min ago',
      'website changed just now',
    ], words);
  }
});

test('fill fills each placeholder from the values, as they are', () => {
  assert.equal(fill('{file} has no changes in {place}.', { file: 'a {place}.txt', place: 'this version' }), 'a {place}.txt has no changes in this version.');
});

test('fill picks a plural pair\'s form by the count', () => {
  const text = { one: '{count} change', other: '{count} changes' };

  assert.deepEqual([fill(text, { count: 1 }), fill(text, { count: 0 }), fill(text, { count: 3 })], ['1 change', '0 changes', '3 changes']);
});

test('fill returns a text without placeholders unchanged', () => {
  assert.equal(fill('Copy Version ID'), 'Copy Version ID');
});

test('fill throws naming a placeholder without a value', () => {
  assert.throws(() => fill('Created {name} at {version}.', { name: 'b' }), /fill: no value for \{version\} in "Created \{name\} at \{version\}\."/);
});

test('vocabulary picks plain words while Plain words is chosen, else git terms', () => {
  assert.deepEqual(
    [vocabulary(tools({ words: 'plainWords' })), vocabulary(tools({ words: 'gitTerms' })), vocabulary(tools({}))],
    [WORDS.plainWords, WORDS.gitTerms, WORDS.gitTerms],
  );
});

test('the changes summary\'s phrases, which hold no git term, are the same in both vocabularies', () => {
  const keys = [
    'added', 'changed', 'code', 'documents', 'files', 'images', 'joined', 'moreFiles', 'moreOtherFiles', 'notebooks', 'one', 'otherFiles',
    'presentations', 'removed', 'replaced', 'separator', 'settingsFiles', 'sounds', 'tables', 'translations', 'two', 'videos',
  ];

  assert.deepEqual(Object.keys(WORDS.gitTerms.summary).sort(), keys);
  assert.deepEqual(WORDS.plainWords.summary, WORDS.gitTerms.summary);
});
