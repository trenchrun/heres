/** Notebook view: draws a notebook's cells with their sources and outputs, changes marked, folds, counts and cards under cells. */

import { compareNode } from './image-view.js';
import { attachmentUrl } from './notebook.js';
import { countsText, foldCells } from './notebook-diff.js';
import { proseDiff } from './prose-diff.js';
import { proseBlocks } from './prose-view.js';
import { selectedUnitRuns } from './selected-text.js';
import { textPatch } from './text-patch.js';
import { fill } from './words.js';

const MAX_LINES = 200;
const ATTACHMENT = 'attachment:';
const SEPARATOR = ' · ';
const CELL_MARKS = { changed: 'notebook-cell-changed', removed: 'notebook-cell-removed', added: 'notebook-cell-added' };
const OUTPUT_MARKS = { removed: 'notebook-output-removed', added: 'notebook-output-added' };

/** Creates the notebook view in `root`; `renderLines(file)` draws a patch's unified rows with word highlights, as the diff view draws them. */
export function createNotebookView(root, { renderLines, onToggleFold = () => {}, onLayoutChange = () => {}, onCommentUnit = () => {} }) {
  root.classList.add('notebook-view');
  // the arguments of the last draw and its image comparisons; the outputs shown past 200 lines, the prose models of unchanged Markdown, and the
  // rows opened in each document
  let shown = null;
  let layout = 'sideBySide';
  let comparisons = [];
  const expanded = new WeakSet();
  const proses = new WeakMap();
  const openedProse = new WeakMap();

  function draw() {
    const { notebook, words, top, cards, highlight, current, openRows } = shown;
    comparisons = [];
    const content = element('div', 'notebook-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const { items } = notebook;
    if (items.length === 0) {
      content.append(element('div', 'notebook-message', words.notebooks.noCells));
    } else if (notebook.metadataOnly) {
      content.append(element('div', 'notebook-message', words.notebooks.metadataOnly));
      // its unchanged cells show only for the cards, targets and outline on them
      if (cards.size + highlight.size > 0 || current !== null) content.append(...cellNodes(items, { cards, highlight, openRows }));
    } else {
      const counts = notebook.status === 'changed' ? countsText(notebook.counts, words) : '';
      if (counts !== '') content.append(element('div', 'notebook-counts', counts));
      content.append(...cellNodes(items, { cards, highlight, openRows }));
    }
    root.replaceChildren(content);
  }

  // the cells, folded but for those holding a card, a highlight, the outline or an opened row, each followed by its cards
  function cellNodes(items, { cards, highlight, openRows }) {
    const { words, current } = shown;
    const indices = new Map(items.map((item, at) => [item, at]));
    const outlined = current === null ? [] : [current];
    const kept = [...cards.keys(), ...highlight, ...outlined].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
    const nodes = [];
    for (const item of foldCells(items, [...openRows, ...kept])) {
      if (item.kind === 'fold') {
        const button = element('button', 'notebook-fold', fill(words.notebooks.fold, { count: item.items.length }));
        button.addEventListener('click', () => onToggleFold(item.items.flatMap((folded) => folded.rows)));
        nodes.push(button);
        continue;
      }
      const at = indices.get(item);
      nodes.push(cellNode(item, at, highlight.has(at)));
      const under = cards.get(at) ?? [];
      if (under.length > 0) nodes.push(cardsBlock(under));
    }
    return nodes;
  }

  // a cell's label, source and outputs; an added or deleted notebook's cells show unmarked
  function cellNode(item, at, highlighted) {
    const plain = shown.notebook.status !== 'changed';
    const cell = item.kind === 'changed' ? item.new : item.cell;
    const classes = ['notebook-cell', plain ? null : CELL_MARKS[item.kind], highlighted ? 'notebook-highlight' : null].filter(Boolean);
    const node = element('div', classes.join(' '));
    node.dataset.unit = String(at);
    if (item.kind === 'removed') node.dataset.unitRemoved = '';
    node.classList.toggle('notebook-current', at === shown.current);
    const label = element('div', 'notebook-label', labelText(cell));
    if (shown.commenting) label.append(commentButton(node, at));
    node.append(label, sourceNode(item, cell));
    const outputs = item.kind === 'removed' || item.kind === 'added' ? item.cell.outputs.map((output) => ({ kind: 'unchanged', output })) : item.outputs;
    if (outputs.length > 0) {
      const holder = element('div', 'notebook-outputs');
      holder.append(...outputs.map((entry) => outputNode(entry, imageLoader(item))));
      node.append(holder);
    }
    return node;
  }

  // Comment at a label's end, shown while the pointer is on the label; it takes no focus, and gives the cell's visible rectangle
  function commentButton(node, at) {
    const controls = element('span', 'unit-controls');
    const button = element('button', 'prose-change-action', shown.words.review.commentUnit);
    button.title = shown.words.review.commentCell;
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', () => onCommentUnit({ at, rect: visibleRect(node.getBoundingClientRect()) }));
    controls.append(button);
    return controls;
  }

  function visibleRect(box) {
    const area = root.getBoundingClientRect();
    const [left, top] = [Math.max(box.left, area.left, 0), Math.max(box.top, area.top, 0)];
    const [right, bottom] = [Math.min(box.right, area.right, window.innerWidth), Math.min(box.bottom, area.bottom, window.innerHeight)];
    return { x: left, y: top, width: Math.max(right - left, 0), height: Math.max(bottom - top, 0) };
  }

  function labelText(cell) {
    const { words, notebook } = shown;
    const parts = [words.notebooks[cell.type]];
    if (cell.type === 'code' && notebook.language !== null) parts.push(notebook.language);
    if (cell.count !== null) parts.push(fill(words.notebooks.run, { count: cell.count }));
    return parts.join(SEPARATOR);
  }

  // Markdown as a document, a changed code or raw cell's rows, or the text as code
  function sourceNode(item, cell) {
    const source = item.kind === 'changed' ? item.source : null;
    if (cell.type === 'markdown') {
      const prose = source?.kind === 'prose' ? source.prose : unchangedProse(cell, cell.source);
      return markdownNode(prose, imageLoader(item));
    }
    if (source?.kind === 'lines') {
      const node = element('div', 'notebook-source');
      node.append(renderLines(source.file));
      return node;
    }
    return codeNode(cell.source);
  }

  // the prose model of Markdown that didn't change, kept by the cell or output showing it
  function unchangedProse(owner, text) {
    if (!proses.has(owner)) proses.set(owner, proseDiff(textPatch(text, text), 'markdown'));
    return proses.get(owner);
  }

  // a document's folds open by the rows of its own patch
  function markdownNode(prose, loadImage) {
    const node = element('div', 'notebook-markdown');
    const onToggleFold = (rows) => {
      openedProse.set(prose, [...(openedProse.get(prose) ?? []), ...rows]);
      draw();
    };
    node.append(proseBlocks({ prose, docKind: 'markdown', words: shown.words, loadImage, openRows: openedProse.get(prose) ?? [], onToggleFold }));
    return node;
  }

  // a cell's images: `attachment:` sources from the cell on the side shown, others through the view's loader; a whole cell's on its own side
  function imageLoader(item) {
    const { loadImage } = shown;
    const cells = item.kind === 'changed' ? { old: item.old, new: item.new } : { old: item.cell, new: item.cell };
    const fixed = item.kind === 'removed' ? 'old' : item.kind === 'changed' ? null : 'new';
    return ({ src, side }) => {
      const at = fixed ?? side;
      if (src.startsWith(ATTACHMENT)) {
        const url = attachmentUrl(cells[at], src);
        return Promise.resolve(url === null ? { reason: 'notFound', path: src } : { url });
      }
      return loadImage === null ? Promise.resolve({ reason: 'notFound', path: src }) : loadImage({ src, side: at });
    };
  }

  function outputNode(entry, loadImage) {
    if (entry.kind !== 'changed') {
      const node = plainOutput(entry.output, loadImage);
      if (entry.kind !== 'unchanged') node.classList.add(OUTPUT_MARKS[entry.kind]);
      if (entry.kind === 'removed') node.dataset.deleted = '';
      return node;
    }
    const { old, new: updated, segments } = entry;
    if (updated.kind === 'image') return comparison({ state: 'changed', old: imageSide(old), new: imageSide(updated) });
    if (updated.kind === 'markdown') {
      if (!proses.has(entry)) proses.set(entry, proseDiff(textPatch(old.text, updated.text), 'markdown'));
      return wrapped(markdownNode(proses.get(entry), loadImage));
    }
    if (segments === null) {
      return wrapped(...[plainOutput(old, loadImage), plainOutput(updated, loadImage)].map((node, at) => {
        node.classList.add(at === 0 ? OUTPUT_MARKS.removed : OUTPUT_MARKS.added);
        if (at === 0) node.dataset.deleted = '';
        return node;
      }));
    }
    if (updated.kind === 'error') {
      const node = element('div', 'notebook-output notebook-error');
      node.append(element('div', 'notebook-error-name', `${updated.name}: ${updated.value}`), segmentsNode(old.traceback, updated.traceback, segments));
      return node;
    }
    const node = wrapped(segmentsNode(old.text, updated.text, segments));
    if (updated.kind === 'stream' && updated.name === 'stderr') node.classList.add('notebook-stderr');
    return node;
  }

  function plainOutput(output, loadImage) {
    const { words } = shown;
    switch (output.kind) {
      case 'stream': {
        const node = wrapped(textNode(output.text, output));
        if (output.name === 'stderr') node.classList.add('notebook-stderr');
        return node;
      }
      case 'image': {
        const image = element('img', 'notebook-image');
        Object.assign(image, { alt: '', draggable: false, src: imageSide(output).url });
        return wrapped(image);
      }
      case 'markdown':
        return wrapped(markdownNode(unchangedProse(output, output.text), loadImage));
      case 'text':
        return wrapped(textNode(output.text, output));
      case 'error': {
        const node = element('div', 'notebook-output notebook-error');
        node.append(element('div', 'notebook-error-name', `${output.name}: ${output.value}`), textNode(output.traceback, output));
        return node;
      }
      case 'unshown': {
        const text = output.reason === 'html' ? words.notebooks.htmlNotShown : fill(words.notebooks.typeNotShown, { type: output.type ?? '?' });
        return wrapped(element('div', 'notebook-unshown', text));
      }
      default:
        throw new Error(`No view for the notebook output ${JSON.stringify(output.kind)}`);
    }
  }

  // monospaced text, its first 200 lines until "Show N more lines" opens the rest
  function textNode(text, owner) {
    const node = element('pre', 'notebook-pre');
    const lines = text.split('\n');
    if (lines.length <= MAX_LINES || expanded.has(owner)) {
      node.textContent = text;
      return node;
    }
    node.textContent = lines.slice(0, MAX_LINES).join('\n');
    const rest = lines.length - MAX_LINES;
    const button = element('button', 'notebook-more', fill(shown.words.notebooks.moreLines, { count: rest }));
    button.addEventListener('click', () => {
      expanded.add(owner);
      node.replaceWith(textNode(text, owner));
    });
    const holder = element('div');
    holder.append(node, button);
    return holder;
  }

  // a changed image pair in the window's layout, whose control changes every comparison's
  function comparison(compare) {
    const entry = { holder: element('div', 'notebook-output notebook-compare'), compare };
    comparisons.push(entry);
    drawComparison(entry);
    return entry.holder;
  }

  function drawComparison({ holder, compare }) {
    const changeLayout = (value) => {
      setLayout(value);
      onLayoutChange(value);
    };
    holder.replaceChildren(compareNode(compare, { layout, words: shown.words, onLayoutChange: changeLayout }));
  }

  function setLayout(value) {
    layout = value;
    for (const entry of comparisons) drawComparison(entry);
  }

  return {
    /** Draws a `notebookDiff` result with the top's nodes, cards under cells by index, highlighted cells, the outlined cell, opened rows and image layout. */
    show({
      notebook,
      words,
      top = [],
      cards = new Map(),
      highlight = new Set(),
      current = null,
      commenting = false,
      openRows = [],
      imageLayout = 'sideBySide',
      loadImage = null,
    }) {
      shown = { notebook, words, top, cards, highlight, current, commenting, openRows, loadImage };
      layout = imageLayout;
      draw();
    },
    /** Outlines cell `at`, or none for null, without drawing again. */
    setCurrent(at) {
      if (shown === null) return;
      shown.current = at;
      for (const node of root.querySelectorAll('.notebook-cell[data-unit]')) node.classList.toggle('notebook-current', Number(node.dataset.unit) === at);
    },
    /** Scrolls cell `at` into view; returns false when it doesn't show. */
    revealUnit(at) {
      const node = root.querySelector(`.notebook-cell[data-unit="${at}"]`);
      node?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      return node !== null;
    },
    /** The selected text by cell, deleted text marked, with its rectangle in the page's viewport; null for none. */
    selectedRuns() {
      return selectedUnitRuns(root);
    },
    /** Shows changed images in a layout, `sideBySide` or `blend`, without reporting it to `onLayoutChange`. */
    setImageLayout(value) {
      if (value !== layout) setLayout(value);
    },
    /** Scrolls the first highlighted cell into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.notebook-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
  };
}

function imageSide(output) {
  const padding = output.base64.endsWith('==') ? 2 : output.base64.endsWith('=') ? 1 : 0;
  return { url: `data:${output.type};base64,${output.base64}`, size: Math.floor((output.base64.length * 3) / 4) - padding };
}

function codeNode(text) {
  const node = element('pre', 'notebook-pre notebook-code');
  node.textContent = text;
  return node;
}

// deleted text struck through and inserted text marked
function segmentsNode(oldText, newText, segments) {
  const node = element('pre', 'notebook-pre');
  for (const segment of segments) {
    if (segment.op === 'equal') node.append(newText.slice(...segment.new));
    else if (segment.op === 'delete') node.append(element('del', 'notebook-delete', oldText.slice(...segment.old)));
    else node.append(element('ins', 'notebook-insert', newText.slice(...segment.new)));
  }
  return node;
}

function wrapped(...nodes) {
  const node = element('div', 'notebook-output');
  node.append(...nodes);
  return node;
}

function cardsBlock(cards, modifier = '') {
  const block = element('div', `diff-notes ${modifier}`.trim());
  block.append(...cards);
  return block;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
