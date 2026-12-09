/** The commit list: virtualized rows with ref labels, the graph drawn on one canvas, and the selection. */

import { agentTitle } from './agents.js';
import { formatDate, shortHash } from './format.js';
import { refLabels } from './labels.js';
import { DEFAULT_COLUMNS, columnWidths, dragBorder, storedColumns } from './log-columns.js';
import { WORDS, fill } from './words.js';

const ROW_HEIGHT = 22;
const LANE_WIDTH = 14;
const GRAPH_PADDING = 6;
const NODE_RADIUS = 3.5;
const LINE_WIDTH = 1.6;
const OVERSCAN = 10;
const LANE_COLORS = 8;
const NAVIGATION_KEYS = new Set(['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End']);

/** Creates the log: `onSelect` gets the selected hash or null, `onChoose` each hash picked by click or key, `onColumnsChange` widths a drag or reset stores. */
export function createLogView(root, { onSelect = () => {}, onChoose = () => {}, onContextMenu = () => {}, onColumnsChange = () => {} } = {}) {
  root.replaceChildren();
  root.classList.add('log');
  root.style.setProperty('--log-row-height', `${ROW_HEIGHT}px`);
  const banner = element('div', 'log-banner');
  const header = element('div', 'log-header');
  const subjectColumn = element('div', 'log-subject');
  const fixedColumns = ['author', 'date', 'hash'].map((name) => element('div', `log-${name}`));
  // each fixed column's header holds the border on its left, numbered from Subject|Author
  const borders = fixedColumns.map((column, index) => {
    const border = element('div', 'log-border');
    border.dataset.border = index;
    column.append(border);
    return border;
  });
  header.append(subjectColumn, ...fixedColumns);
  const body = element('div', 'log-body');
  const scroller = element('div', 'log-scroll');
  scroller.tabIndex = 0;
  const spacer = element('div', 'log-spacer');
  const canvas = element('canvas', 'log-graph');
  const message = element('div', 'log-message');
  scroller.append(spacer);
  body.append(scroller, canvas, message);
  root.append(banner, header, body);
  banner.hidden = true;

  let words = WORDS.gitTerms;
  let loading = false;
  let data = null;
  let filter = null;
  let selectedHash = null;
  let rows = new Map();
  let palette = null;
  let frame = 0;
  let now = Date.now();
  let columns = storedColumns(null);
  let drag = null;

  const count = () => (data === null ? 0 : filter === null ? data.commits.length : filter.length);
  const commitAt = (position) => (filter === null ? position : filter[position]);
  const positionOf = (hash) => {
    const index = hash === null ? undefined : data?.rows.get(hash);
    if (index === undefined) return -1;
    return filter === null ? index : sortedIndexOf(filter, index);
  };

  // each header's text precedes its border
  function showHeaders() {
    const texts = [words.log.subject, words.log.author, 'Date', words.log.hash];
    [subjectColumn, ...fixedColumns].forEach((column, index) => {
      if (column.firstChild?.nodeType === Node.TEXT_NODE) column.firstChild.data = texts[index];
      else column.prepend(texts[index]);
    });
  }

  function showBanner() {
    banner.textContent = fill(words.log.truncated, { limit: data.limit?.toLocaleString('en-US') });
  }

  function showMessage(text, retry) {
    loading = false;
    data = null;
    filter = null;
    banner.hidden = true;
    clearRows();
    message.className = retry ? 'log-message error' : 'log-message';
    message.replaceChildren(element('div', '', text));
    if (retry) {
      const button = element('button', '', 'Retry');
      button.addEventListener('click', retry);
      message.append(button);
    }
    message.hidden = false;
    schedule();
  }

  function updateMessage() {
    const empty = data.inRange ? words.log.emptyRange : words.log.empty;
    const text = data.commits.length === 0 ? empty : filter?.length === 0 ? words.log.noMatch : null;
    message.className = 'log-message';
    message.replaceChildren(text ?? '');
    message.hidden = text === null;
  }

  function clearRows() {
    for (const row of rows.values()) row.remove();
    rows = new Map();
    spacer.style.height = `${count() * ROW_HEIGHT}px`;
  }

  function selectedOffset() {
    const position = data === null ? -1 : positionOf(selectedHash);
    return position === -1 ? null : position * ROW_HEIGHT - scroller.scrollTop;
  }

  function restore(offset, fallback) {
    const position = positionOf(selectedHash);
    if (position === -1) scroller.scrollTop = 0;
    else if (offset !== null) scroller.scrollTop = position * ROW_HEIGHT - offset;
    else reveal(position, fallback);
  }

  function reveal(position, mode) {
    const top = position * ROW_HEIGHT;
    const height = scroller.clientHeight;
    if (top >= scroller.scrollTop && top + ROW_HEIGHT <= scroller.scrollTop + height) return;
    if (mode === 'center') scroller.scrollTop = top - (height - ROW_HEIGHT) / 2;
    else scroller.scrollTop = top < scroller.scrollTop ? top : top + ROW_HEIGHT - height;
  }

  function choose(hash, mode, picked = false) {
    const changed = hash !== selectedHash;
    selectedHash = hash;
    const position = positionOf(hash);
    if (position !== -1) reveal(position, mode);
    schedule();
    if (changed) onSelect(hash);
    if (picked) onChoose(hash);
  }

  function move(key) {
    const total = count();
    if (total === 0) return;
    const page = Math.max(1, Math.floor(scroller.clientHeight / ROW_HEIGHT) - 1);
    const at = positionOf(selectedHash);
    const steps = { ArrowUp: -1, ArrowDown: 1, PageUp: -page, PageDown: page };
    let next;
    if (key === 'Home') next = 0;
    else if (key === 'End') next = total - 1;
    else next = at === -1 ? 0 : at + steps[key];
    const hash = data.commits[commitAt(Math.min(Math.max(next, 0), total - 1))].hash;
    // a key that doesn't move the selection, such as ↑ on the first row, picks nothing
    choose(hash, 'nearest', hash !== selectedHash);
  }

  function schedule() {
    frame ||= requestAnimationFrame(render);
  }

  function availableWidth() {
    const style = getComputedStyle(header);
    const gaps = (header.childElementCount - 1) * parseFloat(style.columnGap);
    return header.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight) - gaps;
  }

  // Subject's minimum is its width rounded down, so a rounded clientWidth can't overflow the row; 1fr gives it the rest
  function layoutColumns() {
    const { subject, author, date, hash } = columnWidths(columns, availableWidth());
    root.style.setProperty('--log-columns', `minmax(${Math.floor(subject)}px, 1fr) ${author}px ${date}px ${hash}px`);
  }

  function render() {
    frame = 0;
    renderRows();
    drawGraph();
  }

  function visibleRange(extra) {
    const top = scroller.scrollTop;
    const first = Math.max(0, Math.floor(top / ROW_HEIGHT) - extra);
    const last = Math.min(count() - 1, Math.ceil((top + scroller.clientHeight) / ROW_HEIGHT) + extra);
    return [first, last];
  }

  function renderRows() {
    if (data === null) return;
    const [first, last] = visibleRange(OVERSCAN);
    const wanted = new Set();
    for (let position = first; position <= last; position++) {
      const index = commitAt(position);
      wanted.add(index);
      let row = rows.get(index);
      if (!row) {
        row = createRow(index, position);
        rows.set(index, row);
        spacer.append(row);
      }
      row.classList.toggle('selected', data.commits[index].hash === selectedHash);
    }
    for (const [index, row] of rows) {
      if (wanted.has(index)) continue;
      row.remove();
      rows.delete(index);
    }
  }

  function createRow(index, position) {
    const commit = data.commits[index];
    const row = element('div', 'log-row');
    row.dataset.index = index;
    row.style.top = `${position * ROW_HEIGHT}px`;
    const subject = element('div', 'log-subject');
    subject.style.paddingLeft = `${graphWidth(filter === null ? data.lanes[index] : 1)}px`;
    (data.labels.get(commit.hash) ?? []).forEach((label, position) => {
      const ref = element('span', `ref ref-${label.kind}`, label.text);
      ref.classList.toggle('in-worktree', label.worktree);
      ref.title = label.title;
      ref.dataset.label = position;
      subject.append(ref);
    });
    const text = element('span', commit.subject === '' ? 'log-text empty' : 'log-text', commit.subject || words.log.noMessage);
    subject.append(text);
    subject.title = commit.subject;
    const author = authorCell(commit, data.agents[index]);
    const hash = element('div', 'log-hash', shortHash(commit.hash));
    hash.title = commit.hash;
    row.append(subject, author, element('div', 'log-date', formatDate(commit.time, now)), hash);
    return row;
  }

  function drawGraph() {
    const width = subjectColumn.offsetWidth;
    const height = scroller.clientHeight;
    const ratio = window.devicePixelRatio || 1;
    if (canvas.width !== Math.round(width * ratio) || canvas.height !== Math.round(height * ratio)) {
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(height * ratio);
      canvas.style.width = `${width}px`;
      canvas.style.height = `${height}px`;
    }
    const context = canvas.getContext('2d');
    context.setTransform(ratio, 0, 0, ratio, 0, 0);
    context.clearRect(0, 0, width, height);
    if (count() === 0) return;

    palette ??= lanePalette(root);
    const color = (index) => palette[index % palette.length];
    const top = scroller.scrollTop;
    const y = (position) => position * ROW_HEIGHT + ROW_HEIGHT / 2 - top;
    const [first, last] = visibleRange(1);
    const { nodes, edges, tails } = data.graph;
    context.lineWidth = LINE_WIDTH;
    context.lineCap = 'round';
    if (filter === null) {
      for (let row = Math.max(0, first - 1); row <= last; row++) {
        for (const edge of row === count() - 1 ? tails : edges[row]) {
          // a tail runs to the bottom edge of the last row, towards a parent outside the loaded commits
          const end = row === count() - 1 ? y(row) + ROW_HEIGHT / 2 : y(row + 1);
          line(context, laneX(edge.from), y(row), laneX(edge.to), end, color(edge.color));
        }
      }
    }
    for (let position = first; position <= last; position++) {
      const index = commitAt(position);
      context.beginPath();
      context.arc(laneX(filter === null ? nodes[index].lane : 0), y(position), NODE_RADIUS, 0, 2 * Math.PI);
      context.fillStyle = color(nodes[index].color);
      context.fill();
    }
  }

  scroller.addEventListener('scroll', schedule);
  // a row's right-click or Control-click opens its menu, leaving the focus and the selection as they were
  scroller.addEventListener('click', (event) => {
    const row = event.target.closest('.log-row');
    if (row && !event.ctrlKey) choose(data.commits[Number(row.dataset.index)].hash, 'nearest', true);
  });
  scroller.addEventListener('mousedown', (event) => {
    if ((event.button === 2 || event.ctrlKey) && event.target.closest('.log-row')) event.preventDefault();
  });
  scroller.addEventListener('contextmenu', (event) => {
    const row = event.target.closest('.log-row');
    if (!row) return;
    event.preventDefault();
    const { hash } = data.commits[Number(row.dataset.index)];
    const ref = event.target.closest('.ref');
    const label = ref === null ? null : (data.labels.get(hash)?.[Number(ref.dataset.label)] ?? null);
    onContextMenu({ hash, label, x: event.clientX, y: event.clientY });
  });
  scroller.addEventListener('keydown', (event) => {
    if (!NAVIGATION_KEYS.has(event.key) || event.metaKey || event.altKey || event.ctrlKey) return;
    event.preventDefault();
    move(event.key);
  });
  for (const border of borders) {
    border.addEventListener('pointerdown', (event) => {
      if (event.button !== 0 || event.ctrlKey) return;
      event.preventDefault();
      border.setPointerCapture(event.pointerId);
      drag = { x: event.clientX, columns, available: availableWidth() };
      root.classList.add('resizing');
    });
    border.addEventListener('pointermove', (event) => {
      if (!border.hasPointerCapture(event.pointerId)) return;
      columns = dragBorder(drag.columns, drag.available, Number(border.dataset.border), event.clientX - drag.x);
      layoutColumns();
    });
    const finish = (event) => {
      if (!border.hasPointerCapture(event.pointerId)) return;
      border.releasePointerCapture(event.pointerId);
      root.classList.remove('resizing');
      if (columns !== drag.columns) onColumnsChange({ ...columns });
      drag = null;
    };
    border.addEventListener('pointerup', finish);
    border.addEventListener('pointercancel', finish);
    border.addEventListener('dblclick', () => {
      columns = { ...DEFAULT_COLUMNS };
      layoutColumns();
      onColumnsChange({ ...columns });
    });
    border.addEventListener('contextmenu', (event) => event.preventDefault());
  }
  showHeaders();
  new ResizeObserver(layoutColumns).observe(header);
  new ResizeObserver(schedule).observe(scroller);
  new ResizeObserver(schedule).observe(subjectColumn);
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
    palette = null;
    schedule();
  });

  return {
    /** Shows a loading indicator in place of the commits. */
    showLoading() {
      showMessage(words.log.loading);
      loading = true;
    },
    /** Shows an error's message in place of the commits, with a Retry button calling `retry`. */
    showError(text, retry) {
      showMessage(text, retry);
    },
    /** Shows a laid-out log, empty as a range's while `inRange`; keeps the selected commit at its place when still loaded, else selects HEAD or the first. */
    setData({ commits, agents, graph, refs, head, marks, changes = [], truncated, limit, inRange = false }) {
      loading = false;
      const offset = selectedOffset();
      const previous = selectedHash;
      const byHash = new Map(commits.map((commit, index) => [commit.hash, index]));
      const labels = refLabels(refs, head, marks, changes, words);
      data = { commits, agents, graph, refs, head, marks, changes, limit, rows: byHash, labels, lanes: lanesReached(graph), inRange };
      filter = null;
      now = Date.now();
      banner.hidden = !truncated;
      showBanner();
      clearRows();
      updateMessage();
      if (previous !== null && data.rows.has(previous)) {
        restore(offset, 'center');
      } else {
        selectedHash = data.rows.has(head.hash) ? head.hash : (commits[0]?.hash ?? null);
        restore(null, 'center');
      }
      schedule();
      if (selectedHash !== previous) onSelect(selectedHash);
    },
    /** Replaces the changes marks and redraws the shown rows' labels, keeping the scroll position and the selection; nothing before `setData`. */
    setChanges(changes) {
      if (data === null) return;
      data.changes = changes;
      data.labels = refLabels(data.refs, data.head, data.marks, changes, words);
      // rebuilt in the same task, so no frame shows the rows missing
      clearRows();
      renderRows();
    },
    /** Redraws the headers, messages and rows in the window's words, keeping the scroll position and the selection; an error stays as it is. */
    setWords(next) {
      words = next;
      showHeaders();
      if (loading) this.showLoading();
      if (data === null) return;
      showBanner();
      updateMessage();
      this.setChanges(data.changes);
    },
    /** Shows only the commits at the given indices, without graph lines, or every commit for null. */
    setFilter(indices) {
      if (data === null) return;
      const offset = selectedOffset();
      filter = indices;
      clearRows();
      updateMessage();
      restore(offset, 'center');
      schedule();
    },
    /** Selects a loaded commit and scrolls it into view; returns false when the commit isn't loaded. */
    select(hash) {
      if (hash !== null && !data?.rows.has(hash)) return false;
      choose(hash, 'center');
      return true;
    },
    /** Returns the selected commit's hash, or null. */
    selected() {
      return selectedHash;
    },
    /** Returns the ref labels the log shows on a commit. */
    labels(hash) {
      return data?.labels.get(hash) ?? [];
    },
    /** Returns the agents of a loaded commit, or none. */
    agents(hash) {
      const index = data?.rows.get(hash);
      return index === undefined ? [] : data.agents[index];
    },
    /** Moves the keyboard focus to the list. */
    focus() {
      scroller.focus();
    },
    /** Applies stored column widths, the defaults replacing invalid ones. */
    setColumns(stored) {
      columns = storedColumns(stored);
      layoutColumns();
    },
    /** Draws the selected row as an unfocused selection while `inactive`, whether or not the list has focus. */
    setInactive(inactive) {
      root.classList.toggle('inactive', inactive);
    },
  };
}

