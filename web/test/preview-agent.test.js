import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../js/preview-agent.js', import.meta.url), 'utf8');

class FakeNode {
  constructor() {
    this.childNodes = [];
    this.parentNode = null;
    this.listeners = {};
  }

  get parentElement() {
    return this.parentNode instanceof FakeElement ? this.parentNode : null;
  }

  get isConnected() {
    let node = this;
    while (node.parentNode !== null) node = node.parentNode;
    return node.isDocument === true;
  }

  appendChild(child) {
    child.remove();
    child.parentNode = this;
    this.childNodes.push(child);
    return child;
  }

  append(...children) {
    for (const child of children) this.appendChild(child);
  }

  replaceChildren(...children) {
    for (const child of [...this.childNodes]) child.remove();
    this.append(...children);
  }

  remove() {
    if (this.parentNode === null) return;
    this.parentNode.childNodes.splice(this.parentNode.childNodes.indexOf(this), 1);
    this.parentNode = null;
  }

  addEventListener(type, listener) {
    (this.listeners[type] ??= []).push(listener);
  }
}

class FakeText extends FakeNode {
  nodeType = 3;

  constructor(data) {
    super();
    this.data = data;
  }

  get textContent() {
    return this.data;
  }
}

class FakeElement extends FakeNode {
  nodeType = 1;
  style = {};
  className = '';
  hidden = false;
  box = { left: 0, top: 0, width: 0, height: 0 };

  constructor(tag, attributes = {}, children = []) {
    super();
    this.localName = tag;
    this.attributes = { ...attributes };
    for (const child of children) this.appendChild(typeof child === 'string' ? new FakeText(child) : child);
  }

  at(top, left = 10) {
    this.box = { left, top, width: 200, height: 30 };
    return this;
  }

  get children() {
    return this.childNodes.filter((node) => node.nodeType === 1);
  }

  get textContent() {
    return this.childNodes.map((node) => node.textContent).join('');
  }

  set textContent(text) {
    this.replaceChildren(new FakeText(text));
  }

  get outerHTML() {
    const attributes = Object.entries(this.attributes).map(([name, value]) => ` ${name}="${value}"`);
    const inner = this.childNodes.map((node) => (node.nodeType === 3 ? node.data : node.outerHTML)).join('');
    return `<${this.localName}${attributes.join('')}>${inner}</${this.localName}>`;
  }

  getAttribute(name) {
    return this.attributes[name] ?? null;
  }

  setAttribute(name, value) {
    this.attributes[name] = value;
  }

  getBoundingClientRect() {
    return this.box;
  }

  attachShadow() {
    this.shadow = new FakeNode();
    return this.shadow;
  }
}

const h = (tag, attributes, ...children) => new FakeElement(tag, attributes, children);

class FakeRange {
  setStart(node, offset) {
    this.start = [node, offset];
  }

  setEnd() {}

  getBoundingClientRect() {
    const [node, offset] = this.start;
    const box = node.parentNode.box;
    return { left: box.left + offset, top: box.top + offset, width: 8, height: 16 };
  }
}

function elements(root) {
  return [root, ...root.children.flatMap(elements)];
}

