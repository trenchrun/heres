/** The one-line summary of a list of changes by kind of file, such as documents, tables, images, videos and code. */

import { sections } from './changes-scroll.js';
import { fileKind } from './file-kinds.js';
import { fill } from './words.js';

const GROUPS = {
  markdown: 'documents',
  text: 'documents',
  word: 'documents',
  pdf: 'documents',
  slides: 'presentations',
  table: 'tables',
  spreadsheet: 'tables',
  notebook: 'notebooks',
  settings: 'settingsFiles',
  image: 'images',
  svg: 'images',
  code: 'code',
  translations: 'translations',
  richText: 'documents',
  document: 'documents',
  deck: 'presentations',
  sheet: 'tables',
  artwork: 'images',
  video: 'videos',
  sound: 'sounds',
  model: 'otherFiles',
  font: 'otherFiles',
  other: 'otherFiles',
};
// the groups that name their files, as documents do
const NAMED = new Set(['documents', 'presentations', 'tables', 'notebooks', 'settingsFiles', 'translations']);
// the groups counted by their own noun from two files up
const COUNTED = new Set(['images', 'videos', 'sounds', 'code']);
// the groups whose names keep their extension, as other files' do
const WHOLE_NAMES = new Set(['translations', 'code', 'otherFiles']);

/** The summary line of a list of changes in the window's words, `more` unlisted ones counted as other files: a phrase per group, joined; '' for none. */
export function changesSummary(changes, words, more = 0) {
  const groups = {
    documents: [], presentations: [], tables: [], notebooks: [], settingsFiles: [], translations: [], images: [], videos: [], sounds: [], code: [],
    otherFiles: [],
  };
  for (const { change } of sections(changes, { showAll: true }).sections) groups[GROUPS[fileKind(change)]].push(change);
  const shown = Object.entries(groups).filter(([kind, group]) => group.length > 0 || (kind === 'otherFiles' && more > 0));
  const alone = shown.length === 1;
  const phrases = shown.map(([kind, group]) =>
    kind === 'otherFiles' && more > 0 ? morePhrase(group.length + more, alone, words.summary) : phrase(kind, group, alone, words.summary),
  );
  if (phrases.length < 2) return phrases[0] ?? '';
  return fill(words.summary.joined, { phrases: phrases.slice(0, -1).join(words.summary.separator), last: phrases.at(-1) });
}

function phrase(kind, group, alone, texts) {
  const status = texts[statusKey(kind, group)];
  const name = fileName(kind, group[0]);
  const count = group.length;
  if (count === 1) return fill(texts.one, { name, status });
  if (NAMED.has(kind)) {
    if (count === 2) return fill(texts.two, { name, second: fileName(kind, group[1]), status });
    return fill(texts[kind], { name, count: count - 1, status });
  }
  if (COUNTED.has(kind)) return fill(texts[kind], { count, status });
  return fill(alone ? texts.files : texts.otherFiles, { count, status });
}

// other files some of which are unlisted, so their statuses are unknown
function morePhrase(count, alone, texts) {
  return fill(alone ? texts.moreFiles : texts.moreOtherFiles, { count, status: texts.changed });
}

function statusKey(kind, group) {
  if (group.every(({ status }) => status === 'A')) return 'added';
  if (group.every(({ status }) => status === 'D')) return 'removed';
  return kind === 'images' && group.length === 1 && group[0].status === 'M' ? 'replaced' : 'changed';
}

function fileName(kind, change) {
  const name = change.path.slice(change.path.lastIndexOf('/') + 1);
  const dot = name.lastIndexOf('.');
  return WHOLE_NAMES.has(kind) || dot <= 0 ? name : name.slice(0, dot);
}
