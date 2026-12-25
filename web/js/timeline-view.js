/** The timeline: virtualized rows of cards in their tracks' columns, the tracks' headers and lines, and the selection. */

import { agentTitle } from './agents.js';
import { formatDate } from './format.js';
import { trackNote } from './timeline.js';
import { WORDS, fill } from './words.js';

const CARD_HEIGHT = 42;
const ROW_GAP = 8;
const HEADER_HEIGHT = 18;
const MIN_COLUMN = 220;
const CARD_INSET = 6;
const RAIL = 18;
const OVERSCAN = 6;
const LANE_COLORS = 8;
const UNSAVED = 'unsaved:';
const NAVIGATION_KEYS = new Set(['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End']);

/** Creates the timeline: `onSelect` gets the selected card's key or null, `onChoose` each card picked, `onExpand` a merge's hash and whether it expands. */
export function createTimelineView(root, handlers = {}) {
  const { onSelect = () => {}, onChoose = () => {}, onExpand = () => {}, onContextMenu = () => {}, onOpenFolder = () => {} } = handlers;
  root.replaceChildren();
  root.classList.add('timeline');
  const banner = element('div', 'timeline-banner');
  const body = element('div', 'timeline-body');
  const scroller = element('div', 'timeline-scroll');
  scroller.tabIndex = 0;
  const spacer = element('div', 'timeline-spacer');
  const lines = element('div', 'timeline-lines');
  const message = element('div', 'timeline-message');
  spacer.append(lines);
  scroller.append(spacer);
  body.append(scroller, message);
  root.append(banner, body);
  banner.hidden = true;

  const slot = element('div', 'timeline-hosted');
  let words = WORDS.gitTerms;
  let loading = false;
  let data = null;
  let selectedKey = null;
  let rows = new Map();
  let frame = 0;
  let now = Date.now();
  let hosted = null;
  let statuses = new Map();
  let headerTools = { openFolders: false, getLatest: false };
  let marks = new Map();
  // the hosting row, kept in the page through a redraw so an editor in it keeps its text and focus
  let kept = null;

  // a card's key: its hash, or unsaved:<path> for an unsaved card
  const keyOf = (card) => (card.kind === 'unsaved' ? `${UNSAVED}${card.path}` : card.hash);
  // another folder's unsaved card opens that folder when clicked; the selection and the keys pass it by
  const selectable = (card) => card.kind !== 'unsaved' || card.path === data.root;
  const rowOf = (key) => (key === null ? undefined : data?.keys.get(key));
  const headerHeight = (row) => (data.headers.has(row) ? HEADER_HEIGHT + (data.host.header && row === data.host.row ? data.host.height : 0) : 0);
  const cardTop = (row) => data.tops[row] + headerHeight(row);
  const cardCenter = (row) => cardTop(row) + CARD_HEIGHT / 2;
  const cardNode = (shown) => shown.querySelector(':scope > .timeline-card');
  const columnLeft = (column, offset) => `calc(var(--column-width) * ${column} + ${offset}px)`;

  function showBanner() {
    banner.textContent = fill(words.log.truncated, { limit: data.limit?.toLocaleString('en-US') });
  }

  function showMessage(text, retry) {
    loading = false;
    data = null;
    banner.hidden = true;
    clearRows();
    detachSlot();
    kept?.remove();
    kept = null;
    lines.replaceChildren();
    spacer.style.height = '0';
    message.className = retry ? 'timeline-message error' : 'timeline-message';
    message.replaceChildren(element('div', '', text));
    if (retry) {
      const button = element('button', '', 'Retry');
      button.addEventListener('click', retry);
      message.append(button);
    }
    message.hidden = false;
  }

  function updateMessage() {
    const empty = data.cards.length === 0;
    message.className = 'timeline-message';
    message.replaceChildren(empty ? data.emptyText : '');
    message.hidden = !empty;
  }

  function clearRows() {
    for (const shown of rows.values()) {
      if (kept === null && shown.contains(slot)) kept = shown;
      else shown.remove();
    }
    rows = new Map();
  }

  function headersOf(layout) {
    const headers = new Map();
    const add = (row, header) => headers.set(row, [...(headers.get(row) ?? []), header]);
    if (layout.cards[0]?.kind === 'pinned') add(0, { pinned: true, column: 0 });
    layout.tracks.forEach((track, index) => {
      if (track.rows[0] !== null) add(track.rows[0], { pinned: false, column: track.column, track: index });
    });
    return headers;
  }

  // the rows' tops, each taller by a header's height where headers sit, and the hosting row by the hosted element's height
  function computeTops() {
    const { cards, headers, host } = data;
    const tops = new Float64Array(cards.length + 1);
    for (let row = 0; row < cards.length; row++) {
      tops[row + 1] = tops[row] + CARD_HEIGHT + ROW_GAP + (headers.has(row) ? HEADER_HEIGHT : 0) + (row === host.row ? host.height : 0);
    }
    data.tops = tops;
  }

  function relayout() {
    computeTops();
    spacer.style.height = `${data.tops[data.cards.length]}px`;
    for (const [row, shown] of rows) position(shown, row);
    drawLines();
    schedule();
  }

  function position(shown, row) {
    Object.assign(shown.style, { top: `${data.tops[row]}px`, height: `${data.tops[row + 1] - data.tops[row]}px` });
    cardNode(shown).style.top = `${headerHeight(row)}px`;
  }

  // the row whose card or header holds the hosted element: the selected card's, or the range track's first
  function hostRow() {
    if (hosted === null || data === null) return undefined;
    if (hosted.range) return data.layout.tracks.find((track) => track.kind === 'range')?.rows[0] ?? undefined;
    const row = rowOf(selectedKey);
    return row !== undefined && selectable(data.cards[row]) ? row : undefined;
  }

  function detachSlot() {
    slot.parentNode?.classList.remove('hosting');
    slot.remove();
  }

  function attach(row) {
    const shown = ensureRow(row);
    const target = hosted.range ? shown : cardNode(shown);
    if (slot.parentNode !== target) {
      detachSlot();
      target.append(slot);
    }
    target.classList.toggle('hosting', !hosted.range);
    slot.style.left = hosted.range ? columnLeft(data.cards[row].column, CARD_INSET) : '';
  }

  // puts the hosted element in its row, rendering that row, and lays the rows out again for its height, keeping that row where it shows
  function place() {
    if (data === null) {
      detachSlot();
      return;
    }
    const row = hostRow();
    if (row === undefined) detachSlot();
    else attach(row);
    const header = hosted?.range === true;
    const height = row === undefined ? 0 : slot.offsetHeight + (header ? ROW_GAP : 0);
    const { host } = data;
    if (row === host.row && header === host.header && height === host.height) return;
    const anchor = row ?? rowOf(selectedKey);
    const offset = anchor === undefined ? null : data.tops[anchor] - scroller.scrollTop;
    data.host = { row, header, height };
    relayout();
    if (offset !== null) scroller.scrollTop = data.tops[anchor] - offset;
  }

  function layoutColumns() {
    if (data === null) return;
    const width = Math.max(MIN_COLUMN, scroller.clientWidth / Math.max(1, data.columns));
    root.style.setProperty('--column-width', `${width}px`);
    spacer.style.width = `${width * data.columns}px`;
  }

  // each track's line runs down its column to the card it starts from, an expanded combined draft's from its merge, joined across by a connector
  function drawLines() {
    const drawn = [];
    const vertical = (column, from, to, color) => {
      if (to <= from) return;
      const line = element('div', 'timeline-line');
      Object.assign(line.style, { left: columnLeft(column, RAIL), top: `${from}px`, height: `${to - from}px` });
      line.style.setProperty('--track-color', color);
      drawn.push(line);
    };
    const across = (a, b, y, color) => {
      if (a === b) return;
      const line = element('div', 'timeline-connector');
      Object.assign(line.style, { left: columnLeft(Math.min(a, b), RAIL), top: `${y}px`, width: `calc(var(--column-width) * ${Math.abs(a - b)})` });
      line.style.setProperty('--track-color', color);
      drawn.push(line);
    };
    data.layout.tracks.forEach((track, index) => {
      const [first, last] = track.rows;
      if (first === null) return;
      const color = trackColor(index);
      const merge = track.combinedBy === null || track.kind !== 'combined' ? undefined : data.layout.rows.get(track.combinedBy);
      vertical(track.column, cardCenter(merge ?? first), cardCenter(last), color);
      if (merge !== undefined) across(data.layout.cards[merge].column, track.column, cardCenter(merge), color);
      const start = track.start === null ? undefined : data.layout.rows.get(track.start);
      if (start !== undefined) across(data.layout.cards[start].column, track.column, cardCenter(start), color);
    });
    lines.replaceChildren(...drawn);
  }

  function selectedOffset() {
    const row = rowOf(selectedKey);
    return row === undefined ? null : data.tops[row] - scroller.scrollTop;
  }

  function reveal(row, mode) {
    const top = data.tops[row];
    const height = data.tops[row + 1] - top;
    const view = scroller.clientHeight;
    if (top < scroller.scrollTop || top + height > scroller.scrollTop + view) {
      if (mode === 'center') scroller.scrollTop = top - (view - height) / 2;
      else scroller.scrollTop = top < scroller.scrollTop ? top : top + height - view;
    }
    const width = parseFloat(root.style.getPropertyValue('--column-width')) || MIN_COLUMN;
    const left = data.cards[row].column * width;
    if (left < scroller.scrollLeft) scroller.scrollLeft = left;
    else if (left + width > scroller.scrollLeft + scroller.clientWidth) scroller.scrollLeft = left + width - scroller.clientWidth;
  }

  function choose(key, mode, picked = false) {
    const changed = key !== selectedKey;
    selectedKey = key;
    place();
    const row = rowOf(key);
    if (row !== undefined) reveal(row, mode);
    schedule();
    if (changed) onSelect(key);
    if (picked) onChoose(key);
  }

  // the next selectable card from `row` in `step`'s direction, else the nearest one back the other way
  function selectableFrom(row, step) {
    const { cards } = data;
    for (let at = row; at >= 0 && at < cards.length; at += step) if (selectable(cards[at])) return at;
    for (let at = row - step; at >= 0 && at < cards.length; at -= step) if (selectable(cards[at])) return at;
    return -1;
  }

  function move(key) {
    const total = data?.cards.length ?? 0;
    if (total === 0) return;
    const page = Math.max(1, Math.floor(scroller.clientHeight / (CARD_HEIGHT + ROW_GAP)) - 1);
    const at = rowOf(selectedKey) ?? -1;
    const steps = { ArrowUp: -1, ArrowDown: 1, PageUp: -page, PageDown: page };
    let next;
    if (key === 'Home') next = selectableFrom(0, 1);
    else if (key === 'End') next = selectableFrom(total - 1, -1);
    else if (at === -1) next = selectableFrom(0, 1);
    else next = selectableFrom(Math.min(Math.max(at + steps[key], 0), total - 1), Math.sign(steps[key]));
    if (next === -1) return;
    const chosen = keyOf(data.cards[next]);
    // a key that doesn't move the selection, such as ↑ on the first card, picks nothing
    choose(chosen, 'nearest', chosen !== selectedKey);
  }

  function schedule() {
    frame ||= requestAnimationFrame(render);
  }

  function rowAt(y) {
    let low = 0;
    let high = data.cards.length - 1;
    while (low < high) {
      const middle = (low + high + 1) >> 1;
      if (data.tops[middle] <= y) low = middle;
      else high = middle - 1;
    }
    return low;
  }

  function render() {
    frame = 0;
    if (data === null || data.cards.length === 0) return;
    const first = Math.max(0, rowAt(scroller.scrollTop) - OVERSCAN);
    const last = Math.min(data.cards.length - 1, rowAt(scroller.scrollTop + scroller.clientHeight) + OVERSCAN);
    for (let row = first; row <= last; row++) ensureRow(row);
    // the hosting row stays in the page while it's scrolled out of view
    const { row: host } = data.host;
    if (host !== undefined) attach(host);
    for (const [row, shown] of rows) {
      if ((row < first || row > last) && row !== host) {
        shown.remove();
        rows.delete(row);
      } else {
        cardNode(shown).classList.toggle('selected', keyOf(data.cards[row]) === selectedKey);
      }
    }
    kept?.remove();
    kept = null;
  }

  // a row's node, created when it isn't rendered, from the kept row while that shows the same card
  function ensureRow(row) {
    let shown = rows.get(row);
    if (shown) return shown;
    const reuse = kept !== null && kept.dataset.key === keyOf(data.cards[row]) ? kept : null;
    if (reuse) kept = null;
    shown = createRow(row, reuse);
    rows.set(row, shown);
    if (!reuse) spacer.append(shown);
    return shown;
  }

  // a reused row keeps its card's node and the hosted element, and gets its headers and the card's own lines afresh
  function createRow(row, reuse) {
    const card = data.cards[row];
    const shown = reuse ?? element('div', 'timeline-row');
    shown.dataset.key = keyOf(card);
    const node = reuse ? cardNode(reuse) : element('div');
    for (const child of [...shown.children]) if (child !== node && child !== slot) child.remove();
    fillCard(node, card, row);
    shown.prepend(...(data.headers.get(row) ?? []).flatMap(createHeader));
    if (node.parentNode !== shown) shown.append(node);
    position(shown, row);
    return shown;
  }

  // a track's header, with an empty card's outline for a draft without versions of its own
  function createHeader(header) {
    if (header.pinned) {
      const note = element('div', 'timeline-header pinned', words.timeline.pinned);
      note.title = words.timeline.pinned;
      Object.assign(note.style, { left: columnLeft(0, CARD_INSET), width: `calc(var(--column-width) * ${data.columns} - ${2 * CARD_INSET}px)` });
      return [note];
    }
    const track = data.layout.tracks[header.track];
    const label = element('div', 'timeline-header');
    fillHeader(label, track);
    label.dataset.track = header.track;
    label.style.left = columnLeft(header.column, CARD_INSET);
    label.style.setProperty('--track-color', trackColor(header.track));
    if (data.filled.has(track.id)) return [label];
    const empty = element('div', 'timeline-empty');
    empty.dataset.track = header.track;
    Object.assign(empty.style, { left: columnLeft(header.column, CARD_INSET), top: `${HEADER_HEIGHT}px` });
    empty.style.setProperty('--track-color', trackColor(header.track));
    return [label, empty];
  }

  function fillHeader(label, track) {
    const status = statuses.get(track.id);
    const opens = opensFolder(track);
    label.classList.toggle('opens', opens);
    label.replaceChildren(track.name);
    const note = trackNote(track, headerTools, words);
    label.title = [track.name, note, status?.text, opens ? words.timeline.openFolder : null].filter((line) => line != null).join('\n');
    if (status === undefined) return;
    const sentence = element('span', 'agent-status', status.text);
    sentence.dataset.state = status.state;
    label.append(sentence);
  }

  function refillHeaders() {
    if (data === null) return;
    for (const label of spacer.querySelectorAll('.timeline-header[data-track]')) fillHeader(label, data.layout.tracks[Number(label.dataset.track)]);
  }

  // another folder's track opens it from its header while that's on
  function opensFolder(track) {
    return headerTools.openFolders && track.worktree !== null && track.worktree !== data.root;
  }

  function fillCard(node, card, row) {
    node.className = `timeline-card ${card.kind}`;
    node.classList.toggle('hosting', slot.parentNode === node);
    node.classList.toggle('other', !selectable(card));
    node.classList.toggle('current', card.current === true);
    node.dataset.row = row;
    node.style.left = columnLeft(card.column, CARD_INSET);
    const track = card.kind === 'pinned' ? -1 : data.trackIndex.get(card.track);
    if (track === -1) node.style.removeProperty('--track-color');
    else node.style.setProperty('--track-color', trackColor(track));
    const head = cardHead(card);
    const old = node.querySelector(':scope > .timeline-head');
    if (old) old.replaceWith(head);
    else node.prepend(head);
  }

  function cardHead(card) {
    const head = element('div', 'timeline-head');
    if (card.kind === 'unsaved') {
      const summary = element('div', 'timeline-summary');
      summary.append(element('span', 'timeline-text', words.uncommitted.changes), element('span', 'timeline-count', String(card.count)));
      head.title = fill(words.uncommitted.count, { count: card.count });
      head.append(summary);
      return head;
    }
    const meta = element('div', 'timeline-meta');
    if (card.kind === 'kept') {
      const mark = element('span', 'timeline-kept', words.keptVersions.mark);
      mark.title = words.keptVersions.markTitle;
      meta.append(element('span', 'timeline-who', card.who), element('span', 'timeline-when', formatDate(card.time, now)), mark);
      fillMark(meta, card);
      const summary = element('div', 'timeline-summary');
      summary.append(element('span', 'timeline-text', card.summary));
      summary.title = card.summary;
      head.append(meta, summary);
      return head;
    }
    if (card.agents.length > 0) {
      const icon = element('span', 'agent-icon');
      icon.title = agentTitle(card.agents);
      meta.append(icon);
    }
    meta.append(element('span', 'timeline-who', card.who), element('span', 'timeline-when', formatDate(card.time, now)));
    if (card.current) {
      const mark = element('span', 'ref ref-head timeline-current', words.timeline.current);
      mark.title = words.labels.head;
      meta.append(mark);
    }
    if (card.combines?.count > 0) {
      const { expanded, count } = card.combines;
      const toggle = element('button', 'timeline-toggle', expanded ? words.timeline.hide : fill(words.timeline.show, { count }));
      toggle.type = 'button';
      toggle.dataset.expand = String(!expanded);
      meta.append(toggle);
    }
    fillMark(meta, card);
    const summary = element('div', 'timeline-summary');
    if (card.combines?.name === null) summary.append(element('span', 'ref ref-local', words.timeline.combining));
    for (const name of card.names ?? []) summary.append(element('span', 'ref ref-local', name));
    for (const tag of card.tags ?? []) summary.append(element('span', 'ref ref-tag', tag));
    const text = element('span', card.summary === '' ? 'timeline-text empty' : 'timeline-text', card.summary || words.log.noMessage);
    summary.append(text);
    summary.title = card.summary;
    head.append(meta, summary);
    return head;
  }

  // the kept notes' marker goes before a combined draft's toggle
  function fillMark(meta, card) {
    meta.querySelector(':scope > .timeline-notes')?.remove();
    const label = marks.get(card.hash);
    if (label === undefined) return;
    const mark = element('span', 'timeline-notes', label.text);
    mark.title = label.title;
    meta.insertBefore(mark, meta.querySelector(':scope > .timeline-toggle'));
  }

  function trackColor(index) {
    return `var(--lane-${index % LANE_COLORS})`;
  }

  scroller.addEventListener('scroll', schedule);
  // a card's right-click or Control-click opens its menu, leaving the focus and the selection as they were
  // the hosted element's own clicks, menus and keys are its own
  scroller.addEventListener('click', (event) => {
    if (event.ctrlKey || data === null || event.target.closest('.timeline-hosted')) return;
    const header = event.target.closest('.timeline-header.opens');
    if (header) onOpenFolder(data.layout.tracks[Number(header.dataset.track)].worktree);
    const node = event.target.closest('.timeline-card');
    if (!node) return;
    const card = data.cards[Number(node.dataset.row)];
    const toggle = event.target.closest('.timeline-toggle');
    if (toggle) onExpand(card.hash, toggle.dataset.expand === 'true');
    else if (!selectable(card)) onChoose(keyOf(card));
    else choose(keyOf(card), 'nearest', true);
  });
  scroller.addEventListener('mousedown', (event) => {
    if (event.target.closest('.timeline-hosted')) return;
    if ((event.button === 2 || event.ctrlKey) && event.target.closest('.timeline-card, .timeline-header, .timeline-empty')) event.preventDefault();
  });
  scroller.addEventListener('contextmenu', (event) => {
    if (data === null || event.target.closest('.timeline-hosted')) return;
    const node = event.target.closest('.timeline-card');
    const header = event.target.closest('.timeline-header[data-track], .timeline-empty');
    if (!node && !header) return;
    event.preventDefault();
    const card = node ? data.cards[Number(node.dataset.row)] : null;
    const index = node ? (card.kind === 'pinned' ? undefined : data.trackIndex.get(card.track)) : Number(header.dataset.track);
    onContextMenu({ card, track: data.layout.tracks[index] ?? null, x: event.clientX, y: event.clientY });
  });
  scroller.addEventListener('keydown', (event) => {
    if (!NAVIGATION_KEYS.has(event.key) || event.metaKey || event.altKey || event.ctrlKey || event.target.closest('.timeline-hosted')) return;
    event.preventDefault();
    move(event.key);
  });
  new ResizeObserver(() => {
    layoutColumns();
    schedule();
  }).observe(scroller);
  new ResizeObserver(() => place()).observe(slot);

  return {
    /** Shows a loading indicator in place of the cards. */
    showLoading() {
      showMessage(words.log.loading);
      loading = true;
    },
    /** Shows an error's message in place of the cards, with a Retry button calling `retry`. */
    showError(text, retry) {
      showMessage(text, retry);
    },
    /** Shows a laid-out timeline with the selected card in place, else the folder's version or the first; `keepsTop` stays at the top while that shows it. */
    setData(layout, { truncated, limit, emptyText, root: own, keepsTop = false }) {
      loading = false;
      const offset = data === null ? null : selectedOffset();
      const atTop = keepsTop && scroller.scrollTop === 0;
      const previous = selectedKey;
      const keys = new Map(layout.cards.map((card, row) => [keyOf(card), row]));
      const trackIndex = new Map(layout.tracks.map((track, index) => [track.id, index]));
      const filled = new Set(layout.cards.map((card) => card.track));
      const host = { row: undefined, header: false, height: 0 };
      const headers = headersOf(layout);
      data = { layout, cards: layout.cards, columns: layout.columns, keys, trackIndex, filled, headers, tops: null, host, limit, emptyText, root: own };
      const stays = previous !== null && keys.has(previous) && selectable(layout.cards[keys.get(previous)]);
      if (!stays) {
        const current = layout.cards.find((card) => card.current);
        const first = selectableFrom(0, 1);
        selectedKey = current ? current.hash : first === -1 ? null : keyOf(layout.cards[first]);
      }
      now = Date.now();
      banner.hidden = !truncated;
      showBanner();
      clearRows();
      computeTops();
      spacer.style.height = `${data.tops[layout.cards.length]}px`;
      layoutColumns();
      drawLines();
      place();
      updateMessage();
      const row = rowOf(selectedKey);
      if (stays) {
        const fits = atTop && cardTop(row) + CARD_HEIGHT <= scroller.clientHeight;
        if (offset !== null) scroller.scrollTop = fits ? 0 : data.tops[row] - offset;
      } else if (row === undefined) {
        scroller.scrollTop = 0;
      } else {
        reveal(row, 'center');
      }
      schedule();
      if (selectedKey !== previous) onSelect(selectedKey);
    },
    /** Redraws the banner, the message and the cards' own texts in the window's words, keeping the scroll position and the selection. */
    setWords(next) {
      words = next;
      if (loading) this.showLoading();
      if (data === null) return;
      showBanner();
      clearRows();
      render();
    },
    /** Shows a sentence and its state on each track's header, keyed by track id; tracks without one show their name alone. */
    setStatuses(next) {
      statuses = next;
      refillHeaders();
    },
    /** Shows the kept notes' marker, `markLabel`'s text with its title as the tooltip, on the cards of the commits `labels` maps; redraws only markers. */
    setMarks(labels) {
      marks = labels;
      for (const [row, shown] of rows) {
        const card = data.cards[row];
        const meta = cardNode(shown).querySelector(':scope > .timeline-head > .timeline-meta');
        if (meta !== null) fillMark(meta, card);
      }
    },
    /** Sets the tools the headers follow: `openFolders` makes a folder's open it on click through `onOpenFolder`, `getLatest` names it in tooltips. */
    setHeaderTools({ openFolders, getLatest }) {
      headerTools = { openFolders, getLatest };
      refillHeaders();
    },
    /** Selects a card by its key and scrolls it into view, or clears the selection for null; returns false when no selectable card has the key. */
    select(key) {
      const row = rowOf(key);
      if (key !== null && (row === undefined || !selectable(data.cards[row]))) return false;
      choose(key, 'center');
      return true;
    },
    /** Returns the selected card's key, or null. */
    selected() {
      return selectedKey;
    },
    /** Moves the keyboard focus to the timeline. */
    focus() {
      scroller.focus();
    },
    /** Puts `node` in the selected card below its own lines, or with `range` under the range track's header; null takes it out. */
    host(node, { range = false } = {}) {
      hosted = node === null ? null : { range };
      if (node === null) slot.replaceChildren();
      else if (slot.childNodes.length !== 1 || slot.firstChild !== node) slot.replaceChildren(node);
      place();
    },
    /** Draws the selected card as an unfocused selection while `inactive`, whether or not the timeline has focus. */
    setInactive(inactive) {
      root.classList.toggle('inactive', inactive);
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
