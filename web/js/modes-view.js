/** The Settings page's modes: the question asked while no mode is chosen, and the Modes section with each mode's tools. */

import { QUESTION } from './modes-model.js';
import { MODE_NAMES } from './tools.js';

const TITLE = 'Modes';
const DEFAULT_LABEL = 'Default mode';
const DEFAULT_DESCRIPTION = 'For repositories without their own mode (View ▸ Mode).';
const NOT_CHOSEN = 'Not chosen';
const TOOLS_FOR = 'Tools for';
const CHANGED = 'Changed';
const RESET_MODES = 'Reset Modes';

/** Creates the mode question; `onChoose` gets the chosen mode's id. */
export function createModeQuestion({ onChoose }) {
  const node = element('section', 'mode-question');
  const choices = element('div', 'mode-choices');
  let chosen = null;
  const buttons = QUESTION.modes.map(({ id, label, description }) => {
    const button = element('button', 'mode-choice');
    button.type = 'button';
    button.append(element('span', 'mode-choice-name', label), element('span', 'mode-choice-description', description));
    button.addEventListener('click', () => {
      chosen = button;
      onChoose(id);
    });
    return button;
  });
  choices.append(...buttons);
  const error = alert('p', 'setting-error');
  node.append(element('h1', null, QUESTION.heading), choices, error, element('p', 'mode-question-footer', QUESTION.footer));

  return {
    node,
    /** Shows one state: asking, saving with the choices disabled, or failed with a message. */
    show(state) {
      for (const button of buttons) button.disabled = state.kind === 'saving';
      error.hidden = state.kind !== 'failed';
      error.textContent = state.kind === 'failed' ? state.message : '';
      if (state.kind === 'failed') chosen?.focus();
    },
  };
}

