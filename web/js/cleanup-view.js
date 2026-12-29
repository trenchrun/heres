/** The Clean Up overlay: a modal dialog listing what can be cleaned up, each with a checkbox, and then each item's result. */

import { WORDS } from './words.js';

const SECTIONS = ['worktrees', 'branches', 'check'];

/** Creates the overlay in `dialog`; `onToggle` gets an item's id and tick, `onClose` runs once the dialog has closed. */
export function createCleanupView(dialog, { onToggle, onCleanUp, onRetry, onClose }) {
  let running = false;
  let words = WORDS.gitTerms;
  let showing = null;
  dialog.classList.add('cleanup');
  dialog.tabIndex = -1;
  dialog.setAttribute('aria-label', 'Clean Up');
  // Escape closes the dialog except while the cleanup runs
  dialog.addEventListener('cancel', (event) => {
    if (running) event.preventDefault();
  });
  dialog.addEventListener('close', onClose);

  function close() {
    if (!running) dialog.close();
  }

  function actionButton(className, text, onClick, focus = text) {
    const node = element('button', className, text);
    node.type = 'button';
    node.dataset.focus = focus;
    node.addEventListener('click', onClick);
    return node;
  }

  function rowNode(item, { phase, line }) {
    const row = element(phase === 'results' ? 'div' : 'label', item.enabled ? 'cleanup-row' : 'cleanup-row disabled');
    row.title = item.reason ?? '';
    if (phase !== 'results') {
      const box = element('input', 'cleanup-check');
      box.type = 'checkbox';
      box.checked = item.ticked;
      box.disabled = !item.enabled || phase === 'running';
      box.dataset.focus = item.id;
      box.addEventListener('change', () => onToggle(item.id, box.checked));
      row.append(box);
    }
    const text = element('span', 'cleanup-text');
    text.append(element('span', 'cleanup-title', item.title), element('span', 'cleanup-detail', item.detail));
    if (line !== undefined) text.append(element('span', line.done ? 'cleanup-result done' : 'cleanup-result failed', line.text));
    row.append(text);
    return row;
  }

  function listNodes({ phase, header, note, items, lines }) {
    const nodes = [element('p', 'cleanup-header', header)];
    if (note !== null) nodes.push(element('p', 'cleanup-note', note));
    const body = element('div', 'cleanup-body');
    const names = { ...words.cleanupView, check: 'Check first' };
    for (const key of SECTIONS) {
      const shown = items.filter((item) => item.section === key && (phase !== 'results' || lines.has(item.id)));
      if (shown.length === 0) continue;
      const section = element('section', 'cleanup-section');
      section.append(element('h3', 'cleanup-section-title', names[key]), ...shown.map((item) => rowNode(item, { phase, line: lines?.get(item.id) })));
      body.append(section);
    }
    nodes.push(body);
    return nodes;
  }

  function buttonsNode(state) {
    const buttons = element('div', 'cleanup-buttons');
    if (state.phase === 'failure') buttons.append(actionButton('cleanup-button', 'Retry', onRetry));
    if (state.phase === 'list' || state.phase === 'running') {
      const cancel = actionButton('cleanup-button', 'Cancel', close);
      cancel.disabled = state.phase === 'running';
      const primary = actionButton('cleanup-button primary', state.phase === 'running' ? 'Cleaning Up…' : state.button.label, onCleanUp, 'run');
      primary.disabled = state.phase === 'running' || !state.button.enabled;
      primary.title = state.button.reason ?? '';
      buttons.append(cancel, primary);
    } else {
      buttons.append(actionButton('cleanup-button primary', 'Close', close));
    }
    return buttons;
  }

  // the replaced content keeps the focus on the same control when it is still there, else on the dialog
  function replace(nodes) {
    const focused = dialog.contains(document.activeElement) ? document.activeElement : null;
    dialog.replaceChildren(...nodes);
    if (focused === null) return;
    const key = focused.dataset.focus;
    const same = [...dialog.querySelectorAll('[data-focus]')].find((node) => node.dataset.focus === key && !node.disabled);
    (same ?? dialog).focus();
  }

  return {
    /** Opens the dialog when closed and shows `state`: its `phase` (loading, failure, empty, list, running or results) and that phase's content. */
    show(state) {
      showing = state;
      running = state.phase === 'running';
      const nodes = [element('h2', 'cleanup-heading', 'Clean Up')];
      if (state.phase === 'loading') nodes.push(element('p', 'cleanup-message', 'Reading what can be cleaned up…'));
      if (state.phase === 'failure') nodes.push(element('pre', 'cleanup-message failure', state.error));
      if (state.phase === 'empty') nodes.push(element('p', 'cleanup-message', 'Nothing to clean up.'));
      if (['list', 'running', 'results'].includes(state.phase)) nodes.push(...listNodes(state));
      nodes.push(buttonsNode(state));
      replace(nodes);
      if (!dialog.open) dialog.showModal();
    },
    /** Redraws the open dialog's section names in the window's words; `show` gives its items' texts. */
    setWords(next) {
      words = next;
      if (dialog.open && showing !== null) this.show(showing);
    },
    /** Whether the dialog is open. */
    isOpen() {
      return dialog.open;
    },
    /** Closes the dialog, unless the cleanup runs. */
    close,
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
