/** Readies a site's page, in a web view outside any window, for the pictures Heres takes of it; a classic script run before the page's own. */
(() => {
  const QUIET_MS = 500;
  const HIDDEN_SCROLLBARS = 'html { scrollbar-width: none !important; } html::-webkit-scrollbar { display: none !important; }';
  const { performance } = globalThis;
  // the callbacks asked for the next frame, by id, and the targets each observer hasn't been told of
  const frames = new Map();
  const unseen = new Map();
  let lastFrame = 0;
  let changedAt = performance.now();
  // the inline style each changed element had, each element's position before the page scrolled, and the fixed elements hidden
  const styles = new Map();
  const positions = new Map();
  const hidden = new Set();
  let scrollbars = null;

  // a page outside a window gets no frames and sees no element, so both are answered here, on Heres' calls
  globalThis.requestAnimationFrame = (callback) => {
    lastFrame += 1;
    frames.set(lastFrame, callback);
    return lastFrame;
  };
  globalThis.cancelAnimationFrame = (id) => {
    frames.delete(id);
  };
  globalThis.IntersectionObserver = class IntersectionObserver {
    #callback;
    #targets = new Set();

    constructor(callback, { root = null, rootMargin = '0px', threshold = 0 } = {}) {
      this.#callback = callback;
      Object.assign(this, { root, rootMargin, thresholds: [threshold].flat() });
    }

    observe(target) {
      if (this.#targets.has(target)) return;
      this.#targets.add(target);
      if (!unseen.has(this)) unseen.set(this, { callback: this.#callback, targets: new Set() });
      unseen.get(this).targets.add(target);
    }

    unobserve(target) {
      this.#targets.delete(target);
      unseen.get(this)?.targets.delete(target);
    }

    disconnect() {
      this.#targets.clear();
      unseen.delete(this);
    }

    takeRecords() {
      return [];
    }
  };
  for (const [name, value] of [['hidden', false], ['visibilityState', 'visible']]) {
    Object.defineProperty(document, name, { configurable: true, get: () => value });
  }
  new MutationObserver(() => {
    changedAt = performance.now();
  }).observe(document, { subtree: true, childList: true, attributes: true, characterData: true });

  function runFrame() {
    const time = performance.now();
    for (const id of [...frames.keys()]) {
      const callback = frames.get(id);
      frames.delete(id);
      if (callback !== undefined) attempt(() => callback(time));
    }
    for (const [observer, { callback, targets }] of [...unseen]) {
      unseen.delete(observer);
      const entries = [...targets].map((target) => seenEntry(target, time));
      if (entries.length > 0) attempt(() => callback.call(observer, entries, observer));
    }
  }

  function seenEntry(target, time) {
    const rect = target.getBoundingClientRect();
    return { target, time, isIntersecting: true, intersectionRatio: 1, boundingClientRect: rect, intersectionRect: rect, rootBounds: null };
  }

  // an error in the page's callback stays the page's
  function attempt(callback) {
    try {
      callback();
    } catch (error) {
      globalThis.reportError?.(error);
    }
  }

  function* elements(root = document) {
    for (const element of root.querySelectorAll('*')) {
      yield element;
      if (element.shadowRoot) yield* elements(element.shadowRoot);
    }
  }

  function hideScrollbars() {
    if (scrollbars === null) {
      scrollbars = new CSSStyleSheet();
      scrollbars.replaceSync(HIDDEN_SCROLLBARS);
    }
    // a stylesheet object, unlike a style element, is allowed under any content policy
    if (!document.adoptedStyleSheets.includes(scrollbars)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, scrollbars];
  }

  function loadImages() {
    for (const element of document.querySelectorAll('img[loading="lazy"], iframe[loading="lazy"]')) element.loading = 'eager';
    // an image decoded later than it's drawn is missing from the picture
    for (const image of document.images) if (image.decoding !== 'sync') image.decoding = 'sync';
  }

  // an endless animation, or one tied to scrolling, has no end to show
  function endAnimations() {
    const roots = [document];
    for (const element of elements()) if (element.shadowRoot) roots.push(element.shadowRoot);
    for (const animation of roots.flatMap((root) => root.getAnimations())) {
      const tiedToScrolling = animation.timeline !== null && animation.timeline !== document.timeline;
      if (!tiedToScrolling && animation.playState !== 'running') continue;
      if (tiedToScrolling || animation.effect?.getComputedTiming().endTime === Infinity) animation.cancel();
      else attempt(() => animation.finish());
    }
  }

  function change(element, properties) {
    if (!styles.has(element)) styles.set(element, element.style.cssText);
    for (const [name, value] of Object.entries(properties)) element.style.setProperty(name, value, 'important');
  }

  // a sticky element stays in its place on the page
  function releaseSticky() {
    for (const element of [...elements()]) {
      if (element.style === undefined) continue;
      const { position } = getComputedStyle(element);
      if (position === 'sticky') change(element, { position: 'relative', top: 'auto', right: 'auto', bottom: 'auto', left: 'auto' });
      positions.set(element, position === 'sticky' ? 'relative' : position);
    }
  }

  // an element that scrolling fixed goes back to its place, so the page keeps its height; other fixed ones hide, but for a background behind the page
  function hideFixed() {
    for (const element of [...elements()]) {
      if (element.style === undefined || hidden.has(element)) continue;
      const { position, zIndex } = getComputedStyle(element);
      if (position !== 'fixed') continue;
      const before = positions.get(element) ?? 'fixed';
      if (before !== 'fixed') {
        change(element, { position: before });
      } else if (!(Number(zIndex) < 0)) {
        hidden.add(element);
        change(element, { opacity: '0', transition: 'none' });
      }
    }
  }

  function scroller() {
    return document.scrollingElement ?? document.documentElement;
  }

  const agent = {
    /** Starts waiting for the page to settle at the window's width. */
    begin() {
      changedAt = performance.now();
    },

    /** Runs a frame and ends animations; whether the page is `width` wide, its fonts and images are loaded, and nothing changed for a while. */
    settled(width) {
      hideScrollbars();
      loadImages();
      runFrame();
      endAnimations();
      // laying the page out asks for the fonts it uses
      scroller().getBoundingClientRect();
      const loaded = document.fonts.status === 'loaded' && Array.from(document.images).every((image) => image.complete);
      return globalThis.innerWidth === width && loaded && performance.now() - changedAt >= QUIET_MS;
    },

    /** Lets sticky elements scroll with the page; the page's height in CSS px. */
    measure() {
      for (const element of [document.documentElement, document.body]) if (element) change(element, { 'scroll-snap-type': 'none' });
      releaseSticky();
      return Math.ceil(scroller().scrollHeight);
    },

    /** Scrolls to a position in CSS px and tells the page. */
    moveTo(top) {
      globalThis.scrollTo({ top, left: 0, behavior: 'instant' });
      document.dispatchEvent(new Event('scroll', { bubbles: true }));
    },

    /** Clears the window of fixed elements; the position scrolled to in CSS px. */
    clear() {
      runFrame();
      endAnimations();
      hideFixed();
      return globalThis.scrollY;
    },

    /** Gives the changed elements their styles back and scrolls to the top. */
    restore() {
      for (const [element, text] of styles) element.style.cssText = text;
      styles.clear();
      positions.clear();
      hidden.clear();
      agent.moveTo(0);
    },
  };
  Object.defineProperty(globalThis, 'heresPictures', { value: agent });
})();
