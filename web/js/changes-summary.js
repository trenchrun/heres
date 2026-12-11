/** The one-line summary of a list of changes by kind of file: documents, images, then other files. */

import { sections } from './changes-scroll.js';
import { fileKind } from './file-kinds.js';
import { fill } from './words.js';

const GROUPS = { markdown: 'documents', text: 'documents', image: 'images', svg: 'images', other: 'otherFiles' };

/** The summary line of a list of changes in the window's words: a phrase per group with changes, joined; '' for none. */
export function changesSummary(changes, words) {
  const groups = { documents: [], images: [], otherFiles: [] };
  for (const { change } of sections(changes, { showAll: true }).sections) groups[GROUPS[fileKind(change)]].push(change);
  const shown = Object.entries(groups).filter(([, group]) => group.length > 0);
  const phrases = shown.map(([kind, group]) => phrase(kind, group, shown.length === 1, words.summary));
  if (phrases.length < 2) return phrases[0] ?? '';
  return fill(words.summary.joined, { phrases: phrases.slice(0, -1).join(words.summary.separator), last: phrases.at(-1) });
}

function phrase(kind, group, alone, texts) {
  const status = texts[statusKey(kind, group)];
  const name = fileName(kind, group[0]);
  const count = group.length;
  if (count === 1) return fill(texts.one, { name, status });
  if (kind === 'documents') {
    if (count === 2) return fill(texts.two, { name, second: fileName(kind, group[1]), status });
    return fill(texts.documents, { name, count: count - 1, status });
  }
  if (kind === 'images') return fill(texts.images, { count, status });
  return fill(alone ? texts.files : texts.otherFiles, { count, status });
}

function statusKey(kind, group) {
  if (group.every(({ status }) => status === 'A')) return 'added';
  if (group.every(({ status }) => status === 'D')) return 'removed';
  return kind === 'images' && group.length === 1 && group[0].status === 'M' ? 'replaced' : 'changed';
}

function fileName(kind, change) {
  const name = change.path.slice(change.path.lastIndexOf('/') + 1);
  const dot = name.lastIndexOf('.');
  return kind === 'otherFiles' || dot <= 0 ? name : name.slice(0, dot);
}
