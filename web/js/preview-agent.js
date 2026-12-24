/** Reports a preview page's address, scroll and marks to Heres, applies its scrolls and draws its pins; a classic script in the page's HeresPreview world. */
(() => {
  const handler = globalThis.webkit?.messageHandlers?.heresPreview;
  if (handler === undefined) return;
  const POLL_MS = 500;
  const QUIET_MS = 50;
  const SELECTION_MS = 150;
  const FIND_MS = 500;
  const QUOTE_LIMIT = 4000;
  const ELEMENT_LIMIT = 500;
  const ELLIPSIS = '…';
  const TAG = /^[a-z][a-z0-9-]*$/;
  const SKIPPED = new Set(['script', 'style']);
  // the paths of the scripts with which Vite, at any base path, and Next.js update a page as files change
  const UPDATING_SCRIPT = /^(?:https?:\/\/[^/?#]+)?(?:\/_next\/|(?:\/[^?#]*)?\/@vite\/client(?:[?#]|$))/;
  // what SvelteKit's dev server names in the inline script that loads Vite's
  const SVELTEKIT_DEV = '__sveltekit_dev';
  const POINTER_EVENTS = ['pointerdown', 'pointerup', 'pointermove', 'mousedown', 'mouseup', 'click', 'auxclick', 'dblclick', 'contextmenu'];
  const HOST_STYLE =
    'all: initial !important; display: block !important; position: absolute !important; left: 0 !important; top: 0 !important; ' +
    'width: 0 !important; height: 0 !important; overflow: visible !important; pointer-events: none !important; z-index: 2147483647 !important;';
  const SHADOW_STYLE = `
    .outline { position: absolute; box-sizing: border-box; border: 2px solid #2f6fed; background: rgb(47 111 237 / 12%); pointer-events: none; }
    .pin {
      position: absolute; box-sizing: border-box; min-width: 22px; height: 22px; padding: 0 6px; margin: -11px 0 0 -11px; border-radius: 11px;
      border: 2px solid #fff; background: #2f6fed; color: #fff; font: 600 12px/18px -apple-system, system-ui, sans-serif; text-align: center;
      box-shadow: 0 1px 3px rgb(0 0 0 / 35%); cursor: pointer; pointer-events: auto; opacity: 0.75;
    }
    .pin.current { opacity: 1; background: #e5484d; transform: scale(1.15); z-index: 1; }
  `;
  let reported = null;
  // the position of the last scroll applied for Heres and when, until the page scrolls elsewhere
  let applied = null;
  let scheduled = false;
  let selectionTimer = null;
  let selectionShown = false;
  let pinMode = false;
  let pins = [];
  // each found pin's top in the document, by key
  let located = new Map();
  let lastReport = '[]';
  let findTimer = null;
  let host = null;
  let layer = null;
  let outline = null;

  const address = () => location.pathname + location.search + location.hash;

  function postLocation() {
    reported = address();
    handler.postMessage({ kind: 'location', address: reported, title: document.title, updatesItself: updatesItself() });
  }

  function updatesItself() {
    return Array.from(document.getElementsByTagName('script')).some((script) => {
      const src = script.getAttribute('src');
      return src === null ? script.textContent.includes(SVELTEKIT_DEV) : UPDATING_SCRIPT.test(src);
    });
  }

  document.addEventListener('DOMContentLoaded', postLocation);
  addEventListener('hashchange', postLocation);
  addEventListener('popstate', postLocation);
  // a page restored from the back-forward cache fires no DOMContentLoaded
  addEventListener('pageshow', (event) => {
    if (event.persisted) postLocation();
  });
  setInterval(() => {
    if (reported !== null && address() !== reported) postLocation();
  }, POLL_MS);

  addEventListener(
    'scroll',
    () => {
      if (selectionShown) scheduleSelection();
      if (scheduled) return;
      scheduled = true;
      requestAnimationFrame(() => {
        scheduled = false;
        const x = scrollX;
        const y = scrollY;
        if (applied !== null && (performance.now() - applied.at < QUIET_MS || (x === applied.x && y === applied.y))) return;
        applied = null;
        handler.postMessage({ kind: 'scroll', x, y });
      });
    },
    { passive: true },
  );

  document.addEventListener('selectionchange', scheduleSelection);
  // a selection shown moves with the page, so its box is reported again once the page has scrolled or resized
  addEventListener('resize', () => {
    if (selectionShown) scheduleSelection();
  });

  function scheduleSelection() {
    clearTimeout(selectionTimer);
    selectionTimer = setTimeout(reportSelection, SELECTION_MS);
  }

  function reportSelection() {
    const selection = getSelection();
    const range = selection !== null && selection.rangeCount > 0 && !selection.isCollapsed ? selection.getRangeAt(0) : null;
    const quote = range === null ? '' : cut(normalized(selection.toString()), QUOTE_LIMIT);
    const element = range === null ? null : markable(range.commonAncestorContainer);
    if (quote === '' || element === null) {
      if (selectionShown) handler.postMessage({ kind: 'selection', quote: null });
      selectionShown = false;
      return;
    }
    selectionShown = true;
    handler.postMessage({ kind: 'selection', quote, rect: rectangle(range.getBoundingClientRect()), element: describe(element) });
  }

  // pin mode's listeners come first on window, so they run before any of the site's
  for (const type of POINTER_EVENTS) {
    addEventListener(
      type,
      (event) => {
        if (!pinMode) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        const element = event.target === host ? null : markable(event.target);
        if (type === 'pointermove') showOutline(element);
        else if (type === 'click' && element !== null) pin(element);
      },
      { capture: true },
    );
  }

  addEventListener(
    'keydown',
    (event) => {
      if (!pinMode || event.key !== 'Escape') return;
      event.preventDefault();
      event.stopImmediatePropagation();
      setPinMode(false);
      handler.postMessage({ kind: 'pinModeEnded' });
    },
    { capture: true },
  );

  document.addEventListener('DOMContentLoaded', () => {
    find();
    new MutationObserver((records) => {
      if (records.some((record) => record.target !== host)) scheduleFind();
    }).observe(document, { childList: true, subtree: true, characterData: true, attributes: true });
  });
  addEventListener('load', find);
  addEventListener('resize', find);

  function setPinMode(on) {
    pinMode = on;
    if (!on) showOutline(null);
  }

  function pin(element) {
    const described = describe(element);
    const quote = cut(textOf(element).text, QUOTE_LIMIT);
    setPinMode(false);
    handler.postMessage({ kind: 'pin', quote: quote === '' ? null : quote, rect: rectangle(element.getBoundingClientRect()), element: described });
    const pending = { key: null, number: null, element: { path: described.path, html: described.html }, current: true };
    if (quote !== '') pending.quote = quote;
    pins = [...pins.filter((shown) => shown.key !== null), pending];
    find();
  }

  function scheduleFind() {
    if (findTimer !== null) return;
    findTimer = setTimeout(() => {
      findTimer = null;
      find();
    }, FIND_MS);
  }

  function find() {
    if (!attachOverlay()) return;
    let page = null;
    const pageText = () => (page ??= textOf(document.body ?? document.documentElement));
    const origin = host.getBoundingClientRect();
    const markers = [];
    located = new Map();
    const report = pins.map((shown) => {
      const box = locate(shown, pageText);
      if (box === null) return { key: shown.key, found: false, top: 0 };
      markers.push(marker(shown, box.left - origin.left, box.top - origin.top));
      const top = Math.round(box.top + scrollY);
      located.set(shown.key, top);
      return { key: shown.key, found: true, top };
    });
    layer.replaceChildren(...markers);
    const serialized = JSON.stringify(report);
    if (serialized === lastReport) return;
    lastReport = serialized;
    handler.postMessage({ kind: 'pins', pins: report });
  }

  // a comment is found as a pin when its quote, if any, is its element's whole text, else as a selected text; the result is a viewport box
  function locate(shown, pageText) {
    const quote = shown.quote ?? null;
    const pinned = shown.element ?? null;
    const element = pinned === null ? null : elementAt(pinned.path);
    if (element !== null && htmlOf(element) === pinned.html) {
      const own = quote === null ? null : textOf(element);
      if (own === null || matches(own.text, quote)) return element.getBoundingClientRect();
      return quoteBox(own, quote) ?? element.getBoundingClientRect();
    }
    if (quote === null) return null;
    const twin = pinned === null ? null : sameText(tagOf(pinned.html), quote);
    if (twin !== null) return twin.getBoundingClientRect();
    return (element === null ? null : quoteBox(textOf(element), quote)) ?? quoteBox(pageText(), quote);
  }

  function elementAt(path) {
    try {
      return document.querySelector(path);
    } catch {
      return null;
    }
  }

  function sameText(tag, quote) {
    if (tag === null) return null;
    const needle = searched(quote);
    for (const element of document.getElementsByTagName(tag)) {
      if (element !== host && element.textContent.length >= needle.length && matches(textOf(element).text, quote)) return element;
    }
    return null;
  }

  // quotes and texts are compared without their spaces: a selection's text has one between blocks and cells where the page may have none
  function matches(text, quote) {
    return quote.endsWith(ELLIPSIS) ? compact(text).startsWith(searched(quote)) : compact(text) === searched(quote);
  }

  function searched(quote) {
    return compact(quote.endsWith(ELLIPSIS) ? quote.slice(0, -1) : quote);
  }

  function compact(text) {
    return text.replaceAll(' ', '');
  }

  function quoteBox({ text, nodes, offsets }, quote) {
    const needle = searched(quote);
    const found = needle === '' ? -1 : compact(text).indexOf(needle);
    if (found === -1) return null;
    // the text's index of the found-th character that isn't a space
    let at = -1;
    for (let kept = -1; kept < found; ) if (text[++at] !== ' ') kept++;
    const range = document.createRange();
    range.setStart(nodes[at], offsets[at]);
    range.setEnd(nodes[at], Math.min(offsets[at] + 1, nodes[at].data.length));
    return range.getBoundingClientRect();
  }

  // a root's text by the page text rule, with each character's text node and offset
  function textOf(root) {
    let text = '';
    const nodes = [];
    const offsets = [];
    let space = null;
    const stack = [root];
    while (stack.length > 0) {
      const node = stack.pop();
      if (node.nodeType === 3) {
        const data = node.data;
        for (let offset = 0; offset < data.length; offset++) {
          if (/\s/.test(data[offset])) {
            if (space === null && text !== '') space = [node, offset];
            continue;
          }
          if (space !== null) {
            text += ' ';
            nodes.push(space[0]);
            offsets.push(space[1]);
            space = null;
          }
          text += data[offset];
          nodes.push(node);
          offsets.push(offset);
        }
      } else if (node.nodeType === 1 && node !== host && !SKIPPED.has(node.localName)) {
        for (let index = node.childNodes.length - 1; index >= 0; index--) stack.push(node.childNodes[index]);
      }
    }
    return { text, nodes, offsets };
  }

  function markable(node) {
    let element = node?.nodeType === 1 ? node : (node?.parentElement ?? null);
    while (element !== null && !TAG.test(element.localName)) element = element.parentElement;
    return element === host ? null : element;
  }

  function describe(element) {
    const tag = element.localName;
    const id = element.getAttribute('id');
    const classes = element.getAttribute('class');
    return {
      tag,
      index: Array.prototype.indexOf.call(document.getElementsByTagName(tag), element),
      id: id === null ? null : cut(id, ELEMENT_LIMIT),
      classes: classes === null ? null : cut(classes, ELEMENT_LIMIT),
      path: cssPath(element),
      html: htmlOf(element),
    };
  }

  function cssPath(element) {
    const steps = [];
    let length = 0;
    for (let node = element; node !== null && node !== document.documentElement; node = node.parentElement) {
      const id = node.getAttribute('id');
      const named = id !== null && id !== '' && uniqueId(id) ? `${node.localName}#${CSS.escape(id)}` : null;
      const step = named !== null && named.length <= ELEMENT_LIMIT ? named : `${node.localName}:nth-of-type(${typeIndex(node)})`;
      const added = steps.length === 0 ? step.length : step.length + 3;
      if (length + added > ELEMENT_LIMIT) break;
      steps.unshift(step);
      length += added;
      if (step === named) break;
    }
    return steps.length === 0 ? element.localName : steps.join(' > ');
  }

  function uniqueId(id) {
    let count = 0;
    for (const element of document.getElementsByTagName('*')) {
      if (element.getAttribute('id') === id && ++count > 1) return false;
    }
    return count === 1;
  }

  function typeIndex(node) {
    const siblings = node.parentElement === null ? [node] : node.parentElement.children;
    let index = 0;
    for (const sibling of siblings) {
      if (sibling.localName === node.localName) index++;
      if (sibling === node) break;
    }
    return index;
  }

  function htmlOf(element) {
    const html = normalized(element.outerHTML.slice(0, 1 << 16));
    if (html.length <= ELEMENT_LIMIT) return html;
    return `${cut(html, ELEMENT_LIMIT - 1)}${ELLIPSIS}`;
  }

  function tagOf(html) {
    return /^<([^\s/>]+)/.exec(html)?.[1].toLowerCase() ?? null;
  }

  function normalized(text) {
    return text.replace(/\s+/g, ' ').trim();
  }

  // never cuts between an emoji's two code units
  function cut(text, limit) {
    if (text.length <= limit) return text;
    return text.slice(0, /[\uD800-\uDBFF]/.test(text[limit - 1]) ? limit - 1 : limit);
  }

  function rectangle(box) {
    return { x: box.left, y: box.top, width: box.width, height: box.height };
  }

  // appends the overlay to the document element, again when it left the document; false before there is one
  function attachOverlay() {
    const root = document.documentElement;
    if (root == null) return false;
    if (host === null) {
      host = document.createElement('heres-preview-overlay');
      host.setAttribute('style', HOST_STYLE);
      const shadow = host.attachShadow({ mode: 'closed' });
      const style = document.createElement('style');
      style.textContent = SHADOW_STYLE;
      outline = document.createElement('div');
      outline.className = 'outline';
      outline.hidden = true;
      layer = document.createElement('div');
      shadow.append(style, outline, layer);
    }
    if (!host.isConnected) root.appendChild(host);
    return true;
  }

  function showOutline(element) {
    if (!attachOverlay()) return;
    outline.hidden = element === null;
    if (element === null) return;
    const box = element.getBoundingClientRect();
    const origin = host.getBoundingClientRect();
    Object.assign(outline.style, {
      left: `${box.left - origin.left}px`,
      top: `${box.top - origin.top}px`,
      width: `${box.width}px`,
      height: `${box.height}px`,
    });
  }

  function marker(shown, x, y) {
    const element = document.createElement('div');
    element.className = shown.current ? 'pin current' : 'pin';
    element.textContent = shown.number === null ? '' : String(shown.number);
    element.style.left = `${x}px`;
    element.style.top = `${y}px`;
    element.addEventListener('click', (event) => {
      event.preventDefault();
      event.stopPropagation();
      handler.postMessage({ kind: 'pinClicked', key: shown.key });
    });
    return element;
  }

  globalThis.heresPreview = {
    /** Scrolls to a position in CSS px without reporting it. */
    scrollTo(x, y) {
      applied = { x, y, at: performance.now() };
      window.scrollTo({ left: x, top: y, behavior: 'instant' });
      // the page clamps the position to its size
      Object.assign(applied, { x: scrollX, y: scrollY });
    },
    /** Turns pin mode on or off: the pointer outlines elements, and a click pins one instead of reaching the site. */
    setPinMode(on) {
      setPinMode(on === true);
    },
    /** Shows the pins of a side's comments, `[{key, number, quote?, element?: {path, html}, current}]`, and finds them again. */
    showPins(list) {
      pins = list;
      find();
    },
    /** Scrolls a found pin to the middle of the view, reporting the scroll. */
    revealPin(key) {
      const top = located.get(key);
      if (top !== undefined) window.scrollTo({ left: scrollX, top: Math.max(0, top - innerHeight / 2), behavior: 'instant' });
    },
  };
})();
