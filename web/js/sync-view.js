/** The footer's tracking indicator with the Fetch, Pull and Get Latest buttons, and the banner above the footer that shows an action's error. */

import { trackingLabel } from './sync.js';
import { WORDS } from './words.js';

/** Creates the controls in `root` and the error banner in `banner`; the handlers get the button clicks. */
export function createSyncView(root, banner, { onFetch = () => {}, onPull = () => {}, onGetLatest = () => {}, onDismissError = () => {} } = {}) {
  const indicator = element('span', 'sync-tracking');
  const fetchButton = element('button', 'sync-action');
  const pullButton = element('button', 'sync-action');
  const getLatestButton = element('button', 'sync-action');
  fetchButton.addEventListener('click', onFetch);
  pullButton.addEventListener('click', onPull);
  getLatestButton.addEventListener('click', onGetLatest);
  root.classList.add('sync');
  root.replaceChildren(indicator, fetchButton, pullButton, getLatestButton);
  root.hidden = true;
  let words = WORDS.gitTerms;
  let shown = null;

  const message = element('pre', 'sync-error-message');
  const dismiss = element('button', 'sync-error-dismiss', 'Dismiss');
  dismiss.addEventListener('click', onDismissError);
  banner.classList.add('sync-error');
  banner.setAttribute('role', 'alert');
  banner.replaceChildren(message, dismiss);
  banner.hidden = true;

  function showAction(button, action) {
    button.textContent = action.label;
    button.disabled = !action.enabled;
    button.title = action.reason ?? '';
  }

  return {
    /** Shows the tracking and action states, or no controls while they are null, the sync buttons that are on, and an action's error or none. */
    show({ tracking, actions, error, fetch = true, pull = true, getLatest = false }) {
      shown = { tracking, actions, error, fetch, pull, getLatest };
      root.hidden = actions === null;
      if (actions !== null) {
        const label = trackingLabel(tracking, words);
        indicator.hidden = label === null;
        indicator.textContent = label?.text ?? '';
        indicator.title = label?.title ?? '';
        indicator.classList.toggle('muted', label?.muted === true);
        fetchButton.hidden = !fetch;
        pullButton.hidden = !pull;
        getLatestButton.hidden = !getLatest;
        showAction(fetchButton, actions.fetch);
        showAction(pullButton, actions.pull);
        showAction(getLatestButton, actions.getLatest);
        pullButton.classList.toggle('emphasised', actions.pull.emphasised);
        getLatestButton.classList.toggle('emphasised', actions.getLatest.emphasised);
      }
      banner.hidden = error === null;
      message.textContent = error ?? '';
    },
    /** Redraws the tracking indicator in the window's words; the actions' labels and reasons stay until the next `show`. */
    setWords(next) {
      words = next;
      if (shown !== null) this.show(shown);
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
