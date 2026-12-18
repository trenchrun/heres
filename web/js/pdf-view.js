/** PDF view: draws a PDF's pages paired, changed ones compared as Image compare does with their text changes, folds and the counts line. */

import { compareNode } from './image-view.js';
import { countsText, drawingWidth, foldPages } from './pdf-diff.js';
import { fill } from './words.js';

const PAGE_MARKS = { changed: 'pdf-page-changed', removed: 'pdf-page-removed', added: 'pdf-page-added' };
// the gap between the two sides of a comparison, as `.image-sides` lays them out
const SIDES_GAP = 16;
// a page's blank picture until its drawing arrives: as wide as the widest drawing, so a comparison lays out as its drawings will
const BLANK_WIDTH = 2400;
const LONG_EQUAL = 300;
const EQUAL_END = 100;
// pages ask for their drawings within a screen of the scroller's visible area
const NEAR = '100% 0px';

/** Creates the PDF view in `root`; `onToggleFold(rows)` reports a fold opened or closed, and `onLayoutChange(layout)` a comparison's layout chosen. */
export function createPdfView(root, { onToggleFold = () => {}, onLayoutChange = () => {} } = {}) {
  root.classList.add('pdf-view');
  let shown = null;
  let layout = 'sideBySide';
  let disposed = false;
  // each item's page while the same PDF shows: its node, the holder of its drawings, and the drawings asked for and received
  let pages = new Map();
  const holders = new Map();
  let scroller;
  let near = null;
  const resizes = new ResizeObserver((entries) => {
    for (const { target } of entries) request(holders.get(target));
  });

  function reset() {
    near?.disconnect();
    resizes.disconnect();
    pages = new Map();
    holders.clear();
  }

  // a whole PDF added or removed shows every page unmarked; a PDF whose pages all look the same folds them into one
  function draw({ top, openRows }) {
    const { pdf, words } = shown;
    const content = element('div', 'pdf-content');
    if (top.length > 0) content.append(cardsBlock(top));
    if (pdf.status !== 'changed') {
      content.append(...pdf.items.map((item) => pageOf(item, false).node));
    } else {
      const line = pdf.dataOnly ? words.pages.dataOnly : countsText(pdf.counts, words);
      if (line !== '') content.append(element('div', 'pdf-counts', line));
      for (const item of foldPages(pdf.items, openRows)) content.append(item.kind === 'fold' ? foldButton(item, words) : pageOf(item, true).node);
    }
    root.replaceChildren(content);
    watch();
  }

  function pageOf(item, marked) {
    if (pages.has(item)) return pages.get(item);
    const { words } = shown;
    const sides = sidesOf(item);
    const page = { item, sides, compares: marked && item.kind !== 'unchanged', near: false, width: 0, drawn: null, layout: null };
    page.holder = element('div', 'pdf-holder');
    page.node = element('div', ['pdf-page', marked ? PAGE_MARKS[item.kind] : null].filter(Boolean).join(' '));
    page.node.append(element('div', 'pdf-label', labelText(item, words)), page.holder);
    if (page.compares && item.segments) page.node.append(textNode(item.segments));
    pages.set(item, page);
    holders.set(page.holder, page);
    resizes.observe(page.holder);
    drawPage(page);
    return page;
  }

  // a comparison's blank pictures until both drawings arrive; a drawing that failed shows its reason in its page's place
  function drawPage(page) {
    const { words } = shown;
    page.layout = layout;
    page.holder.classList.toggle('pdf-holder-pair', page.compares && page.sides.length === 2 && layout === 'sideBySide');
    const results = page.drawn;
    if (results?.some((result) => result.url === undefined)) {
      const sheets = element('div', 'pdf-sheets');
      sheets.append(...page.sides.map((side, at) => sheet(side.page, results[at], words)));
      page.holder.replaceChildren(sheets);
    } else if (!page.compares) {
      page.holder.replaceChildren(sheet(page.sides[0].page, results?.[0] ?? null, words));
    } else {
      page.holder.replaceChildren(compareNode(compareOf(page, words), { layout, words, onLayoutChange: changeLayout }));
    }
  }

  // asks for a page's drawings once it's near the visible area, and again when it shows wider than its drawings
  function request(page) {
    if (page === undefined || !page.near || disposed) return;
    const shownWidth = page.holder.clientWidth;
    if (shownWidth === 0) return;
    const sideWidth = page.holder.classList.contains('pdf-holder-pair') ? (shownWidth - SIDES_GAP) / 2 : shownWidth;
    const width = drawingWidth(sideWidth, globalThis.devicePixelRatio || 1);
    if (width <= page.width) return;
    page.width = width;
    const { loadPage } = shown;
    const loads = page.sides.map(({ side, index }) => loadPage({ side, index, width }).catch((error) => ({ reason: 'failed', error: error.message })));
    Promise.all(loads).then((results) => {
      if (disposed || pages.get(page.item) !== page || page.width !== width) return;
      page.drawn = results;
      drawPage(page);
    });
  }

  // the scroller is the view's own in the diff pane, or the one scroll's around a section
  function watch() {
    const found = scrollerOf(root);
    if (near === null || found !== scroller) {
      near?.disconnect();
      scroller = found;
      near = new IntersectionObserver(nearPages, { root: scroller, rootMargin: NEAR });
    }
    for (const holder of root.querySelectorAll('.pdf-holder')) {
      if (holders.get(holder)?.near === false) near.observe(holder);
    }
  }

  function nearPages(entries) {
    for (const { target, isIntersecting } of entries) {
      const page = holders.get(target);
      if (!isIntersecting || page === undefined) continue;
      near.unobserve(target);
      page.near = true;
      request(page);
    }
  }

  function setLayout(value) {
    if (value === layout) return;
    layout = value;
    for (const page of pages.values()) {
      if (!page.compares || page.layout === layout) continue;
      drawPage(page);
      request(page);
    }
  }

  function changeLayout(value) {
    setLayout(value);
    onLayoutChange(value);
  }

  function foldButton(fold, words) {
    const button = element('button', 'pdf-fold', fill(words.pages.fold, { count: fold.items.length }));
    button.addEventListener('click', () => onToggleFold(fold.items.flatMap((item) => item.rows)));
    return button;
  }

  return {
    /** Draws a `pdfDiff` result with the top's nodes, the opened folds' rows, the window's image layout and the loader of the pages' drawings. */
    show({ pdf, words, top = [], openRows = [], imageLayout = 'sideBySide', loadPage }) {
      if (shown?.pdf !== pdf || shown.words !== words || shown.loadPage !== loadPage) reset();
      shown = { pdf, words, loadPage };
      setLayout(imageLayout);
      draw({ top, openRows });
    },
    /** Shows changed pages in a layout, `sideBySide` or `blend`, without reporting it to `onLayoutChange`. */
    setImageLayout: setLayout,
    /** Stops watching the pages and drops drawings that arrive later, for a view whose root leaves the page. */
    dispose() {
      disposed = true;
      reset();
      root.replaceChildren();
    },
  };
}

