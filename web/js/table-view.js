/** Table view and Spreadsheet view: draws a table view's sheets as grids with their changes marked, folds, counts, cards, comments and the cell selection. */

import { tableChangesOf } from './table-comments.js';
import { countsText, foldRows, gridItems, shownText } from './table-diff.js';
import { fill } from './words.js';

const ROW_CLASSES = { changed: 'table-row-changed', removed: 'table-row-removed', added: 'table-row-added' };
const CELL_CLASSES = { changed: 'table-cell-changed', removed: 'table-cell-removed', added: 'table-cell-added' };
const COLUMN_CLASSES = { removed: 'table-cell-removed', added: 'table-cell-added' };
const PAIRED = new Set(['changed', 'renamed']);
const NO_COMMENTS = { under: new Map(), headings: new Map(), highlights: [] };
const EDGES = ['top', 'bottom', 'left', 'right'];
// the classes of the selection and the comments' highlights, which `paint` sets on cells without drawing again
const MARKS = [
  'table-selected',
  'table-selected-head',
  'table-commented',
  'table-commented-current',
  ...EDGES.flatMap((edge) => [`table-sel-${edge}`, `table-cur-${edge}`]),
];

/** Creates the table view in `root`; callbacks get a fold opened by the hunk rows it holds, a sheet's Comment, and Undo this or Keep this on a change. */
export function createTableView(root, { onToggleFold = () => {}, onCommentSheet = () => {}, onChangeAction = () => {} } = {}) {
  root.classList.add('table-view');
  // the arguments of the last draw, and the rows and unchanged sheets opened by a click, which hold no hunk rows in a workbook
  let shown = null;
  const opened = new WeakSet();
  // the cell selection: its sheet, the cell it starts from, the cell it extends to, and whether it spans whole `rows` or `columns`, else `cells`
  let selection = null;
  // each drawn grid by sheet index: its item rows by grid item index, its letters row, and its counts of items and columns
  let grids = new Map();
  let shiftPressed = false;
  const resized = new ResizeObserver(() => fitWidth());

  // what scrolls sideways with the grid keeps to the visible width
  function fitWidth() {
    root.style.setProperty('--table-visible-width', `${root.clientWidth}px`);
  }

  const highlightsOf = (sheet) => shown.comments.highlights.filter((entry) => entry.sheet === sheet);
  const holds = (sheet) => shown.comments.under.has(sheet) || shown.comments.headings.has(sheet) || highlightsOf(sheet).length > 0;

  function draw() {
    const { table, words, top, cards, highlight } = shown;
    grids = new Map();
    root.classList.toggle('table-selectable', shown.selectable);
    const content = element('div', 'table-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const csv = table.sheets.length === 1 && table.sheets[0].name === null;
    const grid = { words, plain: table.status !== 'changed' };
    if (csv) {
      const [{ table: only }] = table.sheets;
      const counts = countsText(only.counts, words);
      if (table.status === 'changed') content.append(element('div', 'table-counts', counts === '' ? words.tables.noChange : counts));
      // a table whose cells didn't change shows its grid only for the cards and targets on its rows
      if (table.status !== 'changed' || counts !== '' || cards.size + highlight.size > 0 || holds(0)) {
        content.append(sheetGrid(0, only, { ...grid, cards, highlight }));
      }
    } else {
      content.append(...workbook(table, grid));
    }
    root.replaceChildren(content);
    if (selection !== null && !fits(selection)) selection = null;
    paint();
  }

  function workbook(table, grid) {
    const { words } = grid;
    const nodes = [];
    const paired = table.sheets.filter((sheet) => PAIRED.has(sheet.status) && sheet.table !== null);
    const counts = countsText(sumCounts(paired.map((sheet) => sheet.table.counts)), words);
    if (table.status === 'changed' && counts !== '') nodes.push(element('div', 'table-counts', counts));
    // an unchanged sheet holding a card, the editor or a highlight shows open
    const open = (sheet, index) => sheet.status !== 'unchanged' || opened.has(sheet) || holds(index);
    const unchanged = table.sheets.flatMap((sheet, index) => (sheet.status === 'unchanged' && sheet.table !== null ? [[sheet, index]] : []));
    const notShown = table.sheets.filter((sheet) => sheet.table === null);
    table.sheets.forEach((sheet, index) => {
      if (sheet.table === null || !open(sheet, index)) return;
      const plain = grid.plain || sheet.status === 'added' || sheet.status === 'removed';
      const heading = sheetHeading(sheet, words, !grid.plain);
      const body = sheetGrid(index, sheet.table, { ...grid, plain });
      if (shown.selectable) heading.append(sheetComment(index, heading, body, words));
      nodes.push(heading);
      const cards = shown.comments.headings.get(index) ?? [];
      if (cards.length > 0) nodes.push(cardsBlock(cards, 'table-heading-cards'));
      nodes.push(body);
    });
    if (unchanged.length > 0) {
      const line = element('div', 'table-sheets', fill(words.tables.unchangedSheets, { count: unchanged.length }));
      for (const [sheet, index] of unchanged) {
        const button = element('button', 'table-sheet-name', sheet.name);
        button.setAttribute('aria-pressed', String(open(sheet, index)));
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

  // Comment at a heading's end, shown while the pointer is on it; it takes no focus, and gives the heading's and the grid's visible rectangle
  function sheetComment(sheet, heading, body, words) {
    const button = element('button', 'table-sheet-comment', words.review.commentUnit);
    button.title = words.review.commentSheet;
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', () => onCommentSheet({ sheet, rect: visibleRect([heading, body].map((node) => node.getBoundingClientRect())) }));
    return button;
  }

  // a grid with its letters and header sticky, its rows folded but for those holding a card, a comment, a highlight or an opened hunk row
  function sheetGrid(sheet, table, { words, cards = new Map(), highlight = new Set(), plain }) {
    const items = gridItems(table);
    if (items.length === 0) return element('div', 'table-empty', words.tables.noCells);
    const indices = new Map(items.map((item, at) => [item, at]));
    const under = shown.comments.under.get(sheet) ?? new Map();
    const kept = [...cards.keys(), ...highlight].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
    const held = new Set([...under.keys(), ...highlightsOf(sheet).flatMap((entry) => entry.items)].map((at) => items[at]));
    const offered = shown.changes ? (at) => tableChangesOf(shown.table, sheet, at) : () => [];
    const width = table.columns.length + 1;
    const grid = element('table', 'table-grid');
    grid.dataset.sheet = String(sheet);
    const head = element('thead');
    const letters = element('tr', 'table-letters');
    letters.append(element('th', 'table-corner'));
    for (const column of table.columns) letters.append(element('th', plain ? '' : (COLUMN_CLASSES[column.status] ?? ''), column.letter));
    head.append(letters);
    const body = element('tbody');
    const rows = new Map();
    const row = (item, parent) => {
      const at = indices.get(item);
      const tr = rowNode(item, { words, plain, highlighted: highlight.has(at), header: parent === head });
      tr.dataset.at = String(at);
      for (const change of offered(at)) addChangeActions(tr, { sheet, at, change }, words);
      rows.set(at, tr);
      parent.append(tr);
      const nodes = [...(cards.get(at) ?? []), ...(under.get(at) ?? [])];
      if (nodes.length > 0) body.append(spanning(width, cardsBlock(nodes), 'table-cards'));
    };
    if (table.header !== null) row(table.header, head);
    for (const item of unfolded(foldRows(table.items, [...shown.openRows, ...kept], held))) {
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
    grids.set(sheet, { rows, letters, items: items.length, columns: table.columns.length });
    const holder = element('div', 'table-holder');
    holder.append(grid);
    return holder;
  }

  // Undo this and Keep this on a changed cell's corner, or beside an added or removed row's number; they take no focus, so a selection stays
  function addChangeActions(tr, { sheet, at, change }, words) {
    const target = change.row ? tr.cells[0] : tr.cells[change.column + 1];
    const buttons = element('span', 'table-change-buttons');
    for (const [action, label] of [
      ['undo', words.review.undoThis],
      ['keep', words.review.keepThis],
    ]) {
      const button = element('button', 'prose-change-action', label);
      button.addEventListener('mousedown', (event) => event.preventDefault());
      button.addEventListener('click', (event) => {
        event.stopPropagation();
        onChangeAction({ sheet, at, change, action, rect: plainRect((change.row ? tr : target).getBoundingClientRect()) });
      });
      buttons.append(button);
    }
    target.classList.add('table-change');
    target.append(buttons);
  }

  // folds the user opened in a workbook, whose rows hold no hunk rows, stay open
  function unfolded(items) {
    return items.flatMap((item) => (item.kind === 'fold' && item.items.some((folded) => opened.has(folded)) ? item.items : [item]));
  }

  function fits({ sheet, anchor, focus }) {
    const grid = grids.get(sheet);
    return grid !== undefined && [anchor, focus].every(({ row, column }) => row < grid.items && column < grid.columns);
  }

  function rectOf({ sheet, anchor, focus, by }) {
    const grid = grids.get(sheet);
    const rows = by === 'columns' ? [0, grid.items - 1] : ordered(anchor.row, focus.row);
    const columns = by === 'rows' ? [0, grid.columns - 1] : ordered(anchor.column, focus.column);
    return { sheet, rows, columns };
  }

  // the cell, row number or column letter of a grid in the view holding `node`; null elsewhere, such as in a card or a fold
  function cellAt(node) {
    const cell = node?.closest?.('td, th');
    const tr = cell?.parentElement;
    const grid = tr?.closest('.table-grid');
    if (grid == null || !root.contains(grid) || cell.cellIndex < 0) return null;
    const sheet = Number(grid.dataset.sheet);
    if (tr.classList.contains('table-letters')) return cell.cellIndex === 0 ? null : { sheet, row: 0, column: cell.cellIndex - 1, by: 'columns' };
    if (tr.dataset.at === undefined) return null;
    const row = Number(tr.dataset.at);
    return cell.cellIndex === 0 ? { sheet, row, column: 0, by: 'rows' } : { sheet, row, column: cell.cellIndex - 1, by: 'cells' };
  }

  // a click starts a selection; Shift-click extends it from its first cell within the same grid
  function select(hit, extend) {
    const point = { row: hit.row, column: hit.column };
    if (extend && selection?.sheet === hit.sheet) selection = { ...selection, focus: point, by: hit.by };
    else selection = { sheet: hit.sheet, anchor: point, focus: point, by: hit.by };
    const text = document.getSelection();
    if (text !== null && root.contains(text.anchorNode)) text.removeAllRanges();
    paint();
  }

  function clearSelection() {
    if (selection === null) return;
    selection = null;
    paint();
  }

  function paint() {
    for (const node of root.querySelectorAll(MARKS.map((name) => `.${name}`).join(', '))) node.classList.remove(...MARKS);
    if (shown === null) return;
    for (const { key, sheet, items, columns } of shown.comments.highlights) {
      const current = key === null || key === shown.current;
      markCells(sheet, new Set(items), new Set(columns), current ? 'table-commented-current' : 'table-commented', current ? 'cur' : null);
    }
    if (selection === null) return;
    const { sheet, rows, columns } = rectOf(selection);
    const grid = grids.get(sheet);
    markCells(sheet, new Set(numbers(rows)), new Set(numbers(columns)), 'table-selected', 'sel');
    for (const [at, tr] of grid.rows) if (at >= rows[0] && at <= rows[1]) tr.cells[0].classList.add('table-selected-head');
    for (const column of numbers(columns)) grid.letters.cells[column + 1].classList.add('table-selected-head');
  }

  function markCells(sheet, items, columns, name, edges) {
    const grid = grids.get(sheet);
    if (grid === undefined) return;
    for (const [at, tr] of grid.rows) {
      if (!items.has(at)) continue;
      for (const column of columns) {
        const cell = tr.cells[column + 1];
        if (cell === undefined) continue;
        cell.classList.add(name);
        if (edges === null) continue;
        const outside = { top: !items.has(at - 1), bottom: !items.has(at + 1), left: !columns.has(column - 1), right: !columns.has(column + 1) };
        for (const edge of EDGES) if (outside[edge]) cell.classList.add(`table-${edges}-${edge}`);
      }
    }
  }

  // the page-viewport rectangle of a cell rectangle's drawn cells, or of its grid when none is drawn
  function cellsRect({ sheet, rows, columns }) {
    const grid = grids.get(sheet);
    const boxes = [];
    for (const [at, tr] of grid.rows) {
      if (at < rows[0] || at > rows[1]) continue;
      boxes.push(tr.cells[columns[0] + 1].getBoundingClientRect(), tr.cells[columns[1] + 1].getBoundingClientRect());
    }
    if (boxes.length === 0) boxes.push(grid.letters.closest('.table-grid').getBoundingClientRect());
    return visibleRect(boxes);
  }

  function visibleRect(boxes) {
    const area = root.getBoundingClientRect();
    const left = Math.max(Math.min(...boxes.map((box) => box.left)), area.left, 0);
    const top = Math.max(Math.min(...boxes.map((box) => box.top)), area.top, 0);
    const right = Math.min(Math.max(...boxes.map((box) => box.right)), area.right, window.innerWidth);
    const bottom = Math.min(Math.max(...boxes.map((box) => box.bottom)), area.bottom, window.innerHeight);
    return { x: left, y: top, width: Math.max(right - left, 0), height: Math.max(bottom - top, 0) };
  }

  // a Shift-click extends the cell selection instead of the text selection; a drag selects text as before
  root.addEventListener('mousedown', (event) => {
    shiftPressed = event.shiftKey;
    if (shown?.selectable && event.shiftKey && event.target.closest('button') === null && cellAt(event.target) !== null) event.preventDefault();
  });
  root.addEventListener('click', (event) => {
    if (shown === null || event.target.closest('button') !== null) return;
    const hit = cellAt(event.target);
    if (hit === null) {
      clearSelection();
      return;
    }
    const text = document.getSelection();
    const dragged = text !== null && !text.isCollapsed && root.contains(text.anchorNode);
    if (shown.selectable && (shiftPressed || !dragged)) select(hit, event.shiftKey);
  });
  // a text selection in the view replaces the cell selection
  const textSelected = () => {
    const text = document.getSelection();
    if (selection !== null && text !== null && !text.isCollapsed && root.contains(text.anchorNode)) clearSelection();
  };
  const escaped = (event) => {
    if (event.key === 'Escape' && selection !== null && event.target.closest?.('input, textarea, select, [contenteditable]') == null) clearSelection();
  };
  document.addEventListener('selectionchange', textSelected);
  document.addEventListener('keydown', escaped);

  return {
    /** Draws a table view with the top's nodes, notes under items by index, highlighted items, opened hunk rows, comments, and its controls. */
    show({
      table,
      words,
      top = [],
      cards = new Map(),
      highlight = new Set(),
      openRows = [],
      comments = NO_COMMENTS,
      current = null,
      changes = false,
      selectable = false,
    }) {
      shown = { table, words, top, cards, highlight, openRows, comments, current, changes, selectable };
      if (!selectable) selection = null;
      fitWidth();
      resized.disconnect();
      resized.observe(root);
      draw();
    },
    /** The selected cells, or the cells a text selection in a grid starts and ends in, with their rectangle in the page's viewport; null for none. */
    selectedCells() {
      if (shown === null) return null;
      if (selection !== null) {
        const cells = rectOf(selection);
        return { cells, rect: cellsRect(cells) };
      }
      const text = document.getSelection();
      if (text === null || text.isCollapsed || text.rangeCount === 0) return null;
      const range = text.getRangeAt(0);
      const [start, end] = [range.startContainer, range.endContainer].map((node) => cellAt(node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement));
      if (start?.by !== 'cells' || end?.by !== 'cells' || start.sheet !== end.sheet) return null;
      const cells = { sheet: start.sheet, rows: ordered(start.row, end.row), columns: ordered(start.column, end.column) };
      return { cells, rect: cellsRect(cells) };
    },
    /** Clears the cell selection. */
    clearSelection,
    /** Highlights comment `key`'s cells as the current one's, or none for null, without drawing again. */
    setCurrent(key) {
      if (shown === null) return;
      shown.current = key;
      paint();
    },
    /** Scrolls the first highlighted cell of comment `key` into view; returns false when none shows. */
    revealComment(key) {
      const entry = shown?.comments.highlights.find((candidate) => candidate.key === key);
      const grid = entry === undefined ? undefined : grids.get(entry.sheet);
      const at = entry?.items.find((item) => grid?.rows.has(item));
      const cell = at === undefined ? undefined : grid.rows.get(at).cells[Math.min(...entry.columns) + 1];
      cell?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return cell !== undefined;
    },
    /** Scrolls the first highlighted row into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.table-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
    /** Stops following the view's size, the document's selection and Esc, for a view whose root leaves the page. */
    dispose() {
      resized.disconnect();
      document.removeEventListener('selectionchange', textSelected);
      document.removeEventListener('keydown', escaped);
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

function ordered(a, b) {
  return [Math.min(a, b), Math.max(a, b)];
}

function numbers([first, last]) {
  return Array.from({ length: last - first + 1 }, (_, offset) => first + offset);
}

function plainRect({ x, y, width, height }) {
  return { x, y, width, height };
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
