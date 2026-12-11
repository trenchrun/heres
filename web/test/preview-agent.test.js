import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../js/preview-agent.js', import.meta.url), 'utf8');

// runs the agent in a page stub; its messages are cloned out of the stub's realm
function runAgent(pathname) {
  const posted = [];
  const listeners = {};
  const listen = (type, listener) => (listeners[type] ??= []).push(listener);
  const context = {
    webkit: { messageHandlers: { heresPreview: { postMessage: (message) => posted.push(structuredClone(message)) } } },
    location: { pathname, search: '', hash: '' },
    document: { title: 'Page', addEventListener: listen },
    addEventListener: listen,
    setInterval: () => 0,
    requestAnimationFrame: () => 0,
    performance: { now: () => 0 },
  };
  context.globalThis = context;
  vm.runInNewContext(source, context);
  const fire = (type, event = {}) => (listeners[type] ?? []).forEach((listener) => listener(event));
  return { posted, fire, context };
}

test('the agent posts the location when the document loads', () => {
  const { posted, fire } = runAgent('/about/');
  fire('DOMContentLoaded');
  assert.deepEqual(posted, [{ kind: 'location', address: '/about/', title: 'Page' }]);
});

test('a page restored from the back-forward cache posts its location again', () => {
  const { posted, fire, context } = runAgent('/missing');
  fire('DOMContentLoaded');
  context.location.pathname = '/about/';
  fire('pageshow', { persisted: true });
  assert.deepEqual(posted.at(-1), { kind: 'location', address: '/about/', title: 'Page' });
  assert.equal(posted.length, 2);
});

test('a page shown after its own load posts nothing more', () => {
  const { posted, fire } = runAgent('/');
  fire('DOMContentLoaded');
  fire('pageshow', { persisted: false });
  assert.equal(posted.length, 1);
});
