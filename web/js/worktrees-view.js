/** The worktree overview popover under the toolbar's worktree button: a row per worktree with its numbers, notes and actions. */

import { WORDS, fill } from './words.js';

const COPIED_MS = 1500;
const GAP = 4;
const MARGIN = 8;

/** Creates the popover in `root`, which `button` opens; `onSwitch` and `onReview` get a path and resolve true once the window shows it, `onRemove` a row. */
export function createWorktreesView(root, button, handlers = {}) {
  const { onOpen = () => {}, onSwitch, onReview, onRemove, onCopy, onRetry = () => {}, onContextMenu = () => {} } = handlers;
  root.classList.add('worktrees');
  root.tabIndex = -1;
  let words = WORDS.gitTerms;
  // what the popover shows: 'loading', the rows' content or a failed load's { error }, for a change of words
  let showing = null;
  let shown = null;
  let busy = false;

  root.addEventListener('beforetoggle', (event) => {
    if (event.newState === 'open') place();
  });
  // focus left on the hidden rows falls back to the body, so it returns to the button; a click outside on a control keeps its focus
  root.addEventListener('toggle', (event) => {
    if (event.newState === 'open') onOpen();
    else if (document.activeElement === null || document.activeElement === document.body || root.contains(document.activeElement)) button.focus();
  });

  function place() {
    const anchor = button.getBoundingClientRect();
    const top = anchor.bottom + GAP;
    Object.assign(root.style, { top: `${top}px`, left: `${anchor.left}px`, maxHeight: `${window.innerHeight - top - MARGIN}px` });
  }

  function isOpen() {
    return root.matches(':popover-open');
  }

  function close() {
    if (isOpen()) root.hidePopover();
  }

  // a switch or Review that fails leaves the popover open; the page shows why
  async function run(action) {
    if (busy) return;
    busy = true;
    try {
      if (await action()) close();
    } finally {
      busy = false;
    }
  }

  async function copy(command, status) {
    try {
      await onCopy(command);
      status.className = 'worktrees-copy-status';
      status.textContent = 'Copied';
      setTimeout(() => {
        if (status.textContent === 'Copied') status.textContent = '';
      }, COPIED_MS);
    } catch (error) {
      status.className = 'worktrees-copy-status error';
      status.textContent = `Couldn't copy: ${error.message}`;
    }
  }

  // replaced content keeps the focus in the popover: on the same row's same control, else on the popover itself
  function replace(...nodes) {
    const focused = root.contains(document.activeElement) ? document.activeElement : null;
    root.replaceChildren(...nodes);
    if (focused === null) return;
    const key = focused.dataset.focus;
    const same = key === undefined ? undefined : [...root.querySelectorAll('[data-focus]')].find((node) => node.dataset.focus === key);
    (same ?? root).focus();
  }

  function rowNode(row, { reviewWork, removeWorktree }) {
    const item = element('li', row.current ? 'worktrees-row current' : 'worktrees-row');
    const main = control('button', 'worktrees-switch', ['switch', row.path]);
    main.title = row.path;
    if (row.current) main.setAttribute('aria-current', 'true');
    // still in tab order, unlike a disabled button
    if (!row.current && !row.switchable) main.setAttribute('aria-disabled', 'true');
    const name = element('span', 'worktrees-name');
    name.append(element('span', 'worktrees-title', row.title), element('span', 'worktrees-branch', row.branch));
    if (row.agent !== null) {
      const agent = element('span', 'agent-status worktrees-agent', row.agent.text);
      agent.dataset.state = row.agent.state;
      name.append(agent);
    }
    main.append(name);
    if (row.error !== null) main.append(element('span', 'worktrees-error', row.error));
    else if (row.stats !== '') main.append(element('span', 'worktrees-stats', row.stats));
    if (row.description !== null) main.append(element('span', 'worktrees-description', row.description));
    for (const note of row.notes) main.append(element('span', 'worktrees-note', note));
    main.addEventListener('click', () => {
      if (row.current) close();
      else if (row.switchable) run(() => onSwitch(row.path));
    });
    // a Control-click opens the row's menu and reaches none of its buttons
    item.addEventListener('click', (event) => event.ctrlKey && event.stopPropagation(), true);
    item.addEventListener('contextmenu', (event) => {
      event.preventDefault();
      onContextMenu({ path: row.path, x: event.clientX, y: event.clientY });
    });
    item.append(main);
    const reviewable = row.reviewable && reviewWork;
    const removal = removeWorktree ? row.remove : null;
    if (!reviewable && removal === null && row.hints.length === 0) return item;

    const actions = element('div', 'worktrees-actions');
    if (reviewable) {
      const review = control('button', 'worktrees-action', ['review', row.path], 'Review');
      review.title = words.worktrees.review;
      review.addEventListener('click', () => run(() => onReview(row.path)));
      actions.append(review);
    }
    if (removal !== null) {
      const remove = control('button', 'worktrees-action', ['remove', row.path], 'Remove');
      remove.disabled = !removal.enabled;
      remove.title = removal.reason ?? (removal.missing ? words.worktrees.removeMissing : words.worktrees.remove);
      remove.addEventListener('click', () => onRemove(row));
      actions.append(remove);
    }
    const status = element('span', 'worktrees-copy-status');
    status.setAttribute('role', 'status');
    row.hints.forEach((hint, index) => {
      const button = control('button', 'worktrees-action', ['copy', row.path, index], hint.label);
      button.title = hint.command;
      button.addEventListener('click', () => copy(hint.command, status));
      actions.append(button);
    });
    actions.append(status);
    item.append(actions);
    return item;
  }

  return {
    isOpen,
    close,
    /** Shows that the overview loads, unless rows already show: a refresh keeps them until its reply replaces them. */
    showLoading() {
      if (shown !== null) return;
      showing = 'loading';
      replace(element('div', 'worktrees-message', words.worktrees.loading));
    },
    /** Shows the header and a row per worktree, with Review while `reviewWork` and Remove while `removeWorktree`. */
    show({ header, rows, reviewWork = true, removeWorktree = true }) {
      const key = JSON.stringify({ header, rows, reviewWork, removeWorktree });
      if (key === shown) return;
      shown = key;
      showing = { header, rows, reviewWork, removeWorktree };
      const list = element('ul', 'worktrees-rows');
      list.append(...rows.map((row) => rowNode(row, { reviewWork, removeWorktree })));
      replace(element('div', 'worktrees-header', header), list);
    },
    /** Shows the header and rows in place of rows already shown, as after an agent status change; a loading or failed popover stays as it is. */
    redraw(content) {
      if (shown !== null) this.show(content);
    },
    /** Shows a failed load's message with Retry, in place of any rows. */
    showError(message) {
      shown = null;
      showing = { error: message };
      const failure = element('div', 'worktrees-message error');
      const retry = control('button', 'worktrees-action', ['retry'], 'Retry');
      retry.addEventListener('click', onRetry);
      failure.append(element('pre', 'worktrees-failure', fill(words.worktrees.failed, { error: message })), retry);
      replace(failure);
    },
    /** Redraws what the popover shows in the window's words; rows keep their texts until the next `show` or `redraw`. */
    setWords(next) {
      words = next;
      shown = null;
      if (showing === 'loading') this.showLoading();
      else if (showing?.error !== undefined) this.showError(showing.error);
      else if (showing !== null) this.show(showing);
    },
  };
}

function control(tag, className, focusKey, text) {
  const node = element(tag, className, text);
  node.type = 'button';
  node.dataset.focus = JSON.stringify(focusKey);
  return node;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
