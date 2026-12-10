/** The drafts switcher: the toolbar button naming the shown folder, and its popover with a row per folder from the worktree overview. */

import { WORDS, fill } from './words.js';

const GAP = 4;
const MARGIN = 8;

/** Creates the switcher on its toolbar button: `onOpen` when the popover opens, `onPick` with a row's path, `onRetry` after an error. */
export function createDraftsView(root, button, { onOpen = () => {}, onPick = () => {}, onRetry = () => {} } = {}) {
  const label = element('span', 'drafts-label');
  button.replaceChildren(label);
  root.classList.add('drafts');
  root.tabIndex = -1;
  let words = WORDS.gitTerms;
  // what the popover shows: 'loading', the rows' content or a failed load's { error }, for a change of words
  let showing = null;
  let shown = null;
  root.setAttribute('aria-label', words.drafts.label);

  root.addEventListener('beforetoggle', (event) => {
    if (event.newState === 'open') place();
  });
  // the popover takes the focus for its keys; focus left in it returns to the button, and a click outside on a control keeps its focus
  root.addEventListener('toggle', (event) => {
    if (event.newState === 'open') {
      root.focus();
      onOpen();
    } else if (document.activeElement === null || document.activeElement === document.body || root.contains(document.activeElement)) {
      button.focus();
    }
  });
  root.addEventListener('keydown', (event) => {
    if ((event.key !== 'ArrowDown' && event.key !== 'ArrowUp') || event.metaKey || event.altKey || event.ctrlKey) return;
    event.preventDefault();
    move(event.key === 'ArrowDown' ? 1 : -1);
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

  // from the popover itself, the first step down takes the first row and the first step up the last
  function move(step) {
    const buttons = [...root.querySelectorAll('.drafts-open')];
    if (buttons.length === 0) return;
    const at = buttons.indexOf(document.activeElement);
    const next = at === -1 ? (step > 0 ? 0 : buttons.length - 1) : Math.max(0, Math.min(buttons.length - 1, at + step));
    buttons[next].focus();
  }

  // replaced content keeps the focus in the popover: on the same row, else on the popover itself
  function replace(...nodes) {
    const focused = root.contains(document.activeElement) ? document.activeElement : null;
    root.replaceChildren(...nodes);
    if (focused === null) return;
    const same = [...root.querySelectorAll('.drafts-open')].find((node) => node.dataset.path === focused.dataset.path);
    (same ?? root).focus();
  }

  function rowNode(row) {
    const item = element('li', row.current ? 'drafts-row current' : 'drafts-row');
    const open = element('button', 'drafts-open');
    open.type = 'button';
    open.dataset.path = row.path;
    open.title = row.path;
    if (row.current) open.setAttribute('aria-current', 'true');
    // still in tab order and reached by the arrow keys, unlike a disabled button
    if (!row.current && !row.openable) open.setAttribute('aria-disabled', 'true');
    const name = element('span', 'drafts-name');
    name.append(element('span', 'drafts-title', row.title));
    if (row.combined) name.append(element('span', 'drafts-mark', words.drafts.combined));
    if (row.missing) name.append(element('span', 'drafts-mark missing', words.drafts.missing));
    open.append(name);
    const facts = [row.changes, row.versions, row.activity].filter((fact) => fact !== null);
    open.append(element('span', 'drafts-facts', facts.join(' · ')));
    if (row.status !== null) {
      const sentence = element('span', 'agent-status drafts-status', row.status.text);
      sentence.dataset.state = row.status.state;
      open.append(sentence);
    }
    open.addEventListener('click', () => {
      if (row.current) close();
      else if (row.openable) {
        close();
        onPick(row.path);
      }
    });
    item.append(open);
    return item;
  }

  return {
    isOpen,
    close,
    /** Shows the shown folder's name on the button, with its path as the tooltip. */
    setLabel(text, path) {
      label.textContent = text;
      button.title = path;
    },
    /** Shows that the overview loads, unless rows already show: a refresh keeps them until its reply replaces them. */
    showLoading() {
      if (shown !== null) return;
      showing = 'loading';
      replace(element('div', 'drafts-message', words.worktrees.loading));
    },
    /** Shows the label on the button and a row per folder. */
    show({ label: text, rows }) {
      label.textContent = text;
      const key = JSON.stringify(rows);
      if (key === shown) return;
      shown = key;
      showing = { label: text, rows };
      const list = element('ul', 'drafts-rows');
      list.append(...rows.map(rowNode));
      replace(list);
    },
    /** Shows the label and rows in place of rows already shown, as after an agent status change; a loading or failed popover stays as it is. */
    redraw(content) {
      if (shown !== null) this.show(content);
    },
    /** Shows a failed load's message with Retry, in place of any rows. */
    showError(message) {
      shown = null;
      showing = { error: message };
      const failure = element('div', 'drafts-message error');
      const retry = element('button', 'drafts-retry', 'Retry');
      retry.type = 'button';
      retry.addEventListener('click', onRetry);
      failure.append(element('pre', 'drafts-failure', fill(words.worktrees.failed, { error: message })), retry);
      replace(failure);
    },
    /** Redraws what the popover shows in the window's words; rows keep their texts until the next `show` or `redraw`. */
    setWords(next) {
      words = next;
      root.setAttribute('aria-label', words.drafts.label);
      shown = null;
      if (showing === 'loading') this.showLoading();
      else if (showing?.error !== undefined) this.showError(showing.error);
      else if (showing !== null) this.show(showing);
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
