/** Settings view: draws a JSON or YAML file's changed settings under their parents' headings, with swatches, groups' leaves and cards under entries. */

import { countsText, groupEntries, pathLabels } from './settings-diff.js';
import { fill } from './words.js';

const MAX_SHOWN = 500;
const MAX_TEXT = 200;
const MARKS = { added: 'settings-file-added', removed: 'settings-file-removed' };

/** Creates the settings view in `root`. */
export function createSettingsFileView(root) {
  root.classList.add('settings-file-view');
  // the arguments of the last draw, and whether its entries past the first 500 show
  let shown = null;
  let expanded = false;

  function draw() {
    const { settings, words, top, cards, highlight } = shown;
    const content = element('div', 'settings-file-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const { entries } = settings;
    if (settings.formattingOnly) {
      content.append(element('div', 'settings-file-message', words.settings.formattingOnly));
    } else if (entries.length === 0) {
      content.append(element('div', 'settings-file-message', words.settings.noSettings));
    } else {
      const counts = countsText(settings.counts, words);
      if (settings.status === 'changed' && counts !== '') content.append(element('div', 'settings-file-counts', counts));
      // entries past the first 500 show once asked for, or when a card or a highlight is on one of them
      const placed = [...cards.keys(), ...highlight];
      const all = expanded || placed.some((index) => index >= MAX_SHOWN);
      const drawn = all ? entries : entries.slice(0, MAX_SHOWN);
      const indices = new Map(entries.map((entry, index) => [entry, index]));
      const plain = settings.status !== 'changed';
      for (const group of groupEntries(drawn)) {
        const headed = group.parent.length > 0;
        const block = element('div', headed ? 'settings-file-group settings-file-headed' : 'settings-file-group');
        if (headed) block.append(element('div', 'settings-file-heading', pathLabels(group.parent, words).join(words.settings.separator)));
        for (const entry of group.entries) {
          const index = indices.get(entry);
          block.append(entryNode(entry, { words, plain, highlighted: highlight.has(index) }));
          const under = cards.get(index) ?? [];
          if (under.length > 0) block.append(cardsBlock(under));
        }
        content.append(block);
      }
      if (drawn.length < entries.length) {
        const button = element('button', 'settings-file-more', fill(words.settings.showMore, { count: entries.length - drawn.length }));
        button.addEventListener('click', () => {
          expanded = true;
          draw();
        });
        content.append(button);
      }
    }
    root.replaceChildren(content);
  }

  return {
    /** Draws a settings diff with the top's nodes, the cards under entries by index and the highlighted entries' indices. */
    show({ settings, words, top = [], cards = new Map(), highlight = new Set() }) {
      if (settings !== shown?.settings) expanded = false;
      shown = { settings, words, top, cards, highlight };
      draw();
    },
    /** Scrolls the first highlighted entry into view; returns false when none shows. */
    revealHighlight() {
      const node = root.querySelector('.settings-file-highlight');
      node?.scrollIntoView({ block: 'center', inline: 'nearest' });
      return node !== null;
    },
  };
}

// an entry's last label, then its value or values by its op; an added or deleted file's values show unmarked
function entryNode(entry, { words, plain, highlighted }) {
  const node = element('div', `settings-file-entry${highlighted ? ' settings-file-highlight' : ''}`);
  const label = pathLabels(entry.path, words).at(-1);
  if (label !== undefined) node.append(element('span', 'settings-file-key', label));
  const value = element('div', 'settings-file-value');
  if (plain) {
    value.append(...valueNodes(entry.old ?? entry.new, null, words));
  } else if (entry.op !== 'changed') {
    value.append(...valueNodes(entry.op === 'added' ? entry.new : entry.old, entry.op, words));
  } else if (isGroup(entry.old) || isGroup(entry.new)) {
    value.append(...valueNodes(entry.old, 'removed', words), ...valueNodes(entry.new, 'added', words));
  } else if (entry.inline !== null) {
    value.append(inlineNode(entry.old.text, entry.new.text, entry.inline));
  } else {
    const old = scalarNode(entry.old, words, 'del', 'settings-file-old');
    value.append(old, element('span', 'settings-file-arrow', ' → '), scalarNode(entry.new, words, 'span', 'settings-file-new'));
  }
  node.append(value);
  return node;
}

// a scalar marked by `mark`, or a group's "Added" or "Removed" with its leaves beneath, then "and N more"
function valueNodes(value, mark, words) {
  if (!isGroup(value)) return [scalarNode(value, words, mark === 'removed' ? 'del' : 'span', MARKS[mark] ?? '')];
  const nodes = [];
  if (mark !== null) nodes.push(element('span', `settings-file-mark ${MARKS[mark]}`, words.settings[mark === 'added' ? 'groupAdded' : 'groupRemoved']));
  const leaves = element('div', 'settings-file-leaves');
  for (const leaf of value.leaves) {
    const row = element('div', 'settings-file-leaf');
    row.append(element('span', 'settings-file-key', pathLabels(leaf.path, words).join(words.settings.separator)), scalarNode(leaf.value, words, 'span', ''));
    leaves.append(row);
  }
  if (value.count > value.leaves.length) {
    leaves.append(element('div', 'settings-file-leaf settings-file-rest', fill(words.settings.more, { count: value.count - value.leaves.length })));
  }
  nodes.push(leaves);
  return nodes;
}

// a value's text, cut at 200 characters with its whole text on hover, after a swatch of its color; an empty string as "empty"
function scalarNode(scalar, words, tag, className) {
  const node = element(tag, `settings-file-scalar ${className}`.trim());
  if (scalar.color !== null) {
    const swatch = element('span', 'settings-file-swatch');
    // colorOf matched the text as a CSS color, which is set as a value, never as CSS text
    swatch.style.backgroundColor = scalar.color;
    node.append(swatch);
  }
  if (scalar.type === 'string' && scalar.text === '') {
    node.append(element('em', 'settings-file-empty', words.settings.empty));
    return node;
  }
  const characters = [...scalar.text];
  if (characters.length <= MAX_TEXT) {
    node.append(scalar.text);
  } else {
    node.append(`${characters.slice(0, MAX_TEXT - 1).join('')}…`);
    node.title = scalar.text;
  }
  return node;
}

// a long or multi-line string's change: deleted words struck through and inserted words marked
function inlineNode(oldText, newText, segments) {
  const node = element('span', 'settings-file-inline');
  for (const segment of segments) {
    if (segment.op === 'equal') node.append(newText.slice(...segment.new));
    else if (segment.op === 'delete') node.append(element('del', 'settings-file-delete', oldText.slice(...segment.old)));
    else node.append(element('ins', 'settings-file-insert', newText.slice(...segment.new)));
  }
  return node;
}

function isGroup(value) {
  return value !== null && 'leaves' in value;
}

function cardsBlock(cards, modifier = '') {
  const block = element('div', `diff-notes ${modifier}`.trim());
  block.append(...cards);
  return block;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
