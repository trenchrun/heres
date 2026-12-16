/** The setup assistant's page: the mode question, or a step's frame with its title, content, buttons and last failure, and the load's states. */

import { createModeQuestion } from './modes-view.js';
import { createSetupSection, createSwitch } from './setup-view.js';

const TRY_AGAIN = 'Try Again';

/** Creates the page in `root`; `onButton` and `onAction` get a button's or action's id, `onCopy` a block's id and text, `onToggle` a switch's id and value. */
export function createSetupAssistantView(root, { onButton, onAction, onCopy, onToggle, onChoose, onRetry }) {
  root.classList.add('setup-assistant');
  const question = createModeQuestion({ onChoose });
  const rows = createSetupSection({ onAction, onCopy, onToggle, title: null });
  const frame = element('section', 'setup-step');
  const title = element('h1', 'setup-step-title');
  title.tabIndex = -1;
  const content = element('div', 'setup-step-content');
  const buttons = element('div', 'setup-step-buttons');
  const error = element('p', 'setting-error setup-step-error');
  error.setAttribute('role', 'alert');
  frame.append(title, content, error, buttons);

  const failed = element('div', 'setup-failed');
  failed.setAttribute('role', 'alert');
  const failedMessage = element('p', 'settings-message settings-failed');
  const retry = button('retry', TRY_AGAIN, false, onRetry);
  failed.append(failedMessage, retry);

  let shownStep = null;
  // the frame is rebuilt on each show, so focus follows a button's key; a button disabled while in flight gets it back once enabled
  let refocus = null;

  function button(key, label, primary, onClick) {
    const control = element('button', primary ? 'setup-step-button primary' : 'setup-step-button', label);
    control.type = 'button';
    control.dataset.key = key;
    control.addEventListener('click', onClick);
    return control;
  }

  function block(item) {
    if (item.kind === 'row') return rows.node;
    if (item.kind === 'command') {
      const command = element('div', 'setup-command');
      command.append(element('code', 'setup-command-text', item.text), button(`copy ${item.id}`, item.label, false, () => onCopy(item.id, item.text)));
      return command;
    }
    if (item.kind === 'toggle') return createSwitch(item, onToggle);
    return element('p', item.kind === 'note' ? 'setup-step-note' : 'setup-step-text', item.text);
  }

  function showStep(step) {
    const active = document.activeElement;
    if (active !== null && frame.contains(active) && active.dataset.key !== undefined) refocus = active.dataset.key;
    const moved = step.id !== shownStep;
    shownStep = step.id;
    frame.dataset.step = step.id;
    title.textContent = step.title;
    // a step's rows show together in one section, where its first row is
    const stepRows = step.content.filter((item) => item.kind === 'row');
    if (stepRows.length > 0) rows.show({ kind: 'ready', rows: stepRows.map((item) => item.row) });
    content.replaceChildren(...step.content.filter((item) => item.kind !== 'row' || item === stepRows[0]).map(block));
    buttons.replaceChildren(
      ...step.buttons.map(({ id, label, enabled, primary }) => Object.assign(button(`step ${id}`, label, primary, () => onButton(id)), { disabled: !enabled })),
    );
    error.hidden = step.error === null;
    error.textContent = step.error ?? '';
    if (root.firstChild !== frame) root.replaceChildren(frame);
    if (moved) {
      refocus = null;
      const controls = [...buttons.querySelectorAll('button:not(:disabled)')];
      (controls.find((control) => control.classList.contains('primary')) ?? title).focus();
      return;
    }
    const target = refocus === null ? null : [...frame.querySelectorAll('button, input')].find((control) => control.dataset.key === refocus);
    if (target === undefined) refocus = null;
    if (target && !target.disabled) {
      target.focus();
      refocus = null;
    }
  }

  return {
    /** Shows one state: loading, failed with a message and Try Again, the mode question in its state, or a step. */
    show(state) {
      if (state.kind === 'loading') {
        shownStep = null;
        root.replaceChildren();
      } else if (state.kind === 'failed') {
        shownStep = null;
        failedMessage.textContent = state.message;
        root.replaceChildren(failed);
        retry.focus();
      } else if (state.kind === 'mode') {
        shownStep = 'mode';
        if (root.firstChild !== question.node) root.replaceChildren(question.node);
        question.show(state.question);
      } else {
        showStep(state.step);
      }
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
