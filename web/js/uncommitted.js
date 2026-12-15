/** Decisions for the uncommitted changes mode: when Follow HEAD turns it on, the details summary and the toolbar toggle's state. */

import { formatDate, shortHash } from './format.js';
import { fill } from './words.js';

/** Whether the mode turns on after a load: Follow HEAD on, the mode off, changes going from none to some, and HEAD (or nothing, without commits) selected. */
export function followUncommitted({ enabled, mode, previousCount, count, selected, head }) {
  // no previous count means the window's first load, which keeps the log's own selection
  if (!enabled || mode || previousCount !== 0 || count === 0) return false;
  return selected === head;
}

/** The details pane's text: what the changes are compared with, HEAD on its branch or the version Heres `kept`, and their counts. */
export function uncommittedSummary({ head, branch, changes, kept = null, now = Date.now(), timeZone }, words) {
  const texts = words.uncommitted;
  let base = texts.noCommits;
  if (kept !== null) base = fill(texts.onVersion, { version: shortHash(kept.hash), date: formatDate(kept.time, now, { timeZone }) });
  else if (head !== null) base = fill(branch === null ? texts.detached : texts.onBranch, { version: shortHash(head), branch });
  if (changes.length === 0) return { base, counts: texts.none };
  const untracked = changes.filter((change) => change.untracked).length;
  const conflicted = changes.filter((change) => change.conflicted).length;
  const parts = [
    `${changes.length} ${changes.length === 1 ? 'changed file' : 'changed files'}`,
    untracked > 0 ? fill(texts.untracked, { count: untracked }) : null,
    conflicted > 0 ? `${conflicted} conflicted` : null,
  ];
  return { base, counts: parts.filter(Boolean).join(' · ') };
}

/** The toolbar toggle's badge, tooltip and warning for the latest load, or for its error. */
export function toggleState({ changes, error }, words) {
  if (error) return { badge: '', title: error.message, warning: true };
  if (changes === null) return { badge: '', title: words.uncommitted.changes, warning: false };
  if (changes.length === 0) return { badge: '', title: words.uncommitted.none, warning: false };
  return { badge: String(changes.length), title: fill(words.uncommitted.count, { count: changes.length }), warning: false };
}
