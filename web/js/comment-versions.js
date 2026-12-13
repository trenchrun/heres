/** Decisions for comments on newer versions: a comment's version and what's shown's, and which comments from older versions show on it. */

import { shortHash } from './format.js';
import { notesOn } from './notes.js';
import { stepOrder } from './review.js';
import { WORDS, fill } from './words.js';

/** @typedef {{ commit: string } | { workingTree: true, head: string | null }} Version */

/** A comment's version: its commit, a range's head, or the working tree on top of its `head`. */
export function commentVersion(comment) {
  return comment.uncommitted === true ? { workingTree: true, head: comment.head ?? null } : { commit: comment.commit };
}

/** What's shown as a version: a commit with its first parent, a range's head, or the working tree on top of HEAD; null for anything else. */
export function placeVersion(shown, head) {
  switch (shown?.kind) {
    case 'commit':
      return shown.parent === shown.firstParent ? { commit: shown.hash } : null;
    case 'uncommitted':
      return { workingTree: true, head };
    case 'range':
      return shown.head === null ? { workingTree: true, head } : { commit: shown.head };
    default:
      return null;
  }
}

/** The comments on other places that show on what's shown, in step order: with a quote or an element, of a version the loaded history makes older. */
export function olderComments(comments, shown, { head, parentsOf }) {
  const version = placeVersion(shown, head);
  if (version === null) return [];
  const own = new Set(notesOn(comments, shown));
  const candidates = comments.filter((comment) => !own.has(comment) && (comment.quote != null || comment.element != null));
  if (candidates.length === 0) return [];
  // a commit is older than the working tree when it's HEAD or HEAD's ancestor, and older than a commit when it's a proper ancestor
  const tip = version.workingTree ? version.head : version.commit;
  const ancestors = tip === null ? new Set() : ancestorsOf(tip, parentsOf);
  if (version.workingTree && tip !== null) ancestors.add(tip);
  const older = candidates.filter((comment) => {
    const own = commentVersion(comment);
    if (!own.workingTree) return ancestors.has(own.commit);
    return !version.workingTree && own.head !== null && ancestors.has(own.head);
  });
  const byKey = new Map(older.map((comment) => [comment.key, comment]));
  return stepOrder({ comments: older }).map((key) => byKey.get(key));
}

/** The line naming the version an older comment's card came from: its short hash, or its subject in plain words, or the uncommitted changes. */
export function fromText(comment, subjectOf, words) {
  if (comment.uncommitted === true) return words.review.fromUncommitted;
  const version = words === WORDS.plainWords ? (subjectOf(comment.commit) ?? shortHash(comment.commit)) : shortHash(comment.commit);
  return fill(words.review.fromVersion, { version });
}

// the proper ancestors of a commit, as far as `parentsOf` knows them; an unloaded commit ends its branch of the walk
function ancestorsOf(commit, parentsOf) {
  const found = new Set();
  const pending = [...(parentsOf(commit) ?? [])];
  while (pending.length > 0) {
    const next = pending.pop();
    if (found.has(next)) continue;
    found.add(next);
    pending.push(...(parentsOf(next) ?? []));
  }
  return found;
}
