/** Draws a prose model as a document, such as rendered Markdown or a code file's shown text, with its changes marked inline, folds and cards. */

import { placeholderReason } from './image-compare.js';
import { changesOf, stackCards } from './prose-comments.js';
import { foldItems } from './prose-diff.js';
import { fill } from './words.js';

const KIND_CLASSES = { changed: 'prose-changed', removed: 'prose-removed', added: 'prose-added' };
const FRONT_MATTER = 'Front matter';
// the narrowest view, in CSS px, whose cards sit in a margin beside the document
const MARGIN_MIN_WIDTH = 760;
// what holds no text of the document: marks, images, placeholders, code blocks' info, change actions and checkboxes
const NOT_TEXT = '.prose-mark, .prose-image, .prose-placeholder, .prose-code-info, .prose-change-actions, input';
// the words a side leaves out of a changed block
const OTHER_SIDE = { new: 'del.prose-delete', old: 'ins.prose-insert' };
const NO_COMMENTS = { top: [], beside: [] };
// a document's class by its kind, where `prose-<kind>` would name another element, and the kinds whose folds count texts
const DOC_CLASSES = { code: 'prose-shown-text' };
const SHOWN_TEXT_KINDS = new Set(['code', 'translations']);

/** Draws a prose model in `root` and returns the view's controls; callbacks get an opened fold's rows, a clicked quote's key and a change's action. */
export function createProseView(root, { onToggleFold = () => {}, onPickComment = () => {}, onChangeAction = () => {} } = {}) {
  root.classList.add('prose');
  // the drawn document, its margin and their holder, the cards beside items, and each item's cards block with the node it hides when empty
  let drawn = null;
  const resized = new ResizeObserver(() => layout());

  // cards beside items sit in the margin when the view is wide enough, else in their items' cards blocks after the notes
  function layout() {
    if (drawn === null || !root.isConnected) return;
    const { holder, doc, margin, beside, blocks } = drawn;
    const wide = beside.length > 0 && root.clientWidth >= MARGIN_MIN_WIDTH;
    holder.classList.toggle('with-margin', wide);
    for (const { item, node } of beside) {
      const parent = wide ? margin : blocks.get(item).block;
      if (node.parentNode !== parent) moveNode(node, parent);
    }
    for (const { block, hidden } of blocks.values()) hidden.hidden = block.childElementCount === 0;
    if (!wide) {
      holder.style.minHeight = '';
      return;
    }
    const origin = holder.getBoundingClientRect().top;
    const entries = beside.map(({ item, node }, at) => ({
      key: at,
      anchor: doc.querySelector(`[data-item="${item}"]`).getBoundingClientRect().top - origin,
      height: node.offsetHeight,
    }));
    const tops = stackCards(entries);
    beside.forEach(({ node }, at) => {
      node.style.top = `${tops.get(at)}px`;
    });
    holder.style.minHeight = `${Math.max(...entries.map(({ key, height }) => tops.get(key) + height))}px`;
  }

  return {
    /** Draws a prose model of a `docKind` document, such as `markdown` or `code`, with its cards, highlights, quotes, folds, images and change actions. */
    show({
      prose,
      docKind,
      words,
      top = [],
      cards = new Map(),
      highlight = new Set(),
      openRows = [],
      loadImage = null,
      comments = NO_COMMENTS,
      current = null,
      changes = false,
    }) {
      const { items } = prose;
      const besideItems = comments.beside.flatMap(({ item, ranges }) => [item, ...ranges.map((range) => range.item)]);
      const kept = [...cards.keys(), ...highlight, ...besideItems].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
      const act = (at) => (change, action, target) => onChangeAction({ at, change, action, rect: plainRect(target.getBoundingClientRect()) });
      const { doc, blocks } = documentNode(prose, {
        docKind,
        words,
        plain: prose.status === 'added',
        top: [...top, ...comments.top],
        cards,
        beside: new Set(comments.beside.map(({ item }) => item)),
        highlight,
        openRows: [...openRows, ...kept],
        onToggleFold,
        loadImage,
        changes: changes ? (item, at) => ({ list: changesOf(item, prose.status), act: act(at) }) : null,
      });
      for (const entry of comments.beside) markQuote(doc, entry, current, onPickComment);
      const margin = element('div', 'prose-margin');
      const holder = element('div', 'prose-layout');
      holder.append(doc, margin);
      root.replaceChildren(holder);
      drawn = { holder, doc, margin, beside: comments.beside, blocks };
      resized.disconnect();
      for (const node of [root, doc, ...comments.beside.map(({ node }) => node)]) resized.observe(node);
      layout();
    },
    /** Places the cards beside items again, for a view whose root was out of the page when it drew. */
    layout,
    /** Scrolls the first highlighted block into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.prose-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
    /** Scrolls the first mark of comment `key`'s quote into view; returns false when none shows. */
    revealQuote(key) {
      const node = [...root.querySelectorAll('.prose-comment-mark')].find((mark) => mark.dataset.mark === String(key));
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== undefined;
    },
    /** Marks comment `key`'s quote as the current one, or none for null, without drawing again. */
    setCurrent(key) {
      for (const mark of root.querySelectorAll('.prose-comment-mark')) mark.classList.toggle('current', mark.dataset.mark === String(key));
    },
    /** The selection's runs in this view, in document order, and their bounding rectangle in the page's viewport; null when it holds none. */
    selectedRuns() {
      return drawn === null ? null : selectedRuns(drawn.doc);
    },
    /** Stops following the view's sizes, for a view whose root leaves the page. */
    dispose() {
      resized.disconnect();
    },
  };
}

