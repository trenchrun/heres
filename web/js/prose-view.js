/** Rendered Markdown and Reading view: draws a prose model as a document with its changes marked inline, its folds and the cards under its blocks. */

import { foldItems } from './prose-diff.js';
import { fill } from './words.js';

const KIND_CLASSES = { changed: 'prose-changed', removed: 'prose-removed', added: 'prose-added' };
const FRONT_MATTER = 'Front matter';

/** Draws a prose model in `root`: items, folds, marks and cards under items; returns the view's controls. `onToggleFold` gets an opened fold's rows. */
export function createProseView(root, { onToggleFold = () => {} } = {}) {
  root.classList.add('prose');

  return {
    /** Draws a `proseDiff` result of a `markdown` or `text` document: cards at the top and by item index, highlighted items, opened folds' rows. */
    show({ prose, docKind, words, top = [], cards = new Map(), highlight = new Set(), openRows = [] }) {
      const { items } = prose;
      const indices = new Map(items.map((item, at) => [item, at]));
      const kept = [...cards.keys(), ...highlight].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
      const doc = element('div', `prose-document prose-${docKind}`);
      if (top.length > 0) doc.append(cardsBlock(top, 'diff-notes-top'));
      const builder = documentBuilder(doc, {
        words,
        plain: prose.status === 'added',
        cards,
        highlight,
        onToggleFold,
      });
      for (const item of foldItems(items, [...openRows, ...kept])) {
        if (item.kind === 'fold') builder.fold(item);
        else builder.leaf(item, indices.get(item));
      }
      root.replaceChildren(doc);
    },
    /** Scrolls the first highlighted block into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.prose-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
  };
}

// appends leaves and folds to `doc`, opening and closing the quotes, lists, items and tables that hold them
function documentBuilder(doc, { words, plain, cards, highlight, onToggleFold }) {
  // the open containers, outermost first: the container, the side its object comes from, and the element holding its children
  const stack = [];
  const parent = () => stack.at(-1)?.node ?? doc;

  // a container from the other side of the same type continues the open one, so a removed list item stays in its list
  function continues(open, container, side) {
    if (open.container === container) return true;
    if (open.side === side || open.container.type !== container.type || container.type === 'item') return false;
    return container.type !== 'list' || open.container.ordered === container.ordered;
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

  function leaf(item, at) {
    const block = item.kind === 'changed' ? item.new : item.block;
    const side = item.kind === 'removed' ? 'old' : 'new';
    sync(block.containers, side, item.kind === 'removed');
    const classes = [plain ? null : KIND_CLASSES[item.kind], highlight.has(at) ? 'prose-highlight' : null].filter(Boolean);
    const under = cards.get(at) ?? [];
    if (block.type === 'row') {
      row(item, block, at, classes, under);
      return;
    }
    const wrapper = element('div', ['prose-block', ...classes].join(' '));
    wrapper.dataset.item = String(at);
    const content = blockElement(block, item);
    const holder = stack.at(-1);
    if (holder?.task !== undefined && holder.task !== null) {
      const box = element('input', 'prose-checkbox');
      Object.assign(box, { type: 'checkbox', disabled: true, checked: holder.task === 'done' });
      (block.type === 'paragraph' || block.type === 'heading' ? content : wrapper).prepend(box);
      holder.task = null;
    }
    wrapper.append(content);
    if (item.kind === 'changed' && item.formatting) wrapper.append(element('span', 'prose-mark', words.views.formatting));
    parent().append(wrapper);
    if (under.length > 0) parent().append(cardsBlock(under));
  }

  function row(item, block, at, classes, under) {
    const table = stack.at(-1);
    const tr = element('tr', classes.join(' '));
    tr.dataset.item = String(at);
    const cells = item.kind === 'changed' ? item.cells.map(segmentsContent) : block.cells.map(runsContent);
    cells.forEach((content, index) => {
      const cell = element(block.header ? 'th' : 'td');
      const align = table.align[index];
      if (align) cell.style.textAlign = align;
      cell.append(...content);
      tr.append(cell);
    });
    if (item.kind === 'changed' && item.formatting) tr.lastElementChild?.append(element('span', 'prose-mark', words.views.formatting));
    (block.header ? table.head : table.body).append(tr);
    if (under.length === 0) return;
    const cardsRow = element('tr', 'prose-cards');
    const cell = element('td');
    cell.colSpan = Math.max(table.align.length, 1);
    cell.append(cardsBlock(under));
    cardsRow.append(cell);
    (block.header ? table.head : table.body).append(cardsRow);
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
    const button = element('button', 'prose-fold', fill(words.views.fold, { count: items.length }));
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

  return { leaf, fold };
}

// a block's element, its content from its runs or text, or from a changed pair's segments
function blockElement(block, item) {
  const content = () => (item.kind === 'changed' ? segmentsContent(item.segments ?? []) : runsContent(block.runs ?? [{ text: block.text ?? '' }]));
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

function segmentsContent(segments) {
  return segments.map(({ op, runs }) => {
    if (op === 'equal') {
      const span = element('span');
      span.append(...runsContent(runs));
      return span;
    }
    const node = element(op === 'delete' ? 'del' : 'ins', op === 'delete' ? 'prose-delete' : 'prose-insert');
    node.append(...runsContent(runs));
    return node;
  });
}

function runsContent(runs) {
  return runs.map(runNode);
}

// a run's text in its formatting; a link shows its address as its title and never navigates, an image its alt text until images load
function runNode(run) {
  if (run.break) return element('br');
  if (run.image !== undefined) {
    const image = element('span', 'prose-image', run.text || run.image.src.slice(run.image.src.lastIndexOf('/') + 1));
    image.title = run.image.title === null ? run.image.src : `${run.image.title} · ${run.image.src}`;
    return run.link === undefined ? image : link(image, run.link);
  }
  let node = document.createTextNode(run.text);
  if (run.code) node = wrap('code', 'prose-code-span', node);
  if (run.strike) node = wrap('s', null, node);
  if (run.em) node = wrap('em', null, node);
  if (run.strong) node = wrap('strong', null, node);
  return run.link === undefined ? node : link(node, run.link);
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