/** Creates the Modes section; `onDefaultMode` and `onShowMode` get a mode's id, `onChange` a row's id and value, `onReset` and `onResetModes` a click. */
export function createModesSection({ onDefaultMode, onShowMode, onChange, onReset, onResetModes }) {
  const node = element('section', 'modes');
  const title = element('h1', 'settings-title', TITLE);
  const rows = new Map();
  const headings = new Map();
  let order = '';

  const defaultMode = element('select', 'setting-control');
  defaultMode.addEventListener('change', () => onDefaultMode(defaultMode.value));
  const defaultRow = setting('defaultMode', DEFAULT_LABEL, defaultMode);
  defaultRow.description.textContent = DEFAULT_DESCRIPTION;

  const shownMode = element('select', 'setting-control');
  shownMode.addEventListener('change', () => onShowMode(shownMode.value));
  const shownRow = setting('shownMode', TOOLS_FOR, shownMode);
  shownRow.node.classList.add('modes-shown');
  shownRow.description.hidden = true;

  const list = element('div', 'modes-rows');
  const reset = element('button', 'settings-reset modes-reset');
  reset.type = 'button';
  reset.addEventListener('click', onReset);
  const resetError = alert('p', 'setting-error');
  const resetRow = element('div', 'modes-reset-row');
  resetRow.append(reset, resetError);
  const ready = element('div', 'modes-ready');
  ready.append(defaultRow.node, shownRow.node, list, resetRow);

  const unreadable = alert('div', 'settings-unreadable');
  unreadable.hidden = false;
  const unreadableMessage = element('p', 'settings-message');
  const resetModes = element('button', 'settings-reset', RESET_MODES);
  resetModes.type = 'button';
  resetModes.addEventListener('click', onResetModes);
  unreadable.append(unreadableMessage, resetModes);

  const failed = alert('p', 'settings-message settings-failed');
  failed.hidden = false;
  // a control disabled while a request is in flight loses focus, so it gets it back with the reply
  let refocus = null;

  function toolRow({ id, kind }) {
    const key = `${kind} ${id}`;
    if (rows.has(key)) return rows.get(key);
    const control = element(kind === 'switch' ? 'input' : 'select', 'setting-control');
    if (kind === 'switch') {
      control.type = 'checkbox';
      control.setAttribute('switch', '');
    }
    control.addEventListener('change', () => onChange(id, kind === 'switch' ? control.checked : control.value));
    const parts = setting(`tool-${id}`, '', control);
    rows.set(key, parts);
    return parts;
  }

  function heading(region) {
    if (!headings.has(region.id)) {
      const parts = { node: element('div', 'modes-region'), label: element('h2', 'settings-section'), description: element('p', 'modes-region-description') };
      parts.node.append(parts.label, parts.description);
      headings.set(region.id, parts);
    }
    const parts = headings.get(region.id);
    parts.label.textContent = region.label;
    parts.description.textContent = region.description;
    return parts.node;
  }

  function showRow(row, { busy, error }) {
    const parts = toolRow(row);
    parts.label.textContent = row.label;
    parts.changed.hidden = !row.customized;
    parts.description.textContent = row.description;
    parts.cost.hidden = row.cost === null;
    parts.cost.textContent = row.cost ?? '';
    if (!busy && row.kind === 'switch') parts.control.checked = row.value;
    if (!busy && row.kind === 'choice') {
      parts.control.replaceChildren(...row.options.map((option) => Object.assign(element('option', null, option.label), { value: option.value })));
      parts.control.value = row.value;
    }
    parts.control.disabled = busy;
    showError(parts.error, error);
    return parts.node;
  }

  function showReady({ defaultMode: chosen, shown, modes, rows: shownRows, reset: resetState, error, busy }) {
    const errorFor = (id) => (error?.id === id ? error.message : null);
    const modeOptions = (ids) => ids.map((id) => Object.assign(element('option', null, MODE_NAMES[id]), { value: id }));
    if (!busy.has('defaultMode')) {
      const notChosen = Object.assign(element('option', null, NOT_CHOSEN), { value: '', disabled: true });
      defaultMode.replaceChildren(...(chosen === null ? [notChosen] : []), ...modeOptions(modes));
      defaultMode.value = chosen ?? '';
    }
    defaultMode.disabled = busy.has('defaultMode');
    showError(defaultRow.error, errorFor('defaultMode'));
    shownMode.replaceChildren(...modeOptions(modes));
    shownMode.value = shown;
    let region = null;
    const nodes = [];
    for (const row of shownRows) {
      if (row.region.id !== region) nodes.push(heading(row.region));
      region = row.region.id;
      nodes.push(showRow(row, { busy: busy.has(row.id), error: errorFor(row.id) }));
    }
    const key = shownRows.map((row) => `${row.kind} ${row.id}`).join('\n');
    if (key !== order) list.replaceChildren(...nodes);
    order = key;
    reset.textContent = resetState.label;
    reset.disabled = !resetState.enabled || busy.size > 0;
    showError(resetError, errorFor('reset'));
  }

  function holdFocus(apply) {
    const active = document.activeElement;
    apply();
    if (active !== null && node.contains(active) && active.disabled) refocus = active;
    if (refocus !== null && !refocus.disabled && refocus.isConnected) {
      refocus.focus();
      refocus = null;
    }
  }

  return {
    node,
    /** Shows one state: loading, ready with its busy controls, unreadable with Reset Modes, or failed with a message. */
    show(state) {
      if (state.kind === 'loading') {
        node.replaceChildren();
      } else if (state.kind === 'ready') {
        holdFocus(() => {
          showReady(state);
          if (node.lastChild !== ready) node.replaceChildren(title, ready);
        });
      } else if (state.kind === 'unreadable') {
        holdFocus(() => {
          unreadableMessage.textContent = state.message;
          resetModes.disabled = state.busy;
          if (node.lastChild !== unreadable) node.replaceChildren(title, unreadable);
        });
      } else {
        failed.textContent = state.message;
        node.replaceChildren(title, failed);
      }
    },
  };
}

// a row as the agent settings lay theirs out: the label, a changed mark and the control, then the description, a cost line and an error
function setting(id, label, control) {
  const parts = { node: element('section', 'setting'), label: element('label', 'setting-label', label), control };
  parts.label.htmlFor = control.id = `modes-${id}`;
  parts.changed = element('span', 'mode-changed', CHANGED);
  parts.changed.hidden = true;
  const head = element('div', 'setting-head');
  head.append(parts.label, parts.changed, control);
  parts.description = element('p', 'setting-description');
  parts.cost = element('p', 'setting-cost');
  parts.cost.hidden = true;
  parts.error = alert('p', 'setting-error');
  parts.node.append(head, parts.description, parts.cost, parts.error);
  return parts;
}

function showError(node, message) {
  node.hidden = message === null;
  node.textContent = message ?? '';
}

function alert(tag, className) {
  const node = element(tag, className);
  node.setAttribute('role', 'alert');
  node.hidden = true;
  return node;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