/** A prose model's blocks as a node, with inline changes and folds but no margin, cards, highlights or change actions; added or removed ones show plain. */
export function proseBlocks({ prose, docKind, words, loadImage = null, openRows = [], onToggleFold = () => {} }) {
  return documentNode(prose, { docKind, words, plain: prose.status !== 'changed', openRows, onToggleFold, loadImage }).doc;
}

// a model's document with the top's cards, its leaves and its folds, the rows in `openRows` kept open; `blocks` holds each item's cards block
function documentNode(
  prose,
  { docKind, words, plain, top = [], cards = new Map(), beside = new Set(), highlight = new Set(), openRows, onToggleFold, loadImage, changes = null },
) {
  const indices = new Map(prose.items.map((item, at) => [item, at]));
  const doc = element('div', `prose-document ${DOC_CLASSES[docKind] ?? `prose-${docKind}`}`);
  if (top.length > 0) doc.append(cardsBlock(top, 'diff-notes-top'));
  const foldLabel = SHOWN_TEXT_KINDS.has(docKind) ? words.views.foldTexts : words.views.fold;
  const builder = documentBuilder(doc, { words, plain, cards, beside, highlight, onToggleFold, loadImage, changes, foldLabel });
  for (const item of foldItems(prose.items, openRows)) {
    if (item.kind === 'fold') builder.fold(item);
    else builder.leaf(item, indices.get(item));
  }
  return { doc, blocks: builder.blocks };
}