function matchesPath(element, steps) {
  if (element === null || steps.length === 0) return steps.length === 0;
  const step = steps.at(-1);
  const [, tag, id, nth] = /^([a-z0-9-]+)(?:#(.+)|:nth-of-type\((\d+)\))?$/.exec(step) ?? [];
  if (tag !== element.localName) return false;
  if (id !== undefined && element.getAttribute('id') !== id) return false;
  if (nth !== undefined) {
    const siblings = element.parentElement?.children.filter((sibling) => sibling.localName === tag) ?? [element];
    if (siblings.indexOf(element) + 1 !== Number(nth)) return false;
  }
  return steps.length === 1 || matchesPath(element.parentElement, steps.slice(0, -1));
}

function fakeDocument(body, listen) {
  const document = new FakeNode();
  document.isDocument = true;
  document.appendChild(h('html', {}, h('head', {}), body));
  Object.assign(document, {
    title: 'Page',
    body,
    addEventListener: listen,
    createElement: (tag) => new FakeElement(tag),
    createRange: () => new FakeRange(),
    getElementsByTagName: (tag) => elements(document.documentElement).filter((element) => tag === '*' || element.localName === tag),
    querySelector: (path) => elements(document.documentElement).find((element) => matchesPath(element, path.split(' > '))) ?? null,
  });
  Object.defineProperty(document, 'documentElement', { get: () => document.childNodes[0] ?? null });
  return document;
}

// runs the agent in a page stub with a fake clock; its messages are cloned out of the stub's realm
function runAgent(pathname = '/', body = h('body', {})) {
  const posted = [];
  const listeners = {};
  const listen = (type, listener) => (listeners[type] ??= []).push(listener);
  let now = 0;
  let timers = [];
  const observers = [];
  const scrolls = [];
  const context = {
    webkit: { messageHandlers: { heresPreview: { postMessage: (message) => posted.push(structuredClone(message)) } } },
    location: { pathname, search: '', hash: '' },
    document: fakeDocument(body, listen),
    addEventListener: listen,
    setInterval: () => 0,
    setTimeout: (run, delay) => {
      const timer = { run, at: now + delay };
      timers.push(timer);
      return timer;
    },
    clearTimeout: (timer) => {
      timers = timers.filter((pending) => pending !== timer);
    },
    requestAnimationFrame: () => 0,
    performance: { now: () => now },
    MutationObserver: class {
      constructor(callback) {
        this.callback = callback;
        observers.push(this);
      }

      observe() {}
    },
    CSS: { escape: (text) => text.replace(/[^\w-]/g, (character) => `\\${character}`) },
    getSelection: () => null,
    scrollX: 0,
    scrollY: 0,
    innerHeight: 600,
    window: { scrollTo: (options) => scrolls.push(structuredClone(options)) },
  };
  context.globalThis = context;
  vm.runInNewContext(source, context);
  const fire = (type, event = {}) => (listeners[type] ?? []).forEach((listener) => listener(event));
  const advance = (ms) => {
    now += ms;
    const due = timers.filter((timer) => timer.at <= now);
    timers = timers.filter((timer) => timer.at > now);
    for (const timer of due) timer.run();
  };
  const mutate = (target) => observers.forEach((observer) => observer.callback([{ target }]));
  return { posted, fire, context, advance, mutate, scrolls, agent: () => context.heresPreview };
}

function pointerEvent(target) {
  const event = { target, prevented: false, stopped: false };
  event.preventDefault = () => (event.prevented = true);
  event.stopImmediatePropagation = () => (event.stopped = true);
  event.stopPropagation = () => (event.stopped = true);
  return event;
}

function selectionOf(text, container, box = { left: 10, top: 20, width: 30, height: 40 }) {
  return {
    rangeCount: 1,
    isCollapsed: false,
    toString: () => text,
    getRangeAt: () => ({ commonAncestorContainer: container, getBoundingClientRect: () => box }),
  };
}

const kinds = (posted, kind) => posted.filter((message) => message.kind === kind);

function overlayOf(context) {
  return context.document.documentElement.children.find((element) => element.localName === 'heres-preview-overlay');
}

test('the agent posts the location when the document loads', () => {
  const { posted, fire } = runAgent('/about/');
  fire('DOMContentLoaded');
  assert.deepEqual(posted, [{ kind: 'location', address: '/about/', title: 'Page', updatesItself: false }]);
});

for (const [name, script, updatesItself, text = ''] of [
  ['Vite\'s script', { type: 'module', src: '/@vite/client' }, true],
  ['Vite\'s script under a base path', { type: 'module', src: '/_nuxt/@vite/client' }, true],
  ['Vite\'s script at a full address', { src: 'http://localhost:5173/@vite/client?t=1' }, true],
  ['Next.js\' script', { src: '/_next/static/chunks/main-app.js?v=1', async: '' }, true],
  ['a script of its own', { src: '/js/site.js' }, false],
  ['a script whose query mentions Vite\'s', { src: '/js/site.js?from=/@vite/client' }, false],
  ['a script whose query mentions Next.js\'', { src: '/js/site.js?from=/_next/static/a.js' }, false],
  ['SvelteKit\'s inline script of its dev server', {}, true, '__sveltekit_dev = { base: "" }; import("/@fs/kit/entry.js")'],
  ['SvelteKit\'s inline script of a build', {}, false, '__sveltekit_1x7abc = { base: "" }; import("/_app/entry.js")'],
]) {
  test(`a page with ${name} ${updatesItself ? 'updates' : 'doesn\'t update'} itself`, () => {
    const { posted, fire } = runAgent('/', h('body', {}, h('script', script, text)));
    fire('DOMContentLoaded');
    assert.equal(kinds(posted, 'location').at(-1).updatesItself, updatesItself);
  });
}

test('a page restored from the back-forward cache posts its location again', () => {
  const { posted, fire, context } = runAgent('/missing');
  fire('DOMContentLoaded');
  context.location.pathname = '/about/';
  fire('pageshow', { persisted: true });
  assert.deepEqual(posted.at(-1), { kind: 'location', address: '/about/', title: 'Page', updatesItself: false });
  assert.equal(posted.length, 2);
});

test('a page shown after its own load posts nothing more', () => {
  const { posted, fire } = runAgent('/');
  fire('DOMContentLoaded');
  fire('pageshow', { persisted: false });
  assert.equal(posted.length, 1);
});

test('a selection is posted 150 ms after it settles, with its text, box and element', () => {
  const paragraph = h('p', { class: 'lead' }, 'Care   for\nevery paw');
  const { posted, fire, context, advance } = runAgent('/', h('body', {}, h('main', { id: 'content' }, h('p', {}, 'Intro'), paragraph)));
  context.getSelection = () => selectionOf('  for\nevery ', paragraph.childNodes[0]);
  fire('selectionchange');
  advance(100);
  fire('selectionchange');
  advance(149);
  assert.deepEqual(kinds(posted, 'selection'), []);

  advance(1);

  assert.deepEqual(kinds(posted, 'selection'), [
    {
      kind: 'selection',
      quote: 'for every',
      rect: { x: 10, y: 20, width: 30, height: 40 },
      element: {
        tag: 'p',
        index: 1,
        id: null,
        classes: 'lead',
        path: 'main#content > p:nth-of-type(2)',
        html: '<p class="lead">Care for every paw</p>',
      },
    },
  ]);
});

test('a selection shown is posted again with its new box once the page has scrolled or resized', () => {
  const paragraph = h('p', {}, 'Care for every paw');
  const { posted, fire, context, advance } = runAgent('/', h('body', {}, paragraph));
  let box = { left: 10, top: 20, width: 30, height: 40 };
  context.getSelection = () => selectionOf('every paw', paragraph.childNodes[0], box);
  fire('selectionchange');
  advance(150);
  box = { ...box, top: -280 };
  fire('scroll');
  advance(150);
  box = { ...box, left: 5 };
  fire('resize');
  advance(150);

  assert.deepEqual(
    kinds(posted, 'selection').map((message) => message.rect),
    [{ x: 10, y: 20, width: 30, height: 40 }, { x: 10, y: -280, width: 30, height: 40 }, { x: 5, y: -280, width: 30, height: 40 }],
  );
});

test('a page without a selection posts none as it scrolls', () => {
  const { posted, fire, advance } = runAgent('/', h('body', {}, h('p', {}, 'Care for every paw')));
  fire('scroll');
  fire('resize');
  advance(150);

  assert.deepEqual(kinds(posted, 'selection'), []);
});

test('a selection that empties is posted as null once', () => {
  const paragraph = h('p', {}, 'Care for every paw');
  const { posted, fire, context, advance } = runAgent('/', h('body', {}, paragraph));
  context.getSelection = () => selectionOf('every paw', paragraph.childNodes[0]);
  fire('selectionchange');
  advance(150);
  context.getSelection = () => ({ rangeCount: 0, isCollapsed: true, toString: () => '' });
  fire('selectionchange');
  advance(150);
  fire('selectionchange');
  advance(150);

  assert.deepEqual(
    kinds(posted, 'selection').map((message) => message.quote),
    ['every paw', null],
  );
});

test('an id shared by two elements takes nth-of-type steps up to html', () => {
  const target = h('span', { id: 'twin' }, 'b');
  const { posted, fire, agent } = runAgent('/', h('body', {}, h('div', {}, h('span', { id: 'twin' }, 'a')), h('div', {}, target)));
  agent().setPinMode(true);
  fire('click', pointerEvent(target));

  assert.equal(kinds(posted, 'pin')[0].element.path, 'body:nth-of-type(1) > div:nth-of-type(2) > span:nth-of-type(1)');
});

test('a path over 500 code units keeps the steps nearest the element that fit', () => {
  let target = h('section', {}, 'deep');
  let body = target;
  for (let depth = 0; depth < 30; depth++) body = h('section', {}, body);
  const { posted, fire, agent } = runAgent('/', h('body', {}, body));
  agent().setPinMode(true);
  fire('click', pointerEvent(target));

  assert.equal(kinds(posted, 'pin')[0].element.path, Array(20).fill('section:nth-of-type(1)').join(' > '));
});

test('a click in pin mode is prevented, stopped and posted as a pin, and ends pin mode', () => {
  const heading = h('h1', { id: 'title' }, 'Care for ', h('em', {}, 'every'), ' paw').at(100);
  const { posted, fire, agent } = runAgent('/', h('body', {}, heading));
  fire('DOMContentLoaded');
  agent().setPinMode(true);
  const press = pointerEvent(heading.childNodes[1]);
  fire('pointerdown', press);
  const click = pointerEvent(heading);
  fire('click', click);
  const after = pointerEvent(heading);
  fire('click', after);

  assert.deepEqual([press.prevented, press.stopped, click.prevented, click.stopped], [true, true, true, true]);
  assert.deepEqual(kinds(posted, 'pin'), [
    {
      kind: 'pin',
      quote: 'Care for every paw',
      rect: { x: 10, y: 100, width: 200, height: 30 },
      element: { tag: 'h1', index: 0, id: 'title', classes: null, path: 'h1#title', html: '<h1 id="title">Care for <em>every</em> paw</h1>' },
    },
  ]);
  assert.deepEqual([after.prevented, after.stopped], [false, false]);
});

test('an element without text is pinned without a quote', () => {
  const image = h('img', { src: 'cat.png' });
  const { posted, fire, agent } = runAgent('/', h('body', {}, image));
  agent().setPinMode(true);
  fire('click', pointerEvent(image));

  assert.equal(kinds(posted, 'pin')[0].quote, null);
});

test('nothing is stopped outside pin mode', () => {
  const heading = h('h1', {}, 'Care');
  const { posted, fire } = runAgent('/', h('body', {}, heading));
  const click = pointerEvent(heading);
  fire('click', click);
  const key = Object.assign(pointerEvent(heading), { key: 'Escape' });
  fire('keydown', key);

  assert.deepEqual([click.prevented, click.stopped, key.prevented, key.stopped], [false, false, false, false]);
  assert.deepEqual(kinds(posted, 'pin'), []);
});

test('Esc in pin mode ends it and posts pinModeEnded', () => {
  const heading = h('h1', {}, 'Care');
  const { posted, fire, agent } = runAgent('/', h('body', {}, heading));
  agent().setPinMode(true);
  const key = Object.assign(pointerEvent(heading), { key: 'Escape' });
  fire('keydown', key);
  const click = pointerEvent(heading);
  fire('click', click);

  assert.deepEqual(kinds(posted, 'pinModeEnded'), [{ kind: 'pinModeEnded' }]);
  assert.equal(key.stopped, true);
  assert.equal(click.prevented, false);
});

function pinsPage() {
  const heading = h('h1', {}, 'Care for every paw').at(100);
  const twin = h('h1', { class: 'moved' }, 'Care for every paw').at(300);
  const lead = h('p', {}, 'We look after cats and dogs.').at(400);
  const { posted, fire, context, advance, mutate, scrolls, agent } = runAgent('/', h('body', {}, heading, h('main', {}, twin, lead)));
  fire('DOMContentLoaded');
  return { posted, context, advance, mutate, scrolls, agent, heading, twin, lead };
}

const headingPath = 'body:nth-of-type(1) > h1:nth-of-type(1)';

test('a pin is found by its path and HTML', () => {
  const { posted, agent } = pinsPage();
  agent().showPins([{ key: 1, number: 1, quote: 'Care for every paw', element: { path: headingPath, html: '<h1>Care for every paw</h1>' }, current: true }]);

  assert.deepEqual(kinds(posted, 'pins'), [{ kind: 'pins', pins: [{ key: 1, found: true, top: 100 }] }]);
});

test('a pin whose HTML changed is found by its tag and text', () => {
  const { posted, agent } = pinsPage();
  const element = { path: 'main:nth-of-type(1) > p:nth-of-type(1)', html: '<h1 class="old">Care for every paw</h1>' };
  agent().showPins([{ key: 2, number: 2, quote: 'Care for every paw', element, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 2, found: true, top: 100 }]);
});

test('a pin whose element and text are gone is not found', () => {
  const { posted, agent } = pinsPage();
  agent().showPins([
    { key: 3, number: 3, quote: 'Adopt a hamster', element: { path: headingPath, html: '<h1>Adopt a hamster</h1>' }, current: false },
    { key: 4, number: 4, element: { path: 'main:nth-of-type(1) > img:nth-of-type(1)', html: '<img src="cat.png">' }, current: false },
  ]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [
    { key: 3, found: false, top: 0 },
    { key: 4, found: false, top: 0 },
  ]);
});

test('a selected text is found at its quote inside its element', () => {
  const { posted, agent } = pinsPage();
  agent().showPins([{ key: 5, number: 1, quote: 'every paw', element: { path: headingPath, html: '<h1>Care for every paw</h1>' }, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 5, found: true, top: 100 + 'Care for '.length }]);
});

test('a selected text whose element is gone is found elsewhere on the page', () => {
  const { posted, agent } = pinsPage();
  const element = { path: 'main:nth-of-type(1) > p:nth-of-type(2)', html: '<p>Old text</p>' };
  agent().showPins([{ key: 6, number: 1, quote: 'cats and…', element, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 6, found: true, top: 400 + 'We look after '.length }]);
});

test('a selected text across blocks is found where the page has no space between them', () => {
  const first = h('p', {}, 'One').at(200);
  const block = h('div', {}, h('p', {}, 'Intro').at(170), first, h('p', {}, 'Two').at(230));
  const { posted, fire, agent } = runAgent('/', h('body', {}, block));
  fire('DOMContentLoaded');
  const element = { path: 'body:nth-of-type(1) > div:nth-of-type(1)', html: '<div><p>Intro</p><p>One</p><p>Old</p></div>' };
  agent().showPins([{ key: 8, number: 1, quote: 'One Two', element, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 8, found: true, top: 200 }]);
});

test('a pin whose HTML changed is found by its tag and text where the page has no space between its blocks', () => {
  const card = h('section', {}, h('h2', {}, 'Cats'), h('p', {}, 'and dogs')).at(250);
  const { posted, fire, agent } = runAgent('/', h('body', {}, card));
  fire('DOMContentLoaded');
  const element = { path: 'body:nth-of-type(1) > section:nth-of-type(2)', html: '<section class="old"><h2>Cats</h2> <p>and dogs</p></section>' };
  agent().showPins([{ key: 9, number: 1, quote: 'Cats and dogs', element, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 9, found: true, top: 250 }]);
});

test('a selected text found nowhere is not found', () => {
  const { posted, agent } = pinsPage();
  agent().showPins([{ key: 7, number: 1, quote: 'hamsters', element: { path: headingPath, html: '<h1>x</h1>' }, current: false }]);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 7, found: false, top: 0 }]);
});