// each side a page shows: an unchanged page's new side, a changed pair's two, and a removed or added page's own
function sidesOf(item) {
  if (item.kind === 'unchanged') return [{ side: 'new', index: item.new, page: item.page }];
  if (item.kind === 'changed') {
    return [
      { side: 'old', index: item.old, page: item.oldPage },
      { side: 'new', index: item.new, page: item.newPage },
    ];
  }
  return [{ side: item.kind === 'removed' ? 'old' : 'new', index: item.index, page: item.page }];
}

// "Page 4 → 5" for a pair whose number changed; a removed page by its old number
function labelText(item, words) {
  if (item.kind === 'removed' || item.kind === 'added') return fill(words.pages.label, { number: item.index + 1 });
  if (item.old !== item.new) return fill(words.pages.moved, { old: item.old + 1, new: item.new + 1 });
  return fill(words.pages.label, { number: item.new + 1 });
}

function compareOf(page, words) {
  const sides = page.sides.map(({ page: size }, at) => ({
    url: page.drawn?.[at].url ?? blank(size),
    size: 0,
    caption: fill(words.pages.points, { width: Math.round(size.width), height: Math.round(size.height) }),
  }));
  return sides.length === 2 ? { state: 'changed', old: sides[0], new: sides[1] } : { state: page.item.kind, side: sides[0] };
}

function blank({ width, height }) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${BLANK_WIDTH}" height="${Math.round((BLANK_WIDTH * height) / width)}"/>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}

// a page alone: its drawing, a placeholder of its size until it arrives, or the reason it couldn't be drawn
function sheet(size, result, words) {
  const node = element('div', 'pdf-sheet');
  node.style.aspectRatio = `${size.width} / ${size.height}`;
  if (result?.url !== undefined) {
    const picture = element('img', 'pdf-picture');
    Object.assign(picture, { alt: '', draggable: false, src: result.url });
    node.append(picture);
  } else if (result !== null) {
    node.classList.add('pdf-sheet-failed');
    node.append(element('div', 'pdf-reason', reasonText(result, words)));
  }
  return node;
}

function reasonText({ reason, error }, words) {
  if (reason === 'tooLarge') return words.images.placeholderTooLarge;
  if (reason === 'notRegular') return words.images.placeholderNotRegular;
  return fill(words.pages.notDrawn, { error: error ?? words.pageReasons[reason] ?? reason });
}

// a changed page's text with deleted words struck through and inserted words marked; a long equal stretch shows its ends
function textNode(segments) {
  const node = element('div', 'pdf-text');
  for (const { op, text } of segments) {
    if (op === 'delete') node.append(element('del', 'prose-delete', text));
    else if (op === 'insert') node.append(element('ins', 'prose-insert', text));
    else node.append(text.length > LONG_EQUAL ? `${text.slice(0, EQUAL_END)}…${text.slice(-EQUAL_END)}` : text);
  }
  return node;
}

function scrollerOf(node) {
  for (let at = node; at !== null; at = at.parentElement) {
    if (['auto', 'scroll'].includes(getComputedStyle(at).overflowY)) return at;
  }
  return null;
}

function cardsBlock(cards) {
  const block = element('div', 'diff-notes diff-notes-top');
  block.append(...cards);
  return block;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