// appends leaves and folds to `doc`, opening and closing the quotes, lists, items and tables that hold them; `blocks` holds each item's cards block
function documentBuilder(doc, { words, plain, cards, beside, highlight, onToggleFold, loadImage, changes, foldLabel }) {
  // the open containers, outermost first: the container, the side its object comes from, and the element holding its children
  const stack = [];
  const parent = () => stack.at(-1)?.node ?? doc;

  // a container from the other side of the same type continues the open one, so a removed list item stays in its list
  function continues(open, container, side) {
    if (open.container === container) return true;
    if (open.side === side || open.container.type !== container.type || container.type === 'item') return false;
    return container.type !== 'list' || (open.container.ordered === container.ordered && open.container.style === container.style);
  }

  function sync(containers, side, removed) {
    let depth = 0;
    while (depth < stack.length && depth < containers.length && continues(stack[depth], containers[depth], side)) depth++;
    stack.length = depth;
    for (; depth < containers.length; depth++) open(containers[depth], side, removed);
  }

  function open(container, side, removed) {
    const entry = { container, side, node: null };
    switch (container.type) {
      case 'quote':
        entry.node = element('blockquote', 'prose-quote');
        break;
      case 'list':
        entry.node = element(container.ordered ? 'ol' : 'ul', 'prose-list');
        if (container.ordered) entry.node.start = container.start;
        if (container.ordered && container.style !== undefined) entry.node.type = container.style;
        Object.assign(entry, { count: container.ordered ? container.start - 1 : 0, counted: new Set() });
        break;
      case 'item':
        entry.node = element('li', container.task === null ? 'prose-item' : 'prose-item prose-task');
        entry.task = container.task;
        numberItem(entry, removed);
        break;
      case 'table': {
        const table = element('table', 'prose-table');
        const [head, body] = [element('thead'), element('tbody')];
        table.append(head, body);
        Object.assign(entry, { node: table, head, body, align: container.align });
        break;
      }
      default:
        throw new Error(`No view for the Markdown container ${JSON.stringify(container.type)}`);
    }
    parent().append(entry.node);
    stack.push(entry);
  }

  // an ordered list's items take their numbers in order, folded ones counted; a removed item shows the number of the item that follows it
  function numberItem(entry, removed) {
    const list = stack.at(-1);
    if (list?.container.type !== 'list' || !list.container.ordered) return;
    if (removed) {
      entry.node.value = list.count + 1;
      return;
    }
    count(list, entry.container);
    entry.node.value = list.count;
  }

  function count(list, item) {
    if (list.counted.has(item)) return;
    list.counted.add(item);
    list.count++;
  }

  const blocks = new Map();

  // an item's change actions: the changes it shows and what a click on one does, or null when it shows none
  function actionsOf(item, at) {
    const shown = changes?.(item, at) ?? null;
    return shown === null || shown.list.length === 0 ? null : { ...shown, words };
  }

  function leaf(item, at) {
    const block = item.kind === 'changed' ? item.new : item.block;
    const side = item.kind === 'removed' ? 'old' : 'new';
    const images = { words, loadImage, side };
    sync(block.containers, side, item.kind === 'removed');
    const actions = actionsOf(item, at);
    const whole = actions?.list[0].whole === true;
    const classes = [plain ? null : KIND_CLASSES[item.kind], highlight.has(at) ? 'prose-highlight' : null, whole ? 'prose-change-block' : null].filter(Boolean);
    const under = cards.get(at) ?? [];
    if (block.type === 'row') {
      row(item, block, at, classes, under, images, actions);
      return;
    }
    const wrapper = element('div', ['prose-block', ...classes].join(' '));
    wrapper.dataset.item = String(at);
    const content = blockElement(block, item, images, whole ? null : actions);
    const holder = stack.at(-1);
    if (holder?.task !== undefined && holder.task !== null) {
      const box = element('input', 'prose-checkbox');
      Object.assign(box, { type: 'checkbox', disabled: true, checked: holder.task === 'done' });
      (block.type === 'paragraph' || block.type === 'heading' ? content : wrapper).prepend(box);
      holder.task = null;
    }
    wrapper.append(content);
    if (item.kind === 'changed' && item.formatting) wrapper.append(element('span', 'prose-mark', words.views.formatting));
    // a removed or added paragraph or heading shows its actions at its text's end, as a change in a block does; other blocks at their corner
    const inline = block.type === 'paragraph' || block.type === 'heading';
    if (whole) (inline ? content : wrapper).append(changeActions(actions.list[0], wrapper, actions, !inline));
    parent().append(wrapper);
    if (under.length === 0 && !beside.has(at)) return;
    const notes = cardsBlock(under);
    blocks.set(at, { block: notes, hidden: notes });
    parent().append(notes);
  }

  function row(item, block, at, classes, under, images, actions) {
    const table = stack.at(-1);
    const tr = element('tr', classes.join(' '));
    tr.dataset.item = String(at);
    const whole = actions?.list[0].whole === true;
    const inCell = (index) => (actions === null || whole ? null : { ...actions, list: actions.list.filter(({ cell }) => cell === index) });
    const cells =
      item.kind === 'changed'
        ? item.cells.map((cell, index) => segmentsContent(cell, images, inCell(index)))
        : block.cells.map((cell) => runsContent(cell, images));
    cells.forEach((content, index) => {
      const cell = element(block.header ? 'th' : 'td');
      const align = table.align[index];
      if (align) cell.style.textAlign = align;
      cell.append(...content);
      tr.append(cell);
    });
    if (item.kind === 'changed' && item.formatting) tr.lastElementChild?.append(element('span', 'prose-mark', words.views.formatting));
    if (whole) tr.lastElementChild?.append(changeActions(actions.list[0], tr, actions, true));
    (block.header ? table.head : table.body).append(tr);
    if (under.length === 0 && !beside.has(at)) return;
    const cardsRow = element('tr', 'prose-cards');
    const cell = element('td');
    cell.colSpan = Math.max(table.align.length, 1);
    const notes = cardsBlock(under);
    cell.append(notes);
    cardsRow.append(cell);
    (block.header ? table.head : table.body).append(cardsRow);
    blocks.set(at, { block: notes, hidden: cardsRow });
  }

  // a fold shows in the containers its items share, and counts the ordered list items it hides
  function fold({ items }) {
    const shared = items.map((item) => item.block.containers).reduce(commonPrefix);
    sync(shared, 'new', false);
    const list = stack.at(-1);
    if (list?.container.type === 'list') {
      for (const { block } of items) {
        const item = block.containers[shared.length];
        if (item?.type === 'item') count(list, item);
      }
    }
    const button = element('button', 'prose-fold', fill(foldLabel, { count: items.length }));
    button.addEventListener('click', () => onToggleFold(items.flatMap((item) => item.rows)));
    const holder = parent();
    if (list?.container.type === 'table') {
      const tr = element('tr', 'prose-fold-row');
      const cell = element('td');
      cell.colSpan = Math.max(list.align.length, 1);
      cell.append(button);
      tr.append(cell);
      list.body.append(tr);
    } else if (list?.container.type === 'list') {
      const li = element('li', 'prose-fold-item');
      li.append(button);
      holder.append(li);
    } else {
      holder.append(button);
    }
  }

  return { leaf, fold, blocks };
}