function authorCell(commit, agents) {
  const cell = element('div', 'log-author');
  cell.title = `${commit.author} <${commit.email}>`;
  if (agents.length === 0) {
    cell.textContent = commit.author;
    return cell;
  }
  const icon = element('span', 'agent-icon');
  icon.title = agentTitle(agents);
  cell.classList.add('with-agent');
  cell.append(icon, element('span', 'log-author-name', commit.author));
  return cell;
}

function lanesReached({ nodes, edges, tails }) {
  const counts = new Uint16Array(nodes.length);
  const reach = (list, max) => list.reduce((widest, edge) => Math.max(widest, edge.from, edge.to), max);
  for (let row = 0; row < nodes.length; row++) {
    let widest = reach(edges[row], nodes[row].lane);
    if (row > 0) widest = reach(edges[row - 1], widest);
    if (row === nodes.length - 1) widest = reach(tails, widest);
    counts[row] = widest + 1;
  }
  return counts;
}

function lanePalette(root) {
  const style = getComputedStyle(root);
  return Array.from({ length: LANE_COLORS }, (_, index) => style.getPropertyValue(`--lane-${index}`).trim());
}

function line(context, x1, y1, x2, y2, color) {
  context.beginPath();
  context.moveTo(x1, y1);
  context.lineTo(x2, y2);
  context.strokeStyle = color;
  context.stroke();
}

function laneX(lane) {
  return GRAPH_PADDING + lane * LANE_WIDTH + LANE_WIDTH / 2;
}

function graphWidth(lanes) {
  return 2 * GRAPH_PADDING + lanes * LANE_WIDTH;
}

function sortedIndexOf(sorted, value) {
  let low = 0;
  let high = sorted.length - 1;
  while (low <= high) {
    const middle = (low + high) >> 1;
    if (sorted[middle] === value) return middle;
    if (sorted[middle] < value) low = middle + 1;
    else high = middle - 1;
  }
  return -1;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
