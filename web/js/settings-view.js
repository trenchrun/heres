/** The Settings page: an introduction at first launch, the Setup and Modes sections, and a row per agent setting with its savings, and their failure states. */

const INTRODUCTION_TITLE = 'Welcome to Heres';
const INTRODUCTION = [
  'Heres works with coding agents: they link to history in Heres, read what you select and address the reviews you send.',
  "These settings choose what Heres adds to an agent's context, and Heres ▸ Settings… opens them again.",
];
const AGENT_TITLE = 'Agent context';
const LEGEND = "The savings show how much of an agent's context each setting frees, at most, when turned off or lowered.";
const FOOTER = [
  'No setting turns off the heres skill: its description is in every session, and it loads only when you ask for Heres.',
  "The MCP server's instructions are in each session that loads it, without the parts of the tools turned off.",
];
const SKILLS_FAILURE = "Heres couldn't update its skills:";

/** Creates the page in `root`: the introduction when `first`, the `setup` and `modes` nodes, then the agent settings; `onChange` gets a setting and value. */
export function createSettingsView(root, { first, setup, modes, onChange, onReset }) {
  root.classList.add('settings');
  const rows = new Map();
  const page = [];
  if (first) {
    const introduction = element('section', 'settings-introduction');
    introduction.append(element('h1', null, INTRODUCTION_TITLE), ...INTRODUCTION.map((text) => element('p', null, text)));
    page.push(introduction);
  }
  const agent = element('div', 'settings-agent');
  page.push(setup, modes, element('h1', 'settings-title', AGENT_TITLE), agent);
  root.replaceChildren(...page);
  const ready = element('div', 'settings-ready');
  const list = element('div', 'settings-rows');
  ready.append(element('p', 'settings-legend', LEGEND), list, ...FOOTER.map((text) => element('p', 'settings-footer', text)));

  const unreadable = element('div', 'settings-unreadable');
  unreadable.setAttribute('role', 'alert');
  const unreadableMessage = element('p', 'settings-message');
  const reset = element('button', 'settings-reset', 'Reset to Defaults');
  reset.type = 'button';
  reset.addEventListener('click', onReset);
  unreadable.append(unreadableMessage, reset);

  const failed = element('p', 'settings-message settings-failed');
  failed.setAttribute('role', 'alert');
  // a control disabled while a request is in flight loses focus, so it gets it back with the reply
  let refocus = null;

  function row({ id, kind }, heading) {
    if (heading !== null) list.append(element('h2', 'settings-section', heading));
    const control = element(kind === 'toggle' ? 'input' : 'select', 'setting-control');
    const label = element('label', 'setting-label');
    label.htmlFor = control.id = `setting-${id}`;
    if (kind === 'toggle') {
      control.type = 'checkbox';
      control.setAttribute('switch', '');
    }
    control.addEventListener('change', () => onChange(id, kind === 'toggle' ? control.checked : Number(control.value)));
    const saving = element('span', 'setting-saving');
    const head = element('div', 'setting-head');
    head.append(label, saving, control);
    const parts = { node: element('section', 'setting'), label, saving, control };
    for (const name of ['description', 'cost', 'off', 'warning', 'error']) parts[name] = element('p', `setting-${name}`);
    parts.warning.setAttribute('role', 'alert');
    parts.error.setAttribute('role', 'alert');
    parts.node.append(head, parts.description, parts.cost, parts.off, parts.warning, parts.error);
    list.append(parts.node);
    rows.set(id, parts);
    return parts;
  }

  function showRow(setting, { heading, busy, error, warning }) {
    const parts = rows.get(setting.id) ?? row(setting, heading);
    parts.label.textContent = setting.label;
    parts.saving.hidden = setting.saving === null;
    parts.saving.textContent = setting.saving === null ? '' : `${setting.saving.label} savings`;
    parts.saving.dataset.level = setting.saving?.id ?? '';
    if (setting.kind === 'toggle') {
      parts.control.checked = setting.value;
    } else {
      parts.control.replaceChildren(...setting.options.map((option) => Object.assign(element('option', null, option.label), { value: String(option.value) })));
      parts.control.value = String(setting.value);
    }
    parts.control.disabled = busy;
    parts.description.textContent = setting.description;
    parts.cost.textContent = setting.cost;
    parts.off.textContent = setting.offText;
    parts.warning.hidden = warning === null;
    parts.warning.replaceChildren(...(warning === null ? [] : [element('strong', null, SKILLS_FAILURE), ` ${warning}`]));
    parts.error.hidden = error === null;
    parts.error.textContent = error ?? '';
  }

  function holdFocus(busy, apply) {
    if (busy) refocus ??= [...[...rows.values()].map((parts) => parts.control), reset].find((control) => control === document.activeElement) ?? null;
    apply();
    if (!busy) {
      refocus?.focus();
      refocus = null;
    }
  }

  return {
    /** Shows `node` alone in place of the page, until `uncover`. */
    cover(node) {
      root.replaceChildren(node);
    },
    /** Shows the page again. */
    uncover() {
      root.replaceChildren(...page);
    },
    /** Shows the agent settings' state: loading, ready with the rows, unreadable with Reset to Defaults, or failed with a message. */
    show(state) {
      if (state.kind === 'loading') {
        agent.replaceChildren();
      } else if (state.kind === 'ready') {
        holdFocus(state.busy, () => {
          let section = null;
          for (const setting of state.rows) {
            showRow(setting, {
              heading: setting.section === section ? null : setting.section,
              busy: state.busy,
              error: state.saveError?.id === setting.id ? state.saveError.message : null,
              warning: setting.id === 'links' ? state.skillsFailure : null,
            });
            section = setting.section;
          }
          if (agent.firstChild !== ready) agent.replaceChildren(ready);
        });
      } else if (state.kind === 'unreadable') {
        holdFocus(state.busy, () => {
          unreadableMessage.textContent = state.message;
          reset.disabled = state.busy;
          if (agent.firstChild !== unreadable) agent.replaceChildren(unreadable);
        });
      } else {
        failed.textContent = state.message;
        agent.replaceChildren(failed);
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