// a block's element, its content from its runs or text, or from a changed pair's segments with their changes' actions
function blockElement(block, item, images, actions) {
  const content = () =>
    item.kind === 'changed' ? segmentsContent(item.segments ?? [], images, actions) : runsContent(block.runs ?? [{ text: block.text ?? '' }], images);
  switch (block.type) {
    case 'heading':
      return withContent(element(`h${block.level}`, 'prose-heading'), content());
    case 'paragraph':
      return withContent(element('p', 'prose-paragraph'), content());
    case 'code': {
      const node = element('div', 'prose-code');
      if (block.info !== '') node.append(element('div', 'prose-code-info', block.info));
      const pre = element('pre');
      pre.append(withContent(element('code'), content()));
      node.append(pre);
      return node;
    }
    case 'frontMatter': {
      const node = element('div', 'prose-code prose-front-matter');
      node.append(element('div', 'prose-code-info', FRONT_MATTER));
      const pre = element('pre');
      pre.append(withContent(element('code'), content()));
      node.append(pre);
      return node;
    }
    case 'html':
      return withContent(element('pre', 'prose-html'), content());
    case 'rule':
      return element('hr', 'prose-rule');
    default:
      throw new Error(`No view for the Markdown block ${JSON.stringify(block.type)}`);
  }
}

// a changed pair's deleted words show the old version's images; each change's segments share a holder ending in its actions
function segmentsContent(segments, images, actions = null) {
  const nodes = segments.map(({ op, runs }) => {
    if (op === 'equal') {
      const span = element('span');
      span.append(...runsContent(runs, images));
      return span;
    }
    const node = element(op === 'delete' ? 'del' : 'ins', op === 'delete' ? 'prose-delete' : 'prose-insert');
    node.append(...runsContent(runs, op === 'delete' ? { ...images, side: 'old' } : images));
    return node;
  });
  if (actions === null) return nodes;
  const result = [];
  let at = 0;
  for (const change of actions.list) {
    const holder = element('span', 'prose-change');
    holder.append(...nodes.slice(change.start, change.end), changeActions(change, holder, actions, false));
    result.push(...nodes.slice(at, change.start), holder);
    at = change.end;
  }
  return [...result, ...nodes.slice(at)];
}

