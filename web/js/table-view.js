/** Table view and Spreadsheet view: draws a table view's sheets as grids with their changes marked, folds, counts and cards under rows. */

import { countsText, foldRows, gridItems, shownText } from './table-diff.js';
import { fill } from './words.js';

const ROW_CLASSES = { changed: 'table-row-changed', removed: 'table-row-removed', added: 'table-row-added' };
const CELL_CLASSES = { changed: 'table-cell-changed', removed: 'table-cell-removed', added: 'table-cell-added' };
const COLUMN_CLASSES = { removed: 'table-cell-removed', added: 'table-cell-added' };
const PAIRED = new Set(['changed', 'renamed']);

/** Creates the table view in `root`; `onToggleFold(rows)` reports a fold opened or closed by the hunk rows it holds. */
export function createTableView(root, { onToggleFold = () => {} } = {}) {
  root.classList.add('table-view');
  // the arguments of the last draw, and the rows and unchanged sheets opened by a click, which hold no hunk rows in a workbook
  let shown = null;
  const opened = new WeakSet();
  const resized = new ResizeObserver(() => fitWidth());

  // what scrolls sideways with the grid keeps to the visible width
  function fitWidth() {
    root.style.setProperty('--table-visible-width', `${root.clientWidth}px`);
  }

  function draw() {
    const { table, words, top = [], cards = new Map(), highlight = new Set(), openRows = [] } = shown;
    const content = element('div', 'table-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const csv = table.sheets.length === 1 && table.sheets[0].name === null;
    const grid = { words, cards: new Map(), highlight: new Set(), openRows, plain: table.status !== 'changed' };
    if (csv) {
      const [{ table: only }] = table.sheets;
      const counts = countsText(only.counts, words);
      if (table.status === 'changed') content.append(element('div', 'table-counts', counts === '' ? words.tables.noChange : counts));
      // a table whose cells didn't change shows its grid only for the cards and targets on its rows
      if (table.status !== 'changed' || counts !== '' || cards.size + highlight.size > 0) content.append(sheetGrid(only, { ...grid, cards, highlight }));
    } else {
      content.append(...workbook(table, grid));
    }
    root.replaceChildren(content);
  }

  function workbook(table, grid) {
    const { words } = grid;
    const nodes = [];
    const paired = table.sheets.filter((sheet) => PAIRED.has(sheet.status) && sheet.table !== null);
    const counts = countsText(sumCounts(paired.map((sheet) => sheet.table.counts)), words);
    if (table.status === 'changed' && counts !== '') nodes.push(element('div', 'table-counts', counts));
    const unchanged = table.sheets.filter((sheet) => sheet.status === 'unchanged' && sheet.table !== null);
    const notShown = table.sheets.filter((sheet) => sheet.table === null);
    for (const sheet of table.sheets) {
      if (sheet.table === null || (sheet.status === 'unchanged' && !opened.has(sheet))) continue;
      const plain = grid.plain || sheet.status === 'added' || sheet.status === 'removed';
      nodes.push(sheetHeading(sheet, words, !grid.plain), sheetGrid(sheet.table, { ...grid, plain }));
    }
    if (unchanged.length > 0) {
      const line = element('div', 'table-sheets', fill(words.tables.unchangedSheets, { count: unchanged.length }));
      for (const sheet of unchanged) {
        const button = element('button', 'table-sheet-name', sheet.name);
        button.setAttribute('aria-pressed', String(opened.has(sheet)));
        button.addEventListener('click', () => {
          if (opened.has(sheet)) opened.delete(sheet);
          else opened.add(sheet);
          draw();
        });
        line.append(' ', button);
      }
      nodes.push(line);
    }
    if (notShown.length > 0) {
      const names = notShown.map((sheet) => sheet.name).join(', ');
      nodes.push(element('div', 'table-sheets', fill(words.tables.notShown, { count: notShown.length, names })));
    }
    return nodes;
  }

  // a grid with its letters and header sticky, its rows folded but for those holding a card, a highlight or an opened hunk row
  function sheetGrid(table, { words, cards, highlight, openRows, plain }) {
    const items = gridItems(table);
    if (items.length === 0) return element('div', 'table-empty', words.tables.noCells);
    const indices = new Map(items.map((item, at) => [item, at]));
    const kept = [...cards.keys(), ...highlight].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
    const width = table.columns.length + 1;
    const grid = element('table', 'table-grid');
    const head = element('thead');
    const letters = element('tr', 'table-letters');
    letters.append(element('th', 'table-corner'));
    for (const column of table.columns) letters.append(element('th', plain ? '' : (COLUMN_CLASSES[column.status] ?? ''), column.letter));
    head.append(letters);
    const body = element('tbody');
    const row = (item, parent) => {
      const at = indices.get(item);
      parent.append(rowNode(item, { words, plain, highlighted: highlight.has(at), header: parent === head }));
      const under = cards.get(at) ?? [];
      if (under.length > 0) body.append(spanning(width, cardsBlock(under), 'table-cards'));
    };
    if (table.header !== null) row(table.header, head);
    for (const item of unfolded(foldRows(table.items, [...openRows, ...kept]))) {
      if (item.kind !== 'fold') {
        row(item, body);
        continue;
      }
      const button = element('button', 'table-fold', fill(words.tables.fold, { count: item.items.length }));
      button.addEventListener('click', () => {
        for (const folded of item.items) opened.add(folded);
        onToggleFold(item.items.flatMap((folded) => folded.rows));
      });
      body.append(spanning(width, button, 'table-fold-row'));
    }
    grid.append(head, body);
    const holder = element('div', 'table-holder');
    holder.append(grid);
    return holder;
  }

  // folds the user opened in a workbook, whose rows hold no hunk rows, stay open
  function unfolded(items) {
    return items.flatMap((item) => (item.kind === 'fold' && item.items.some((folded) => opened.has(folded)) ? item.items : [item]));
  }

  return {
    /** Draws a table view with the top's nodes, the cards under items by index, highlighted items and the hunk rows whose folds stay open. */
    show({ table, words, top = [], cards = new Map(), highlight = new Set(), openRows = [] }) {
      shown = { table, words, top, cards, highlight, openRows };
      fitWidth();
      resized.disconnect();
      resized.observe(root);
      draw();
    },
    /** Scrolls the first highlighted row into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.table-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
    /** Stops following the view's size, for a view whose root leaves the page. */
    dispose() {
      resized.disconnect();
    },
  };
}

// an added or deleted workbook's sheets show no status, which the file's header gives
function sheetHeading(sheet, words, marked) {
  const heading = element('div', 'table-sheet-heading');
  heading.append(element('span', 'table-sheet-title', sheet.name));
  const status = marked ? sheetStatus(sheet, words) : null;
  if (status !== null) heading.append(element('span', `table-sheet-status table-sheet-${sheet.status}`, status));
  const counts = PAIRED.has(sheet.status) ? countsText(sheet.table.counts, words) : '';
  if (counts !== '') heading.append(element('span', 'table-sheet-counts', counts));
  return heading;
}

function sheetStatus(sheet, words) {
  if (sheet.status === 'added') return words.tables.sheetAdded;
  if (sheet.status === 'removed') return words.tables.sheetRemoved;
  return sheet.oldName === null ? null : fill(words.tables.renamedFrom, { name: sheet.oldName });
}

// a row's number, the old one for a removed row, then its cells
function rowNode(item, { words, plain, highlighted, header }) {
  const classes = [header ? 'table-header' : null, plain ? null : ROW_CLASSES[item.kind], highlighted ? 'table-highlight' : null].filter(Boolean);
  const tr = element('tr', classes.join(' '));
  tr.append(element('th', 'table-num', String(item.number)));
  for (const cell of item.cells) tr.append(cellNode(cell, words, plain));
  return tr;
}

function cellNode(cell, words, plain) {
  const td = element('td', plain ? '' : (CELL_CLASSES[cell.status] ?? ''));
  const text = shownText(cell.text);
  if (plain || cell.status !== 'changed') {
    td.textContent = text.text;
    if (text.full !== null) td.title = text.full;
    return td;
  }
  if (cell.old !== cell.text) {
    const old = shownText(cell.old);
    const del = element('del', 'table-old', old.text);
    if (old.full !== null) del.title = old.full;
    td.append(del, ' ');
  }
  const value = element('span', 'table-new', text.text);
  if (text.full !== null) value.title = text.full;
  td.append(value);
  if (cell.old === cell.text && cell.formula !== undefined) {
    const mark = element('span', 'table-mark', words.tables.formulaChanged);
    const formula = (value) => (value === null ? words.tables.noFormula : `=${value}`);
    mark.title = fill(words.tables.formulas, { old: formula(cell.formula.old), new: formula(cell.formula.new) });
    td.append(' ', mark);
  }
  return td;
}

function sumCounts(all) {
  const sum = { cells: 0, rowsAdded: 0, rowsRemoved: 0, columnsAdded: 0, columnsRemoved: 0 };
  for (const counts of all) for (const name of Object.keys(sum)) sum[name] += counts[name];
  return sum;
}

// a full-width row whose content keeps to the visible width as the grid scrolls sideways
function spanning(width, content, className) {
  const tr = element('tr', className);
  const td = element('td');
  td.colSpan = width;
  const inner = element('div', 'table-span');
  inner.append(content);
  td.append(inner);
  tr.append(td);
  return tr;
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
