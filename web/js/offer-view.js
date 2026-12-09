/** The offer bar, which offers to turn on a tool that's off when something arrives that needs it. */

/** Creates the offer bar in `root`; `onTurnOn` and `onDismiss` run from its buttons. */
export function createOfferBar(root, { onTurnOn, onDismiss }) {
  const text = element('span', 'offer-text');
  const turnOn = element('button', 'offer-turn-on');
  const dismiss = element('button', 'offer-dismiss', 'Dismiss');
  const failure = element('div', 'offer-failure');
  failure.setAttribute('role', 'alert');
  turnOn.addEventListener('click', onTurnOn);
  dismiss.addEventListener('click', onDismiss);
  // the buttons take no focus, so the log or a text selection keeps it
  for (const control of [turnOn, dismiss]) control.addEventListener('mousedown', (event) => event.preventDefault());
  const line = element('div', 'offer-line');
  line.append(text, turnOn, dismiss);
  root.classList.add('offer-bar');
  root.setAttribute('aria-label', 'Offer');
  root.replaceChildren(line, failure);
  root.hidden = true;

  return {
    /** Shows `{ kind: 'hidden' }`, or the offer's text and Turn On titled `turnOn` while `offering`, disabled while `busy`, with `message` once `failed`. */
    show(state) {
      root.hidden = state.kind === 'hidden';
      if (root.hidden) return;
      text.textContent = state.text;
      turnOn.textContent = state.turnOn;
      turnOn.disabled = dismiss.disabled = state.kind === 'busy';
      failure.textContent = state.kind === 'failed' ? state.message : '';
      failure.hidden = state.kind !== 'failed';
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