// Undo this and Keep this, shown while the pointer is on the change; they take no focus, so a selection stays
function changeActions(change, target, { act, words }, corner) {
  const holder = element('span', corner ? 'prose-change-actions prose-change-whole' : 'prose-change-actions');
  const buttons = element('span', 'prose-change-buttons');
  for (const [action, label] of [
    ['undo', words.review.undoThis],
    ['keep', words.review.keepThis],
  ]) {
    const button = element('button', 'prose-change-action', label);
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', (event) => {
      event.stopPropagation();
      act(change, action, target);
    });
    buttons.append(button);
  }
  holder.append(buttons);
  return holder;
}

// marks a beside entry's ranges in its items' text on its side, which a click makes current; a new comment's editor marks its quote too
function markQuote(doc, { key, ranges, side = 'new' }, current, onPick) {
  for (const { item, start, end } of ranges) {
    const leaf = doc.querySelector(`[data-item="${item}"]`);
    if (leaf === null || start >= end) continue;
    const chars = sideChars(leaf, side);
    const spans = normalizedSpans(chars.text);
    if (end > spans.length) continue;
    const pieces = new Map();
    for (let at = spans[start].start; at < spans[end - 1].end; at++) {
      const place = chars.places[at];
      if (place === null) continue;
      const piece = pieces.get(place.node);
      if (piece === undefined) pieces.set(place.node, { from: place.offset, to: place.offset + 1 });
      else piece.to = place.offset + 1;
    }
    for (const [node, { from, to }] of pieces) {
      const mark = element('mark', key === null ? 'prose-comment-mark editing' : 'prose-comment-mark');
      mark.dataset.mark = String(key);
      if (key !== null && key === current) mark.classList.add('current');
      mark.addEventListener('click', (event) => {
        event.stopPropagation();
        if (key !== null && document.getSelection()?.isCollapsed !== false) onPick(key);
      });
      wrapText(node, from, to, mark);
    }
  }
}

// a leaf's characters on a side as itemText reads them, each with its text node and offset; breaks and cells' gaps have no place
function sideChars(leaf, side) {
  let text = '';
  const places = [];
  eachText(leaf, side, (piece) => {
    if (piece.gap !== undefined) {
      text += piece.gap;
      places.push(null);
      return;
    }
    text += piece.node.data;
    for (let offset = 0; offset < piece.node.length; offset++) places.push({ node: piece.node, offset });
  });
  return { text, places };
}

// each character of a text normalized as quotes are, as the span of raw characters it stands for: a space stands for its whole run
function normalizedSpans(text) {
  const spans = [];
  let space = null;
  for (let at = 0; at < text.length; at++) {
    if (/\s/.test(text[at])) {
      if (spans.length > 0 && space === null) space = { start: at, end: at + 1 };
      else if (space !== null) space.end = at + 1;
      continue;
    }
    if (space !== null) spans.push(space);
    space = null;
    spans.push({ start: at, end: at + 1 });
  }
  return spans;
}

// visits a leaf's text nodes in document order, with breaks and the gaps between table cells; `side` leaves out the other side's words
function eachText(node, side, visit, deleted = false) {
  for (const child of node.childNodes) {
    if (child.nodeType === Node.TEXT_NODE) {
      visit({ node: child, deleted });
      continue;
    }
    if (child.nodeType !== Node.ELEMENT_NODE || child.matches(NOT_TEXT) || (side !== null && child.matches(OTHER_SIDE[side]))) continue;
    if (child.tagName === 'BR') visit({ gap: '\n', node: child, deleted });
    else {
      if ((child.tagName === 'TD' || child.tagName === 'TH') && child.previousElementSibling !== null) visit({ gap: ' ', node: child, deleted });
      eachText(child, side, visit, deleted || child.matches('del.prose-delete'));
    }
  }
}

