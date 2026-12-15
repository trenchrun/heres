/** What Get back and Save a copy apply to on the page: a version's label, a zip's default name, the card's and files' actions and the actions' notices. */

import { formatDate, shortHash } from './format.js';
import { isActive } from './tools.js';
import { fill } from './words.js';

const SUBJECT_LIMIT = 100;
const NAME_BYTES = 255;
const ARCHIVE_HASH = 7;
const FALLBACK_NAME = 'version';
const encoder = new TextEncoder();
// the modes each action takes a file of: regular and executable files, and symbolic links for Get back; never a submodule
const FILE_MODES = { getBack: new Set(['100644', '100755', '120000']), saveCopy: new Set(['100644', '100755']) };

/** The sheet's name for a commit: its subject and short hash in git terms, its summary and date in plain words. */
export function versionLabel({ hash, subject, time }, now, words) {
  const characters = [...(subject || words.log.noMessage)];
  const cut = characters.length > SUBJECT_LIMIT ? `${characters.slice(0, SUBJECT_LIMIT).join('')}…` : characters.join('');
  return fill(words.versionActions.label, { version: shortHash(hash), subject: cut, date: formatDate(time, now) });
}

/** A zip's default name: `<folder>-<first 7 of hash>.zip`, the folder's name made one path component within 255 UTF-8 bytes. */
export function archiveName(folderName, hash) {
  const suffix = `-${hash.slice(0, ARCHIVE_HASH)}.zip`;
  const cleaned = folderName.replace(/[/:\0]/g, '-').trim().replace(/^\.+/, '').trim();
  let kept = '';
  let size = encoder.encode(suffix).length;
  for (const { segment } of new Intl.Segmenter().segment(cleaned)) {
    size += encoder.encode(segment).length;
    if (size > NAME_BYTES) break;
    kept += segment;
  }
  return `${kept.trimEnd() || FALLBACK_NAME}${suffix}`;
}

/** The card's buttons: each shown while its tool is active and the card shows a commit, disabled with the gate's reason while it's blocked. */
export function cardActions(tools, { kind }, gate) {
  const button = (name) => (kind === 'commit' && isActive(tools, name) ? { enabled: gate[name].enabled, reason: gate[name].reason } : null);
  return { getBack: button('getBack'), saveCopy: button('saveCopy') };
}

/** A changed file's actions on a commit compared with `parent`, null elsewhere: each with the commit and path to take it from, or null where not offered. */
export function fileActions(change, { place, parent }, tools, gate) {
  if (place?.kind !== 'commit') return null;
  const offered = (name) => offers(change, name, tools);
  const action = { source: change.status === 'D' ? parent : place.hash, path: change.path };
  return {
    getBack: offered('getBack') ? { ...action, enabled: gate.getBack.enabled, reason: gate.getBack.reason } : null,
    saveCopy: offered('saveCopy') ? { ...action, name: change.path.split('/').at(-1), enabled: gate.saveCopy.enabled, reason: gate.saveCopy.reason } : null,
  };
}

/** Whether a changed file on a commit offers either action: one whose tool is active and takes the mode of the file's side. */
export function offersFileActions(change, tools) {
  return offers(change, 'getBack', tools) || offers(change, 'saveCopy', tools);
}

/** Get back's notice from its reply, naming `file` when it got one back: text and the Undo action, with any `before`, or null; null when cancelled. */
export function getBackNotice(reply, label, words, file = null) {
  if (!reply.gotBack) return null;
  const texts = words.versionActions;
  if (reply.undo === null) return { text: fill(file === null ? texts.alreadyAs : texts.alreadyAsFile, { label, file }), failure: false, action: null };
  const kept = Object.hasOwn(reply, 'before');
  const [clean, stashed] = file === null ? [texts.gotBack, texts.gotBackStashed] : [texts.gotBackFile, texts.gotBackFileStashed];
  let text = fill(clean, { label, file });
  if (kept) text = fill(file === null ? texts.gotBackKept : texts.gotBackFileKept, { label, file });
  else if (reply.stash !== null) text = fill(stashed, { label, file, stash: reply.stash });
  return { text, failure: false, action: { title: texts.undo, undo: reply.undo, ...(kept && { before: reply.before }) } };
}

/** Undo's notice from its reply or its error: text and whether it reports a failure; `before` names the version keeping the earlier files. */
export function undoNotice({ reply = null, error = null }, words, { before = null, now = 0 } = {}) {
  const texts = words.versionActions;
  const earlier = before === null ? '' : ` ${fill(texts.earlierVersion, { date: formatDate(before, now) })}`;
  if (error !== null) return { text: error + earlier, failure: true };
  if (before !== null) return { text: texts.undoneVersion, failure: false };
  const { stash } = reply;
  if (stash === null) return { text: texts.undone, failure: false };
  if (stash.restored) return { text: texts.undoneRestored, failure: false };
  return { text: fill(texts.undoneKept, { name: stash.name, message: stash.message }), failure: true };
}

/** Save a copy's notice from its reply: text and the Show in Finder action; null when cancelled. */
export function saveNotice(reply, words) {
  if (reply.saved === null) return null;
  const texts = words.versionActions;
  return { text: fill(texts.saved, { name: reply.name }), failure: false, action: { title: texts.reveal, saved: reply.saved } };
}

// a deleted file is taken from the parent, so its mode there decides
function offers(change, name, tools) {
  return isActive(tools, name) && FILE_MODES[name].has(change.status === 'D' ? change.oldMode : change.newMode);
}
