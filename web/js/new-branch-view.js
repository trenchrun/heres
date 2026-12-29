/** The New Branch dialog: a name checked as it's typed, where the branch starts, Switch to It, and Create. */

import { newBranchForm } from './branches.js';
import { WORDS } from './words.js';

/** Creates the dialog in `dialog`; `onCreate({ name, start, switchTo })` resolves to whether it went ahead, or rejects with git's message. */
export function createNewBranchView(dialog, { onCreate }) {
  const name = element('input', 'new-branch-name');
  Object.assign(name, { type: 'text', placeholder: 'Name', autocomplete: 'off', spellcheck: false });
  const message = element('p', 'new-branch-message');
  message.id = 'new-branch-message';
  name.setAttribute('aria-describedby', message.id);
  const from = element('p', 'new-branch-start');
  const switchTo = element('input');
  Object.assign(switchTo, { type: 'checkbox', checked: true });
  const switchLabel = element('label', 'new-branch-switch');
  switchLabel.append(switchTo, 'Switch to It');
  const cancel = element('button', 'new-branch-button', 'Cancel');
  cancel.type = 'button';
  const create = element('button', 'new-branch-button primary', 'Create');
  create.type = 'submit';
  const buttons = element('div', 'new-branch-buttons');
  buttons.append(cancel, create);
  const form = element('form', 'new-branch-form');
  form.append(name, message, from, switchLabel, buttons);
  const heading = element('h2', 'new-branch-heading');
  dialog.classList.add('new-branch');
  dialog.replaceChildren(heading, form);
  let words = WORDS.gitTerms;
  showWords();
  let start = null;
  let refs = [];
  let busy = null;
  let creating = false;
  let error = null;

  // Escape closes the dialog except while the branch is being created
  dialog.addEventListener('cancel', (event) => {
    if (creating) event.preventDefault();
  });
  cancel.addEventListener('click', () => dialog.close());
  name.addEventListener('input', () => {
    error = null;
    render();
  });
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (!current().enabled) return;
    creating = true;
    error = null;
    render();
    let created = false;
    try {
      created = await onCreate({ name: name.value, start: start.hash, switchTo: switchTo.checked });
    } catch (failure) {
      error = failure.message;
    }
    creating = false;
    if (created) {
      dialog.close();
      return;
    }
    render();
    name.focus();
  });

  function current() {
    return newBranchForm({ name: name.value, refs, busy, creating, error }, words);
  }

  function showWords() {
    name.setAttribute('aria-label', words.newBranch.name);
    dialog.setAttribute('aria-label', words.newBranch.title);
    heading.textContent = words.newBranch.title;
  }

  function render() {
    const state = current();
    for (const input of [name, switchTo, cancel]) input.disabled = !state.editable;
    create.disabled = !state.enabled;
    create.textContent = state.label;
    message.textContent = state.message?.text ?? '';
    message.className = state.message === null ? 'new-branch-message' : `new-branch-message ${state.message.kind}`;
    name.setAttribute('aria-invalid', String(state.message?.kind === 'problem'));
  }

  return {
    /** Opens the dialog at `start`, as newBranchStart names it, with an empty name and Switch to It on; focuses the name while it's open. */
    open({ start: at, refs: shownRefs, busy: reason }) {
      if (dialog.open) {
        name.focus();
        return;
      }
      start = at;
      refs = shownRefs;
      busy = reason;
      error = null;
      name.value = '';
      switchTo.checked = true;
      from.textContent = `From ${at.text}`;
      from.title = at.hash;
      render();
      dialog.showModal();
      name.focus();
    },
    /** Closes the dialog, unless the branch is being created. */
    close() {
      if (!creating) dialog.close();
    },
    /** Checks the name against the current refs and shows the busy reason, the running action's or null. */
    update({ refs: shownRefs, busy: reason }) {
      refs = shownRefs;
      busy = reason;
      if (dialog.open) render();
    },
    /** Redraws the dialog's texts and the name's problem in the window's words. */
    setWords(next) {
      words = next;
      showWords();
      if (dialog.open) render();
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