// the selection's characters in each leaf, as runs of one item and one kind of text, in document order
function selectedRuns(doc) {
  const selection = document.getSelection();
  if (selection === null || selection.isCollapsed) return null;
  const runs = [];
  const rects = [];
  for (let at = 0; at < selection.rangeCount; at++) {
    const range = selection.getRangeAt(at);
    if (!range.intersectsNode(doc)) continue;
    rects.push(...range.getClientRects());
    for (const leaf of doc.querySelectorAll('[data-item]')) {
      if (!range.intersectsNode(leaf)) continue;
      const item = Number(leaf.dataset.item);
      const removed = leaf.classList.contains('prose-removed');
      eachText(leaf, null, ({ node, gap, deleted }) => {
        if (!range.intersectsNode(node)) return;
        const text = gap ?? node.data.slice(node === range.startContainer ? range.startOffset : 0, node === range.endContainer ? range.endOffset : undefined);
        if (text === '') return;
        const kind = { item, deleted: removed || deleted };
        const last = runs.at(-1);
        if (last?.item === kind.item && last.deleted === kind.deleted) last.text += text;
        else runs.push({ ...kind, text });
      });
    }
  }
  const shown = rects.filter((rect) => rect.width > 0 || rect.height > 0);
  if (runs.length === 0 || shown.length === 0) return null;
  const [left, top] = [Math.min(...shown.map((rect) => rect.left)), Math.min(...shown.map((rect) => rect.top))];
  const [right, bottom] = [Math.max(...shown.map((rect) => rect.right)), Math.max(...shown.map((rect) => rect.bottom))];
  return { runs, rect: { x: left, y: top, width: right - left, height: bottom - top } };
}

function wrapText(node, from, to, mark) {
  let target = node;
  if (from > 0) target = target.splitText(from);
  if (to - from < target.length) target.splitText(to - from);
  target.replaceWith(mark);
  mark.append(target);
}

// moves a card, keeping the focus of an editor in it
function moveNode(node, parent) {
  const focused = node.contains(document.activeElement) ? document.activeElement : null;
  parent.append(node);
  focused?.focus({ preventScroll: true });
}

function plainRect({ x, y, width, height }) {
  return { x, y, width, height };
}

function runsContent(runs, images) {
  return runs.map((run) => runNode(run, images));
}

// a run's text in its formatting, or a placeholder's box; a link shows its address as its title and never navigates
function runNode(run, images) {
  if (run.break) return element('br');
  if (run.image !== undefined) {
    const image = imageNode(run, images);
    return run.link === undefined ? image : link(image, run.link);
  }
  if (run.placeholder !== undefined) {
    const box = placeholderNode(run.placeholder, images.words);
    return run.link === undefined ? box : link(box, run.link);
  }
  let node = document.createTextNode(run.text);
  if (run.code) node = wrap('code', 'prose-code-span', node);
  if (run.strike) node = wrap('s', null, node);
  if (run.underline) node = wrap('u', null, node);
  if (run.em) node = wrap('em', null, node);
  if (run.strong) node = wrap('strong', null, node);
  return run.link === undefined ? node : link(node, run.link);
}

// an image shows its alt text, or its file name, until its loader gives its URL or a placeholder's reason
function imageNode(run, { words, loadImage, side }) {
  const alt = run.text || run.image.src.slice(run.image.src.lastIndexOf('/') + 1);
  const holder = element('span', 'prose-image', alt);
  holder.title = run.image.title === null ? run.image.src : `${run.image.title} · ${run.image.src}`;
  if (loadImage === null) return holder;
  const placeholder = (result) => {
    holder.classList.add('prose-image-missing');
    holder.replaceChildren(element('span', 'prose-image-alt', alt), element('span', 'prose-image-reason', placeholderReason(result, words)));
  };
  loadImage({ src: run.image.src, side }).then((result) => {
    if (result.url === undefined) {
      placeholder(result);
      return;
    }
    const picture = element('img', 'prose-picture');
    Object.assign(picture, { alt, src: result.url, draggable: false });
    picture.addEventListener('error', () => placeholder({ reason: 'undecodable' }));
    holder.classList.add('prose-image-loaded');
    holder.replaceChildren(picture);
  });
  return holder;
}

function placeholderNode(kind, words) {
  if (!Object.hasOwn(words.placeholders, kind)) throw new Error(`No placeholder text for ${JSON.stringify(kind)}`);
  return element('span', 'prose-placeholder', words.placeholders[kind]);
}

function link(node, address) {
  const span = wrap('span', 'prose-link', node);
  span.title = address;
  return span;
}

function wrap(tag, className, node) {
  const wrapper = element(tag, className);
  wrapper.append(node);
  return wrapper;
}

function withContent(node, content) {
  node.append(...content);
  return node;
}

function commonPrefix(a, b) {
  let length = 0;
  while (length < a.length && length < b.length && a[length] === b[length]) length++;
  return a.slice(0, length);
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