test('pins are posted only when what was found changed', () => {
  const { posted, agent, mutate, advance, heading, context } = pinsPage();
  const pins = [{ key: 1, number: 1, quote: 'Care for every paw', element: { path: headingPath, html: '<h1>Care for every paw</h1>' }, current: true }];
  agent().showPins(pins);
  agent().showPins(pins);
  mutate(context.document.body);
  advance(500);
  assert.equal(kinds(posted, 'pins').length, 1);

  heading.at(150);
  mutate(context.document.body);
  advance(499);
  assert.equal(kinds(posted, 'pins').length, 1);
  advance(1);

  assert.deepEqual(kinds(posted, 'pins').at(-1).pins, [{ key: 1, found: true, top: 150 }]);
});

test('a click on a pin posts its key and is stopped there', () => {
  const { posted, agent, context } = pinsPage();
  agent().showPins([{ key: 1, number: 1, quote: 'Care for every paw', element: { path: headingPath, html: '<h1>Care for every paw</h1>' }, current: true }]);
  const [, , layer] = overlayOf(context).shadow.childNodes;
  const click = pointerEvent(layer.childNodes[0]);
  layer.childNodes[0].listeners.click.forEach((listener) => listener(click));

  assert.deepEqual(kinds(posted, 'pinClicked'), [{ kind: 'pinClicked', key: 1 }]);
  assert.equal(click.stopped, true);
});

test('revealing a found pin scrolls its top to the middle of the view', () => {
  const { agent, scrolls, lead } = pinsPage();
  lead.at(1000);
  agent().showPins([{ key: 8, number: 1, quote: 'cats', element: { path: 'x', html: '<p>x</p>' }, current: true }]);
  agent().revealPin(8);
  agent().revealPin(9);

  assert.deepEqual(scrolls, [{ left: 0, top: 1000 + 'We look after '.length - 300, behavior: 'instant' }]);
});

test('the overlay is appended again after the page removes it', () => {
  const { context, mutate, advance } = pinsPage();
  const overlay = overlayOf(context);
  overlay.remove();
  mutate(context.document.documentElement);
  advance(500);

  assert.equal(overlayOf(context), overlay);
});
