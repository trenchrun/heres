import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pictureRunner } from '../js/picture-run.js';

const ORIGIN = 'http://localhost:3000';

// a runner whose plan leaves out the addresses tried; `answers` gives a take's reply or error by address, and `current` whether the version stays
function open({ pages = ['/', '/about', '/pricing'], answers = {}, keepError = null, current = () => true } = {}) {
  const window = { hash: 'v1', pages, log: [], kept: [], failed: [], plans: 0, onTake: () => {} };
  const runner = pictureRunner({
    request: async (kind, params) => {
      if (kind === 'keepSitePicture') {
        window.log.push(`keep ${params.id}`);
        if (keepError !== null) throw keepError;
        return {};
      }
      assert.deepEqual([kind, params.hash, params.origin], ['takeSitePicture', window.hash, ORIGIN]);
      window.log.push(`take ${params.address}`);
      await window.onTake(params.address);
      const answer = answers[params.address] ?? { id: `picture of ${params.address}`, address: params.address };
      if (answer instanceof Error) throw answer;
      return answer;
    },
    plan: async () => {
      window.plans += 1;
      if (window.pages === null) return null;
      const tried = runner.tried(window.hash);
      return { hash: window.hash, origin: ORIGIN, pages: window.pages.filter((address) => !tried.includes(address)) };
    },
    isCurrent: async (hash) => {
      window.log.push('current?');
      return hash === window.hash && current(window);
    },
    onKept: (hash, address) => window.kept.push([hash, address]),
    onFailed: (hash, address, message) => window.failed.push([hash, address, message]),
  });
  return { runner, window };
}

const failure = (code, message) => Object.assign(new Error(message), { code });
const takes = ({ log }) => log.filter((entry) => entry.startsWith('take')).map((entry) => entry.slice('take '.length));

test('each page is taken, checked and kept before the next one', async () => {
  const { runner, window } = open({ pages: ['/', '/about'] });

  await runner.check();

  assert.deepEqual(window.log, ['take /', 'current?', 'keep picture of /', 'take /about', 'current?', 'keep picture of /about']);
  assert.deepEqual(window.kept, [['v1', '/'], ['v1', '/about']]);
});

test('nothing is taken when no run is due', async () => {
  const { runner, window } = open({ pages: null });

  await runner.check();

  assert.deepEqual(window.log, []);
});

test('files that change during a page end the run, and the page is neither kept nor tried', async () => {
  let checks = 0;
  const { runner, window } = open({ current: () => (checks += 1) !== 2 });

  await runner.check();

  assert.deepEqual([takes(window), window.kept], [['/', '/about'], [['v1', '/']]]);
  assert.deepEqual(runner.tried('v1'), ['/']);
});

test('a failure while files change isn\'t the version\'s', async () => {
  const { runner, window } = open({ answers: { '/': failure('pictureFailed', 'The page stopped answering.') }, current: () => false });

  await runner.check();

  assert.deepEqual([takes(window), window.failed, runner.tried('v1')], [['/'], [], []]);
});

test('a version replaced during a page ends its run, and a check meanwhile starts the new version\'s', async () => {
  const { runner, window } = open({ pages: ['/', '/about'] });
  window.onTake = () => {
    if (window.hash !== 'v1') return;
    window.hash = 'v2';
    runner.check();
  };

  await runner.check();

  assert.deepEqual(takes(window), ['/', '/', '/about']);
  assert.deepEqual(window.kept, [['v2', '/'], ['v2', '/about']]);
});

test('a page the server lacks is passed over without a failure', async () => {
  const { runner, window } = open({ answers: { '/about': { id: null, address: '/about' } } });

  await runner.check();

  assert.deepEqual([window.kept.map(([, address]) => address), window.failed], [['/', '/pricing'], []]);
});

test('a page that fails is told with its reason, and the run goes on', async () => {
  const { runner, window } = open({ answers: { '/about': failure('pictureFailed', 'The page took over 30 seconds to load.') } });

  await runner.check();

  assert.deepEqual(window.kept.map(([, address]) => address), ['/', '/pricing']);
  assert.deepEqual(window.failed, [['v1', '/about', 'The page took over 30 seconds to load.']]);
});

test('a picture that can\'t be kept is a failure of its page', async () => {
  const { runner, window } = open({ pages: ['/'], keepError: failure('gitFailed', 'The disk is full.') });

  await runner.check();

  assert.deepEqual([window.kept, window.failed], [[], [['v1', '/', 'The disk is full.']]]);
});

test('a page is tried once per version, whatever its take gave', async () => {
  const { runner, window } = open({ answers: { '/': failure('pictureFailed', 'No.'), '/about': { id: null, address: '/about' } } });
  await runner.check();
  await runner.check();
  assert.deepEqual(takes(window), ['/', '/about', '/pricing']);

  window.hash = 'v2';
  await runner.check();
  assert.deepEqual(takes(window), ['/', '/about', '/pricing', '/', '/about', '/pricing']);
});

test('a page another one led to isn\'t taken again', async () => {
  const { runner, window } = open({ pages: ['/', '/home'], answers: { '/': { id: 'p1', address: '/home' } } });

  await runner.check();

  assert.deepEqual([takes(window), window.kept], [['/'], [['v1', '/home']]]);
  assert.deepEqual(runner.tried('v1'), ['/', '/home']);
});

test('checks during a run plan once more at its end', async () => {
  const { runner, window } = open();
  window.onTake = () => {
    runner.check();
  };

  await runner.check();

  assert.deepEqual([window.plans, takes(window)], [2, ['/', '/about', '/pricing']]);
});

test('a page of a worktree the window no longer shows ends the run, untried and without a failure', async () => {
  const { runner, window } = open({ answers: { '/about': failure('worktreeHidden', 'Hidden.') } });

  await runner.check();

  assert.deepEqual([takes(window), window.failed, runner.tried('v1')], [['/', '/about'], [], ['/']]);
});

test('a check of the files that fails ends the run, and the next check starts another', async () => {
  let checks = 0;
  const { runner, window } = open({
    pages: ['/'],
    current: () => {
      checks += 1;
      if (checks === 1) throw new Error('git timed out');
      return true;
    },
  });

  await assert.rejects(runner.check(), { message: 'git timed out' });
  await runner.check();

  assert.deepEqual([takes(window), window.kept], [['/', '/'], [['v1', '/']]]);
});
