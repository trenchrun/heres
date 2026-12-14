/** The footer's branch button and the switcher popover above it: a filter, a row per local and remote branch, and New Branch…. */

import { filterRows } from './branches.js';
import { shortHash } from './format.js';
import { folderName } from './labels.js';
import { WORDS, fill } from './words.js';

const GAP = 4;
const MARGIN = 8;
const WIDTH = 400;
// the New Branch… row's key among the rows' refs, which all start with refs/
const NEW_BRANCH = 'new-branch';

/** Creates the button's label and the popover in `root`, which `button` opens; `onOpen` runs as it opens, `onPick` gets a row's action. */
export function createBranchesView(button, root, { onOpen = () => {}, onPick = () => {}, onNewBranch = () => {} } = {}) {
  const label = element('span', 'branch-label');
  button.replaceChildren(label);
  const filter = element('input', 'branches-filter');
  Object.assign(filter, { type: 'search', autocomplete: 'off', spellcheck: false });
  const list = element('div', 'branches-list');
  list.id = 'branches-list';
  filter.setAttribute('aria-controls', list.id);
  root.classList.add('branches');
  root.replaceChildren(filter, list);
  let content = null;
  let shownKey = null;
  let highlighted = null;
  let controls = { switching: true, newBranch: true, pull: true };
  let words = WORDS.gitTerms;
  let facts = null;
  showFilterWords();

  root.addEventListener('beforetoggle', (event) => {
    if (event.newState === 'open') place();
  });
  // focus left in the popover returns to the button; a click outside on a control keeps its focus
  root.addEventListener('toggle', (event) => {
    if (event.newState === 'open') {
      filter.value = '';
      highlighted = null;
      render();
      focusFirst();
      onOpen();
    } else if (document.activeElement === null || document.activeElement === document.body || root.contains(document.activeElement)) {
      button.focus();
    }
  });
  filter.addEventListener('input', () => {
    highlighted = null;
    render();
  });
  filter.addEventListener('keydown', (event) => {
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      move(event.key === 'ArrowDown' ? 1 : -1);
    } else if (event.key === 'Enter' && !event.metaKey && !event.altKey && !event.ctrlKey) {
      event.preventDefault();
      const highlight = currentHighlight();
      if (highlight === NEW_BRANCH) newBranch();
      else {
        const row = enabledRows().find((candidate) => candidate.ref === highlight);
        if (row !== undefined) pick(row.action);
      }
    } else if (event.key === 'Escape') {
      // a search field would clear itself first
      event.preventDefault();
      close();
    }
  });

  function place() {
    const anchor = button.getBoundingClientRect();
    const width = Math.min(WIDTH, window.innerWidth - 2 * MARGIN);
    const left = Math.max(MARGIN, Math.min(anchor.left, window.innerWidth - width - MARGIN));
    const bottom = window.innerHeight - anchor.top + GAP;
    Object.assign(root.style, { width: `${width}px`, bottom: `${bottom}px`, left: `${left}px`, maxHeight: `${anchor.top - GAP - MARGIN}px` });
  }

  function showFilterWords() {
    filter.placeholder = words.branchesView.filter;
    filter.setAttribute('aria-label', words.branchesView.filter);
  }

  function isOpen() {
    return root.matches(':popover-open');
  }

  function close() {
    if (isOpen()) root.hidePopover();
  }

  function focusFirst() {
    (controls.switching ? filter : list.querySelector('.branches-new .branches-main'))?.focus();
  }

  function pick(action) {
    close();
    onPick(action);
  }

  function newBranch() {
    close();
    onNewBranch();
  }

  function shownRows() {
    if (content === null || !controls.switching) return { local: [], remote: [] };
    return { local: filterRows(content.rows.local, filter.value), remote: filterRows(content.rows.remote, filter.value) };
  }

  function enabledRows() {
    const { local, remote } = shownRows();
    return [...local, ...remote].filter((row) => row.action !== null);
  }

  // the enabled rows' refs, then New Branch…, which shows while its tool is on
  function highlightable() {
    return [...enabledRows().map((row) => row.ref), ...(controls.newBranch ? [NEW_BRANCH] : [])];
  }

  // the highlighted row while it stays enabled and shown, else the first enabled row
  function currentHighlight() {
    const refs = highlightable();
    return refs.includes(highlighted) ? highlighted : refs[0];
  }

  function move(step) {
    const refs = highlightable();
    const at = refs.indexOf(currentHighlight());
    highlighted = refs[Math.max(0, Math.min(refs.length - 1, at + step))];
    showHighlight();
    list.querySelector('.branches-row.highlighted')?.scrollIntoView({ block: 'nearest' });
  }

  function render() {
    const { local, remote } = shownRows();
    const key = JSON.stringify({ local, remote, countsError: content?.countsError ?? null, controls });
    if (key !== shownKey) {
      shownKey = key;
      filter.hidden = !controls.switching;
      const nodes = [];
      if (controls.switching) {
        if (content?.countsError != null) nodes.push(element('pre', 'branches-message error', content.countsError));
        const texts = words.branchesView;
        if (local.length > 0) nodes.push(element('div', 'branches-header', texts.local), section(local));
        if (remote.length > 0) nodes.push(element('div', 'branches-header', texts.remote), section(remote));
        if (local.length === 0 && remote.length === 0) nodes.push(element('div', 'branches-message', texts.noMatch));
      }
      if (controls.newBranch) nodes.push(newBranchNode());
      list.replaceChildren(...nodes);
    }
    showHighlight();
  }

  function showHighlight() {
    const highlight = currentHighlight();
    let active = null;
    for (const item of list.querySelectorAll('.branches-row')) {
      const on = item.dataset.ref === highlight;
      item.classList.toggle('highlighted', on);
      if (on) active = item.querySelector('.branches-main');
    }
    if (active === null) filter.removeAttribute('aria-activedescendant');
    else filter.setAttribute('aria-activedescendant', active.id);
  }

  function section(rows) {
    const items = element('ul', 'branches-rows');
    items.append(...rows.map(rowNode));
    return items;
  }

  function newBranchNode() {
    const item = element('li', 'branches-row');
    item.dataset.ref = NEW_BRANCH;
    const main = element('button', 'branches-main');
    Object.assign(main, { type: 'button', tabIndex: -1, id: `branch-row-${NEW_BRANCH}`, title: words.branchesView.newBranchTitle });
    main.append(element('span', 'branches-mark', ''), element('span', 'branches-name', words.branchesView.newBranch));
    main.addEventListener('click', newBranch);
    main.addEventListener('mousemove', () => {
      if (highlighted === NEW_BRANCH) return;
      highlighted = NEW_BRANCH;
      showHighlight();
    });
    item.append(main);
    const items = element('ul', 'branches-rows branches-new');
    items.append(item);
    return items;
  }

  function rowNode(row) {
    const item = element('li', 'branches-row');
    item.dataset.ref = row.ref;
    item.classList.toggle('current', row.kind === 'local' && row.current);
    const main = element('button', 'branches-main');
    main.type = 'button';
    main.tabIndex = -1;
    main.id = `branch-row-${row.ref}`;
    const isCurrent = row.kind === 'local' && row.current;
    if (isCurrent) main.setAttribute('aria-current', 'true');
    else if (row.action === null) main.setAttribute('aria-disabled', 'true');
    main.title = rowTitle(row, words.branchesView);
    main.append(element('span', 'branches-mark', isCurrent ? '✓' : ''), element('span', 'branches-name', row.name));
    const detail = row.kind === 'local' ? localDetail(row, words.branchesView) : null;
    if (detail !== null) main.append(element('span', detail.className, detail.text));
    main.addEventListener('click', () => {
      if (isCurrent) close();
      else if (row.action !== null) pick(row.action);
    });
    main.addEventListener('mousemove', () => {
      if (row.action === null || highlighted === row.ref) return;
      highlighted = row.ref;
      showHighlight();
    });
    item.append(main);
    if (row.kind === 'local' && row.pull !== null && controls.pull) {
      const pull = element('button', 'branches-pull', row.pull.label);
      pull.type = 'button';
      pull.tabIndex = -1;
      pull.title = fill(words.branchesView.pullTitle, { name: row.name, upstream: row.upstream });
      pull.addEventListener('click', () => pick(row.pull.action));
      item.append(pull);
    }
    return item;
  }

  return {
    isOpen,
    close,
    /** Opens the popover with focus in its filter, or moves focus there while it's open; nothing while the button is hidden or shows the name alone. */
    open() {
      if (button.hidden || !button.hasAttribute('popovertarget')) return;
      if (isOpen()) focusFirst();
      else root.showPopover();
    },
    /** Shows the head on the button, hidden by a false `shown.branch`, a null checkout `action` or an unborn HEAD; the rows, counts' failure and `shown`. */
    show({ head, action, switching, rows, countsError, shown = { switching: true, newBranch: true, pull: true, branch: true } }) {
      facts = { head, action, switching, rows, countsError, shown };
      controls = shown;
      const popover = shown.switching || shown.newBranch;
      button.hidden = !shown.branch || action === null || head.hash === null;
      if (popover) button.setAttribute('popovertarget', root.id);
      else button.removeAttribute('popovertarget');
      button.classList.toggle('name-only', !popover);
      if (button.hidden || !popover) close();
      const texts = words.branchesView;
      const name = head.ref === null ? fill(texts.detachedLabel, { version: shortHash(head.hash ?? '') }) : head.ref.replace(/^refs\/heads\//, '');
      label.textContent = switching ? 'Switching…' : name;
      if (shown.switching) button.title = head.ref === null ? texts.detachedSwitchTitle : texts.switchTitle;
      else if (shown.newBranch) button.title = texts.newBranchTitle;
      else button.title = head.ref === null ? texts.detachedTitle : fill(texts.checkedOut, { name });
      content = { rows, countsError };
      if (isOpen()) render();
    },
    /** Redraws the button and the popover in the window's words; the rows' own texts stay until the next `show`. */
    setWords(next) {
      words = next;
      shownKey = null;
      showFilterWords();
      if (facts !== null) this.show(facts);
    },
  };
}

function localDetail(row, texts) {
  if (row.worktreePath !== null) return { className: 'branches-detail', text: `in ${folderName(row.worktreePath)}` };
  if (row.gone) return { className: 'branches-detail muted', text: texts.upstreamGone };
  if (row.ahead === null) return null;
  const counts = [row.ahead > 0 ? `↑${row.ahead}` : null, row.behind > 0 ? `↓${row.behind}` : null].filter(Boolean);
  return counts.length === 0 ? null : { className: 'branches-detail counts', text: counts.join(' ') };
}

function rowTitle(row, texts) {
  if (row.kind === 'local' && row.current) return fill(texts.checkedOut, { name: row.name });
  if (row.action === null) return row.reason ?? '';
  if (row.action.kind === 'showWorktree') return fill(texts.inWorktree, { name: row.name, path: row.action.path });
  if (row.kind === 'remote') return fill(texts.remoteRow, { local: row.localName, name: row.name });
  if (row.upstream === null) return `Switch to ${row.name}`;
  return fill(row.gone ? texts.tracksGone : texts.tracks, { name: row.name, upstream: row.upstream });
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
