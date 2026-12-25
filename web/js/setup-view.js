/** The Setup section: a row per check with its title, a status, a switch, detail, a command to copy, its actions and the last failure. */

const TITLE = 'Setup';

/** Creates the section, headed by `title` unless null; `onAction` gets an action's id, `onCopy` a row's id and its text, `onToggle` a switch's id and value. */
export function createSetupSection({ onAction, onCopy, onToggle, title: heading = TITLE }) {
  const node = element('section', 'setup');
  const title = heading === null ? null : element('h1', 'settings-title', heading);
  const list = element('div', 'setup-rows');
  const failed = element('p', 'settings-message settings-failed');
  failed.setAttribute('role', 'alert');
  // the rows are rebuilt on each show, so focus follows a button's key; a button disabled while in flight gets it back once enabled
  let refocus = null;

  function button(key, label, enabled, onClick) {
    const control = element('button', 'settings-reset setup-button', label);
    control.type = 'button';
    control.dataset.key = key;
    control.disabled = !enabled;
    control.addEventListener('click', onClick);
    return control;
  }

  function rowNode(row) {
    const parts = element('section', 'setup-row');
    parts.dataset.row = row.id;
    const head = element('div', 'setup-head');
    head.append(element('span', 'setup-title', row.title));
    if (row.status !== null) head.append(element('span', 'setup-status', row.status));
    parts.append(head);
    if (row.toggle !== null) parts.append(createSwitch(row.toggle, onToggle));
    parts.append(...row.detail.map((text) => element('p', 'setup-detail', text)));
    if (row.command !== null) {
      const command = element('div', 'setup-command');
      const copy = button(`copy ${row.id}`, row.command.label, true, () => onCopy(row.id, row.command.text));
      command.append(element('code', 'setup-command-text', row.command.text), copy);
      parts.append(command);
    }
    if (row.actions.length > 0) {
      const actions = element('div', 'setup-actions');
      actions.append(...row.actions.map((action) => button(`action ${action.id}`, action.label, action.enabled, () => onAction(action.id))));
      parts.append(actions);
    }
    if (row.error !== null) {
      const error = element('p', 'setting-error', row.error);
      error.setAttribute('role', 'alert');
      parts.append(error);
    }
    return parts;
  }

  function showRows(rows) {
    const active = document.activeElement;
    if (active !== null && list.contains(active)) refocus = active.dataset.key ?? null;
    list.replaceChildren(...rows.map(rowNode));
    const target = refocus === null ? null : [...list.querySelectorAll('button, input')].find((control) => control.dataset.key === refocus);
    if (target === undefined) refocus = null;
    if (target && !target.disabled) {
      target.focus();
      refocus = null;
    }
  }

  return {
    node,
    /** Shows one state: loading, ready with the rows, or failed with a message. */
    show(state) {
      if (state.kind === 'loading') {
        node.replaceChildren();
      } else if (state.kind === 'ready') {
        showRows(state.rows);
        if (node.lastChild !== list) node.replaceChildren(...[title, list].filter(Boolean));
      } else {
        failed.textContent = state.message;
        node.replaceChildren(...[title, failed].filter(Boolean));
      }
    },
  };
}

/** A labelled switch, disabled unless `enabled`; `onToggle` gets its id and its new value. */
export function createSwitch({ id, label, on, enabled }, onToggle) {
  const node = element('label', 'setup-switch');
  const control = element('input', 'setup-switch-control');
  control.type = 'checkbox';
  control.setAttribute('switch', '');
  control.dataset.key = `switch ${id}`;
  control.checked = on;
  control.disabled = !enabled;
  control.addEventListener('change', () => onToggle(id, control.checked));
  node.append(element('span', 'setup-switch-label', label), control);
  return node;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
