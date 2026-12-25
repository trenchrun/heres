import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../js/picture-agent.js', import.meta.url), 'utf8');

class FakeStyle {
  #values = new Map();

  constructor(text) {
    this.cssText = text;
  }

  get cssText() {
    return [...this.#values].map(([name, value]) => `${name}: ${value};`).join(' ');
  }

  set cssText(text) {
    this.#values = new Map(text.split(';').filter((part) => part.trim() !== '').map((part) => part.split(':').map((side) => side.trim())));
  }

  setProperty(name, value, priority) {
    this.#values.set(name, priority === '' ? value : `${value} !${priority}`);
  }

  value(name) {
    return this.#values.get(name)?.replace(' !important', '');
  }
}

// an element with a stylesheet's `css`, which its inline `style` overrides
const element = (css = {}, { style = '', children = [], shadow = null } = {}) => ({
  css,
  style: new FakeStyle(style),
  children,
  shadowRoot: shadow === null ? null : root(shadow),
  getBoundingClientRect: () => ({ top: 2000, height: 40 }),
});
const image = (fields = {}) => ({ ...element(), complete: true, loading: 'eager', decoding: 'auto', ...fields });
const within = (elements) => elements.flatMap((item) => [item, ...within(item.children)]);

function root(children, animations = []) {
  return { querySelectorAll: () => within(children), getAnimations: () => animations };
}

function open({ children = [], images = [], animations = [], height = 2400, fonts = 'loaded', width = 1280 } = {}) {
  const window = { now: 0, mutated: () => {}, scrolls: [], timeline: {} };
  const html = { ...element(), scrollHeight: height };
  const document = {
    ...root(children, animations),
    querySelectorAll: (selector) => (selector === '*' ? within(children) : images.filter(({ loading }) => loading === 'lazy')),
    documentElement: html,
    scrollingElement: html,
    body: element(),
    images,
    fonts: { status: fonts },
    timeline: window.timeline,
    adoptedStyleSheets: [],
    hidden: true,
    visibilityState: 'hidden',
    dispatchEvent: (event) => window.scrolls.push([event.type, context.scrollY]),
  };
  const context = {
    document,
    performance: { now: () => window.now },
    innerWidth: width,
    scrollY: 0,
    scrollTo: ({ top }) => {
      context.scrollY = Math.min(top, height - 800);
    },
    getComputedStyle: ({ css, style }) => ({
      position: style.value('position') ?? css.position ?? 'static',
      zIndex: style.value('z-index') ?? css.zIndex ?? 'auto',
    }),
    reportError: (error) => (window.reported ??= []).push(error.message),
    MutationObserver: class {
      constructor(callback) {
        window.mutated = callback;
      }

      observe() {}
    },
    CSSStyleSheet: class {
      replaceSync() {}
    },
    Event: class {
      constructor(type) {
        this.type = type;
      }
    },
  };
  vm.runInNewContext(source, context);
  return { window, document, context, agent: context.heresPictures };
}

const animation = (page, { endTime = 600, playState = 'running', tied = false } = {}) => {
  const made = {
    playState,
    timeline: tied ? {} : page.timeline,
    effect: { getComputedTiming: () => ({ endTime }) },
    calls: [],
    finish: () => made.calls.push('finish'),
    cancel: () => made.calls.push('cancel'),
  };
  return made;
};

test('a sticky element stays in its place on the page, and gets its style back after the picture', () => {
  const header = element({ position: 'sticky' }, { style: 'top: 0; color: red' });
  const { agent } = open({ children: [element({}, { children: [header] })] });

  agent.measure();
  assert.equal(header.style.value('position'), 'relative');
  assert.equal(header.style.value('top'), 'auto');
  assert.equal(header.style.value('color'), 'red');

  agent.restore();
  assert.equal(header.style.cssText, 'top: 0; color: red;');
});

test('a fixed element shows in the first tile and hides in the ones after it, in an open shadow root too', () => {
  const banner = element({ position: 'fixed' });
  const chat = element({ position: 'fixed' });
  const { agent } = open({ children: [banner, element({}, { shadow: [chat] })] });

  agent.measure();
  assert.deepEqual([banner, chat].map(({ style }) => style.value('opacity')), [undefined, undefined]);

  agent.moveTo(800);
  agent.clear();
  assert.deepEqual([banner, chat].map(({ style }) => style.value('opacity')), ['0', '0']);

  agent.restore();
  assert.deepEqual([banner, chat].map(({ style }) => style.cssText), ['', '']);
});

test('a header that scrolling makes fixed goes back to its place, so the page keeps its height', () => {
  const header = element({ position: 'static' });
  const { agent } = open({ children: [header] });
  agent.measure();
  agent.moveTo(800);
  header.css.position = 'fixed';

  agent.clear();

  assert.equal(header.style.cssText, 'position: static !important;');
});

test('a fixed element that scrolling adds hides', () => {
  const children = [];
  const { agent } = open({ children });
  agent.measure();
  agent.moveTo(800);
  const button = element({ position: 'fixed' });
  children.push(button);

  agent.clear();

  assert.equal(button.style.value('opacity'), '0');
});

test('a fixed background behind the page stays in every tile', () => {
  const background = element({ position: 'fixed', zIndex: '-10' });
  const { agent } = open({ children: [background] });
  agent.measure();
  agent.moveTo(800);

  agent.clear();

  assert.equal(background.style.cssText, '');
});

test('the page is told of each scroll, which ends at its last window', () => {
  const { agent, window } = open({ height: 2000 });
  assert.equal(agent.measure(), 2000);

  agent.moveTo(800);
  assert.equal(agent.clear(), 800);
  agent.moveTo(1600);
  assert.equal(agent.clear(), 1200);
  agent.restore();

  assert.deepEqual(window.scrolls, [['scroll', 800], ['scroll', 1200], ['scroll', 0]]);
});

test('a running animation ends, an endless or scroll-tied one is cancelled, and a paused one is left', () => {
  const page = { timeline: {} };
  const running = animation(page);
  const endless = animation(page, { endTime: Infinity });
  const scrollTied = animation(page, { tied: true, playState: 'idle' });
  const paused = animation(page, { playState: 'paused' });
  const inShadow = animation(page, { endTime: Infinity });
  const host = { ...element(), shadowRoot: root([], [inShadow]) };
  const { agent, document } = open({ children: [host], animations: [running, endless, scrollTied, paused] });
  document.timeline = page.timeline;

  agent.settled(1280);

  assert.deepEqual([running, endless, scrollTied, paused, inShadow].map(({ calls }) => calls), [['finish'], ['cancel'], ['cancel'], [], ['cancel']]);
});

test('each call runs the frames asked for before it, without those cancelled', () => {
  const { agent, context } = open();
  const ran = [];
  const loop = () => {
    ran.push('loop');
    context.requestAnimationFrame(loop);
  };
  context.requestAnimationFrame(loop);
  const cancelled = context.requestAnimationFrame(() => ran.push('cancelled'));
  context.cancelAnimationFrame(cancelled);

  agent.settled(1280);
  agent.settled(1280);

  assert.deepEqual(ran, ['loop', 'loop']);
});

test('an error in one of the page\'s frames is reported and the others run', () => {
  const { agent, context, window } = open();
  const ran = [];
  context.requestAnimationFrame(() => {
    throw new Error('no canvas');
  });
  context.requestAnimationFrame(() => ran.push('next'));

  agent.settled(1280);

  assert.deepEqual([ran, window.reported], [['next'], ['no canvas']]);
});

test('an observed element is seen once, wherever it is on the page', () => {
  const { agent, context } = open();
  const section = element();
  const left = element();
  const seen = [];
  // Array.from, since an array made in the page's context isn't one here
  const observer = new context.IntersectionObserver((entries, self) => {
    seen.push([self === observer, Array.from(entries, ({ target, isIntersecting }) => [target, isIntersecting])]);
  });
  observer.observe(section);
  observer.observe(left);
  observer.unobserve(left);

  agent.settled(1280);
  agent.settled(1280);

  assert.deepEqual(seen, [[true, [[section, true]]]]);
});

test('the page believes it is visible', () => {
  const { document } = open();

  assert.deepEqual([document.hidden, document.visibilityState], [false, 'visible']);
});

test('a page settles half a second after its last change', () => {
  const { agent, window } = open();
  window.now = 1000;
  agent.begin();
  window.now = 1499;
  assert.equal(agent.settled(1280), false);
  window.mutated();
  window.now = 1998;
  assert.equal(agent.settled(1280), false);
  window.now = 1999;
  assert.equal(agent.settled(1280), true);
});

for (const [name, options] of [
  ['its fonts load', { fonts: 'loading' }], ['an image loads', { images: [image({ complete: false })] }], ['it has another width', { width: 390 }],
]) {
  test(`a page isn't settled while ${name}`, () => {
    const { agent, window } = open(options);
    window.now = 5000;

    assert.equal(agent.settled(1280), false);
  });
}

test('an image that loads once it is near the window loads at once', () => {
  const lazy = image({ loading: 'lazy', complete: false });
  const { agent } = open({ images: [lazy] });

  agent.settled(1280);

  assert.equal(lazy.loading, 'eager');
});
