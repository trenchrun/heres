/** Names drafts, a branch or a detached folder, in the window's words. */

import { folderName } from './labels.js';
import { WORDS, fill } from './words.js';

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

/** Where a folder is, for a sentence: the main worktree's folder name, else `draftName` of its draft. */
export function folderPlace({ path, branch, main }, words) {
  return main ? folderName(path) : draftName({ branch, folder: folderName(path) }, words);
}
