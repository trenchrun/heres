/** Names drafts, a branch or a detached folder, in the window's words, and lists the drafts switcher's folders. */

import { statusSentence } from './agent-status.js';
import { formatDate } from './format.js';
import { folderName } from './labels.js';
import { WORDS, fill } from './words.js';

/** @typedef {{ path: string, title: string, current: boolean, openable: boolean, changes: string, versions: string|null, activity: string|null,
               combined: boolean, missing: boolean, status: { state: string, text: string }|null }} DraftRow */

const CLOUD = 'claude/';
// the random ending of a cloud session's branch, told from a word by its digit
const CLOUD_ENDING = /-(?=[a-z]*\d)[a-z\d]{6}$/;

/** A draft's words: a branch's last `/` part or a folder's name, a leading `worktree-` dropped, `-` and `_` as spaces; the name itself if nothing is left. */
export function draftWords(name) {
  const words = name.split('/').at(-1).replace(/^worktree-/, '').replace(/[-_\s]+/g, ' ').trim();
  return words === '' ? name : words;
}

/** A draft's name in the window's words: plain "Draft: new pricing page"; in git terms the branch's short name, or the folder marked detached. */
export function draftName({ branch, folder }, words) {
  const plain = words === WORDS.plainWords;
  if (branch) {
    const short = branch.replace(/^refs\/heads\//, '');
    return fill(words.drafts.branch, { name: plain ? draftWords(short) : short });
  }
  return fill(words.drafts.detached, { name: plain ? draftWords(folder) : folder });
}

/** An online draft's name: plain "Draft from Claude (cloud): gallery page" or "Online draft: spring sale"; in git terms its remote branch's short name. */
export function onlineDraftName({ ref, byClaude }, words) {
  const short = ref.replace(/^refs\/remotes\//, '');
  if (words !== WORDS.plainWords) return fill(words.drafts.online, { name: short });
  const branch = short.slice(short.indexOf('/') + 1);
  if (!branch.startsWith(CLOUD)) return fill(words.drafts.online, { name: draftWords(branch) });
  const named = branch.split('/').at(-1).replace(CLOUD_ENDING, '');
  // an ending with nothing but separators before it is the whole name
  const name = draftWords(/[^-_\s]/.test(named) ? named : branch);
  return fill(byClaude ? words.drafts.cloud : words.drafts.online, { name });
}

/** Where a folder is, for a sentence: the main worktree's folder name, else `draftName` of its draft. */
export function folderPlace({ path, branch, main }, words) {
  return main ? folderName(path) : draftName({ branch, folder: folderName(path) }, words);
}

/** The drafts switcher's label and rows from the worktrees reply's overview; `statuses` gives sentences when Plain status is on, `layout` is the timeline's. */
export function draftRows(overview, root, nowMs, words, { statuses = new Map(), layout = null, locale, timeZone } = {}) {
  const rows = overview.worktrees.map((entry) => {
    const title = folderPlace(entry, words);
    const comparison = entry.comparison?.mergeBase == null ? null : entry.comparison;
    // a new draft's folder at a version of the base is merged by ancestry too, so only content or a combining merge counts
    const combined = comparison?.merged?.by === 'content' || combinedInLayout(layout, entry.path);
    const status = statuses.get(entry.path);
    return {
      path: entry.path,
      title,
      current: entry.path === root,
      openable: !entry.prunable && entry.path !== root,
      changes: changesText(entry.uncommitted, words),
      versions: !combined && comparison?.ahead > 0 ? fill(words.drafts.versions, { count: comparison.ahead }) : null,
      activity: entry.lastActivity === null ? null : formatDate(entry.lastActivity, nowMs, { locale, timeZone }),
      combined,
      missing: entry.prunable,
      status: status === undefined ? null : { state: status.state, text: statusSentence(status.state, title, words) },
    };
  });
  return { label: rows.find((row) => row.current)?.title ?? folderName(root), rows };
}

function changesText(count, words) {
  if (count === null) return words.drafts.unknown;
  return count === 0 ? words.uncommitted.none : fill(words.uncommitted.count, { count });
}

function combinedInLayout(layout, path) {
  const id = layout?.folders.get(path);
  return id !== undefined && (layout.tracks.find((track) => track.id === id)?.combinedBy ?? null) !== null;
}
