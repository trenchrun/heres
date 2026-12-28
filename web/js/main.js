import { parseActivity, parseAgentStatus, plainStatus, toolbarStatus, trackStatuses, worktreeStatuses } from './agent-status.js';
import { ignoredPatternsNotice, logAgents, parseAgentPatterns } from './agents.js';
import { branchRows, labelRow, newBranchStart, switchNotice } from './branches.js';
import { createBranchesView } from './branches-view.js';
import { createBridge, latest } from './bridge.js';
import { reportedKey, sectionKey } from './changes-scroll.js';
import { createChangesScroll } from './changes-scroll-view.js';
import { changesSummary } from './changes-summary.js';
import { afterFailure, deliveries, destinations, sendLabel, sendNotice, sessionOf, versionsToRead, withDelivery } from './cloud-sessions.js';
import { cleanupButton, cleanupItems, cleanupRequest, cleanupResults, toggleItem } from './cleanup.js';
import { fromText, olderComments } from './comment-versions.js';
import { createCleanupView } from './cleanup-view.js';
import { createDetailsView } from './details-view.js';
import { addsWholeFile, blobIds, classify, uncommittedBlobIds } from './diff-model.js';
import { findPatch, parsePatch } from './diff-parse.js';
import { selectedLines, targetPositions } from './diff-selection.js';
import { createDiffView } from './diff-view.js';
import { chooserState, fileKind, offersQuickLook, offersView, viewTool } from './file-kinds.js';
import { checkedDrafts, draftTips, onlineMain, placeText, reachedFrom, versionPlace } from './draft-status.js';
import { draftRows, folderPlace } from './drafts.js';
import { createDraftsView } from './drafts-view.js';
import { findChange } from './file-tree.js';
import { createFilesView } from './files-view.js';
import { filterCommits, scopeOptions } from './filter.js';
import { shortHash } from './format.js';
import { layoutGraph } from './graph.js';
import { compareState, contentOf, imageLayout, imageSides, parseContent, resolveImage } from './image-compare.js';
import { changesOf, detachedHeads, folderName, refLabels, worktreeMarks, worktreeOptions } from './labels.js';
import { createLogView } from './log-view.js';
import { commitMenu, detailsMenu, diffMenu, fileActionsMenu, fileMenu, joinMenus, narrowReport, refMenu, unsavedMenu, worktreeMenu } from './menus.js';
import { followTarget, navigationStep } from './navigate.js';
import { isShowing, keepsRange, notesByPane, notesOn, reportedNote } from './notes.js';
import { createNewBranchView } from './new-branch-view.js';
import { createImageViewer, createNotesBar } from './notes-view.js';
import { createOfferBar } from './offer-view.js';
import { overviewRows } from './overview.js';
import { createPanes } from './panes.js';
import { changeDraft, selectionFields } from './prose-comments.js';
import { proseDiff } from './prose-diff.js';
import {
  parseAheadBehind,
  parseBlobs,
  parseChanges,
  parseCommit,
  parseLog,
  parseOriginHead,
  parseRefs,
  parseRemotes,
  parseTracks,
  parseUncommitted,
  parseUpstreams,
  parseUserEmail,
  parseWorking,
  parseWorktrees,
  statusCount,
} from './parse.js';
import { addedPicture, editorDiscards, markBox, needsOutline, withMark, withOutline } from './pictures.js';
import { pictureRunner } from './picture-run.js';
import { createDropOverlay, createPictureMarker, pictureAlt } from './pictures-view.js';
import { rangeSummary, rangeToggle } from './range.js';
import {
  addDraft,
  addRefusal,
  applyReplies,
  commentFromSelection,
  commentLabel,
  commentsByPane,
  countsText,
  deleteDraft,
  editRefusal,
  locateComment,
  numberDrafts,
  placeFields,
  repliesNotice,
  reviewCounts,
  reviewParams,
  screenshotPaths,
  sendRefusal,
  stepOrder,
  unsentCount,
  updateDraft,
} from './review.js';
import { CHECK_COMMENTS, messageComments, reviewMessage } from './review-message.js';
import { commentNode, createReviewBar } from './review-view.js';
import { newReplies, parseCommitReplies, repliesParams } from './reply-lines.js';
import {
  affectedPages,
  detectRoot,
  entriesPaths,
  firstNames,
  folderMenu,
  isPicture,
  offersPreview,
  pageAddress,
  parseEntries,
  parseMentions,
  previewLayout,
  previewSides,
  previewWidth,
  scrollLine,
  secondNames,
  startAddress,
} from './site-preview.js';
import {
  commentMark,
  commentsOnSide,
  isOnLivePlace,
  keepEditor,
  marginOrder,
  offersPin,
  pageCommentFields,
  pageSource,
  pinsParams,
  reportedSelection,
  sidePage,
} from './site-comments.js';
import {
  NO_PAGE,
  choicePrefs,
  isLive,
  lookupDelay,
  packagePath,
  pageAfter,
  parsePackage,
  parseServers,
  pickServer,
  projectFolder,
  reloadsPage,
  siteChoice,
  siteSource,
  siteState,
} from './site-source.js';
import { parseFiles, parsePictures, pictureAt, pictureSides, picturedPages, viewedPages, wantedPages } from './site-pictures.js';
import { pageFolders, routeAddresses, routePages } from './site-routes.js';
import { currentRefusals, offersServers, rowKey, serverRows } from './server-rows.js';
import { createSiteView } from './site-view.js';
import { actionStates, autoFetchNotice, fetchNotice, getLatestNotice, pullBlocker, pullNotice, pullsAfterFetch, trackingState } from './sync.js';
import { createSyncView } from './sync-view.js';
import { notebookDiff } from './notebook-diff.js';
import { settingsDiff } from './settings-diff.js';
import { cellFields, sheetFields, tableChangeDraft } from './table-comments.js';
import { settingDraft, unitFields, unitSelectionFields } from './unit-comments.js';
import { csvDiff, workbookDiff } from './table-diff.js';
import { readDocx, wordDiff } from './docx.js';
import { readPptx } from './pptx.js';
import { slidesDiff } from './slides-diff.js';
import { pdfDiff, readPdf } from './pdf-diff.js';
import { previewView, readPreview } from './quick-look.js';
import { OfficeError, pictureUrl } from './ooxml.js';
import { compareWith, parseKeptState, parseVersions, unsavedBase, versionEntries } from './kept-versions.js';
import { layoutTimeline, mainBranch } from './timeline.js';
import { createTimelineView } from './timeline-view.js';
import {
  TOOL_NAMES, activeItems, commandTools, folderRefusal, hiddenInFolder, isActive, keyTool, offerText, parseModeReply, shownControls, targetTool, windowTools,
} from './tools.js';
import { followUncommitted, toggleState, uncommittedSummary } from './uncommitted.js';
import { archiveName, cardActions, fileActions, getBackNotice, offersFileActions, saveNotice, undoNotice, versionLabel } from './version-actions.js';
import { detailsGroups, imageKey, imageURL, keptNotes, markLabel, parseMarks, parseSets } from './version-notes.js';
import { fill, vocabulary } from './words.js';
import { readWorkbook, WorkbookError } from './workbook.js';
import { createWorktreesView } from './worktrees-view.js';

const SHARE_DELAY = 300;
// the largest whole-file patches, in characters, that a document's view or Shown text, the Table view or the Translations view, the Settings
// view and the Notebook view render
const MAX_PROSE_SIZE = 1024 * 1024;
const MAX_TABLE_SIZE = 4 * 1024 * 1024;
const MAX_SETTINGS_SIZE = 1024 * 1024;
const MAX_NOTEBOOK_SIZE = 10 * 1024 * 1024;
const LINES = { kind: 'lines' };
const SOUND = { kind: 'lines', quickLook: 'sound' };
// the kinds shown as documents, by their whole-file patches like code, translations, tables, settings and notebooks, and as images, by their
// sides' content like workbooks
const DOCUMENTS = new Set(['markdown', 'text']);
const WHOLE_FILE = new Set([...DOCUMENTS, 'code', 'translations', 'table', 'settings', 'notebook']);
const IMAGES = new Set(['image', 'svg']);
// the diff states whose files the Preview view shows
const PREVIEWED_STATES = new Set(['binary', 'text', 'large']);
// the file views whose selected text comments on one of their units, as `unit-comments.js` decides
const UNIT_VIEWS = new Set(['settings', 'notebook', 'slides', 'pdf']);
// the view a section's height is estimated by, for a kind shown by its view; prose for the others
const SECTION_VIEWS = {
  image: 'image',
  svg: 'image',
  table: 'table',
  spreadsheet: 'table',
  settings: 'settings',
  notebook: 'notebook',
  word: 'document',
  slides: 'document',
  pdf: 'document',
};
// each Office view's reader and its view from the two sides read, null for a side the file lacks
const OFFICE_VIEWS = {
  word: { read: readDocx, view: (old, updated) => ({ kind: 'word', ...wordDiff(old, updated) }) },
  slides: { read: readPptx, view: (old, updated) => ({ kind: 'slides', slides: slidesDiff(old, updated) }) },
};
const STATUS_INTERVAL = 60_000;
// the log reply of a folder's history, which holds no commits
const NO_LOG = { log: '', limit: 0 };
const NO_SELECTION = { commit: null, parent: null, file: null, lines: [], truncated: false, uncommitted: false, range: false, note: null };
const SENT_NOTICE = 'Selection sent to your agent.';
const NO_RANGE_CHANGES = 'No changes in this range';
const NO_NOTES = 'There are no notes from your agent.';
const NO_COMMENTS = 'There are no comments in your review.';
const NO_ROWS = { positions: [], column: null };
// the tools before the mode is read: none is active
const NO_TOOLS = { mode: 'engineering', own: false, choices: {}, on: new Set(), error: null, messageInstructions: null };
// the most bytes of a picture's file, 20 MiB as in the app, and the app's refusals of a picture whose messages show as they are
const MAX_PICTURE_BYTES = 20 * 1024 * 1024;
const PICTURE_REFUSALS = new Set(['pictureUnreadable', 'pictureTooLarge', 'pictureFailed']);
// the words' keys of the footer's action and its notice, by what a message's attachments are
const ATTACHMENT_WORDS = {
  screenshots: { action: 'copyScreenshots', copied: 'screenshotsCopied' },
  pictures: { action: 'copyPictures', copied: 'picturesCopied' },
  images: { action: 'copyImages', copied: 'imagesCopied' },
};
// the actions whose end shows a notice about what they fetched or pulled
const SYNC_ACTIONS = new Set(['fetch', 'pull', 'getLatest']);
// the panes whose labels take the window's words, by their words' keys
const PANE_LABELS = { log: '#log', details: '#details', diff: '#diff', changes: '#changes' };
// what arrived, as offers name it, for the switch a target needs
const TARGET_ARRIVALS = { notes: 'notes', ranges: 'range', uncommitted: 'uncommitted', unsaved: 'uncommitted' };
// the prefixes of an unsaved card's key and of an expanded combined draft's track id
const UNSAVED = 'unsaved:';
const COMBINED = 'combined:';
// the most places whose site reads are kept
const SITE_CACHE_SIZE = 50;
const NO_PACKAGE = { built: false, framework: null };
const SITE_SIDES = ['before', 'after'];
const NO_LOADS = { before: null, after: null };
const NO_PINS = new Map();
// how long after a reload for a change the server is looked up again, in case the change restarted it
const RESTART_MS = 3000;
// a page comment's screenshot target, which the app clamps to the side's visible area
const WHOLE_VIEW = { x: 0, y: 0, width: 100_000, height: 100_000 };
const bridge = createBridge(window.location);
const worktreeButton = document.querySelector('#worktree');
const worktreeLabel = worktreeButton.querySelector('.worktree-label');
const draftsButton = document.querySelector('#drafts-button');
const agentStatus = document.querySelector('#agent-status');
const agentSentence = document.querySelector('#plain-status');
const scopeSelect = document.querySelector('#scope');
const followHead = document.querySelector('#follow-head');
const followHeadLabel = document.querySelector('.follow-head-label');
const followHeadToggle = followHead.closest('.toggle');
const logPane = document.querySelector('#log');
const timelinePane = document.querySelector('#timeline');
const uncommittedToggle = document.querySelector('#uncommitted');
const uncommittedLabel = uncommittedToggle.querySelector('.uncommitted-label');
const uncommittedBadge = uncommittedToggle.querySelector('.uncommitted-badge');
const uncommittedWarning = uncommittedToggle.querySelector('.uncommitted-warning');
const rangeControl = document.querySelector('#range');
const rangeButton = document.querySelector('#range-toggle');
const rangeLabel = rangeButton.querySelector('.range-label');
const rangeBadge = rangeButton.querySelector('.range-badge');
const rangeClose = document.querySelector('#range-close');
const agentsToggle = document.querySelector('#agents');
const websiteToggle = document.querySelector('#website');
const search = document.querySelector('#search');
const notice = document.querySelector('#notice');
const noticeAction = document.querySelector('#notice-action');
const cleanupOpen = document.querySelector('#cleanup-open');
const panesRoot = document.querySelector('.panes');
const detailsPane = document.querySelector('#details');
const filesPane = document.querySelector('#files');
const panes = createPanes(panesRoot, { onChange: saveSplits });
const commentActions = {
  onSelect: pickComment,
  onEdit: editComment,
  onDelete: deleteComment,
  onOpenPicture: openPicture,
  onInput: editorInput,
  onSave: saveComment,
  onCancel: closeEditor,
  onAddPicture: choosePicture,
  onMarkPicture: markPicture,
  onRemovePicture: () => changeEditor({ picture: null, focused: true }),
  onPastePicture: pastePicture,
  pictureURL: (source) => state.pictureURLs.get(source) ?? null,
};
const imageViewer = createImageViewer(document.body);
const pictureMarker = createPictureMarker(document.body);
const dropOverlay = createDropOverlay(document.body);
const keptImages = { load: loadKeptImage, open: (url, alt) => imageViewer.open(url, alt) };
const details = createDetailsView(detailsPane, {
  onSelectParent: selectParent,
  onCopy: (text) => bridge.request('copyText', { text }),
  onSelectNote: pickNote,
  onContextMenu: showDetailsMenu,
  commentActions,
  onGetBack: () => getBack(state.details.hash),
  onSaveCopy: () => saveCopy(state.details.hash),
  keptImages,
});
const diff = createDiffView(document.querySelector('#diff'), {
  onLayoutChange: (value) => {
    scroll.setLayout(value);
    saveLayout(value);
  },
  onImageLayoutChange: (value) => {
    scroll.setImageLayout(value);
    saveImageLayout(value);
  },
  onChooseView: chooseView,
  previewOffer: offersPreview,
  onPreview: previewChange,
  onQuickLook: openQuickLook,
  fileActionsOffer: (change) => offersFileActions(change, state.tools),
  onFileActions: (point) => showFileActions(state.fileLoad?.change ?? null, point),
  onSelectLines: selectLines,
  onSelectNote: pickNote,
  onAddComment: addComment,
  onPickComment: pickComment,
  onCommentUnit: commentOnUnit,
  onChangeAction: addChangeDraft,
  onContextMenu: showDiffMenu,
  commentActions,
  keptImages,
});
const scroll = createChangesScroll(document.querySelector('#changes'), {
  loadSection,
  sectionView,
  chooser: (change, result) => chooserState(change, result, state.tools, state.words),
  quickLookOffer: (change, result) => offersQuickLook(change, result, state.tools),
  onChooseView: chooseView,
  previewOffer: offersPreview,
  onPreview: previewChange,
  onQuickLook: openQuickLook,
  fileActionsOffer: (change) => offersFileActions(change, state.tools),
  onFileActions: (key, point) => showFileActions((shownChanges() ?? []).find((change) => sectionKey(change) === key) ?? null, point),
  onLayoutChange: (value) => {
    diff.setLayout(value);
    saveLayout(value);
  },
  onImageLayoutChange: (value) => {
    diff.setImageLayout(value);
    saveImageLayout(value);
  },
  onSelectNote: pickNote,
  onActivate: (key) => reportSection({ type: 'click', key }),
  onSelectLines: (key) => {
    if (key === state.reported.key) reportSection({ type: 'select', key });
  },
  onAddComment: (key) => {
    reportSection({ type: 'comment', key });
    addComment();
  },
  onPickComment: pickComment,
  onCommentUnit: (key, unit, shown) => {
    reportSection({ type: 'comment', key });
    commentOnUnit(unit, shown);
  },
  onChangeAction: (key, action, shown) => {
    reportSection({ type: 'comment', key });
    addChangeDraft(action, shown);
  },
  onContextMenu: showSectionMenu,
  commentActions,
  keptImages,
});
const notesBar = createNotesBar(document.querySelector('#notes'), {
  onStep: stepNote,
  onShowCurrent: () => goToNote(state.notes.current),
  onClose: closeNotes,
});
const reviewBar = createReviewBar(document.querySelector('#review'), {
  onStep: stepComment,
  onShowCurrent: () => goToComment(state.currentComment),
  onSend: sendReview,
  onCopy: copyMessage,
  onClose: closeReview,
  onDiscard: endReview,
  onKeep: () => {
    state.confirmingClose = false;
    showReviewBar();
  },
});
const site = createSiteView(document.querySelector('#site'), {
  onFrames: sendFrames,
  onAddress: loadSiteAddress,
  onCommand: sendPreviewCommand,
  onWidth: (width) => {
    state.site.width = width;
    showSite();
    saveSitePrefs({ global: { previewWidth: width } }, 'widthNotSaved');
  },
  onLayout: (layout) => {
    state.site.layout = layout;
    showSite();
    saveSitePrefs({ global: { previewLayout: layout } }, 'layoutNotSaved');
  },
  onShownSide: (side) => {
    state.site.shownSide = side;
    showSite();
  },
  onPin: () => setPinMode(!state.site.pinMode),
  onComment: commentOnSite,
  onFolder: chooseSiteFolder,
  onStartServer: (server) => changeServer(server, 'startServer', server.launch),
  onStopServer: (id) => changeServer(state.site.lookup.servers.find(({ run }) => run?.id === id), 'stopServer', { id }),
  onCopy: (text) => bridge.request('copyText', { text }),
  onShowNow: showSiteNow,
  onClose: closeSite,
});
const offerBar = createOfferBar(document.querySelector('#offer'), { onTurnOn: turnOnOffered, onDismiss: dismissOffer });
const files = createFilesView(document.querySelector('#files'), {
  onSelectFile: (change, parent) => {
    if (!active('whatChanged')) selectFile(change, parent);
  },
  onSelectParent: (index) => loadChanges(state.selected, index),
  onContextMenu: showFileMenu,
});
const log = createLogView(logPane, {
  onSelect: selectCommit,
  onChoose: chooseCommit,
  onContextMenu: showLogMenu,
  onColumnsChange: saveColumns,
});
const timeline = createTimelineView(timelinePane, {
  onSelect: selectCard,
  onChoose: chooseCard,
  onExpand: expandCombined,
  onContextMenu: showTimelineMenu,
  onOpenFolder: (path) => showWorktree({ path }, 'showWorktree'),
});
const overview = createWorktreesView(document.querySelector('#worktrees'), worktreeButton, {
  onOpen: loadOverview,
  onSwitch: (path) => showWorktree({ path }, 'showWorktree'),
  onReview: (path) => showWorktree({ path, open: 'work' }, 'openWork'),
  onRemove: ({ path, head, agent }) => removeWorktree({ path, head, agentSession: agent !== null }),
  onCopy: (text) => bridge.request('copyText', { text }),
  onRetry: () => loadOverview(),
  onContextMenu: showOverviewMenu,
});
const drafts = createDraftsView(document.querySelector('#drafts'), draftsButton, {
  onOpen: loadOverview,
  onPick: (path) => showWorktree({ path }, 'showWorktree'),
  onRetry: () => loadOverview(),
});
const branches = createBranchesView(document.querySelector('#branch'), document.querySelector('#branches'), {
  onOpen: openBranches,
  onPick: pickBranch,
  onNewBranch: () => openNewBranch(state.refs.head.hash),
});
const newBranch = createNewBranchView(document.querySelector('#new-branch'), { onCreate: createBranch });
const sync = createSyncView(document.querySelector('#sync'), document.querySelector('#sync-error'), {
  onFetch: () => runAction('fetch'),
  onPull: () => runAction('pull'),
  onGetLatest: () => runAction('getLatest'),
  onDismissError: () => {
    state.actionError = null;
    showSync();
  },
});
const cleanup = createCleanupView(document.querySelector('#cleanup'), {
  onToggle: toggleCleanup,
  onCleanUp: runCleanup,
  onRetry: loadCleanup,
  onClose: () => {
    state.cleanup = null;
  },
});

const state = {
  ready: false,
  // the window's mode's tools, from the mode reply, and the view a tool turned off left, shown again once it's back on
  tools: NO_TOOLS,
  hiddenView: null,
  // the texts in the window's words, from its tools
  words: vocabulary(NO_TOOLS),
  modeNotice: '',
  // the offer of a tool that's off: what arrived, the tool, the bar's phase and failure, and what shows once the tool is on
  offer: null,
  // the repo's top level, which tells the window's own worktree from the others, and its history: git, or heres for a folder's history
  root: null,
  history: 'git',
  scope: 'all',
  raw: null,
  commits: [],
  // each commit's agents, in the log's order, and whether the Agents toggle keeps only agent commits
  agents: [],
  agentsOnly: false,
  // the notice naming the ignored heres.agent values, shown after the load that read them
  patternsNotice: '',
  truncated: false,
  limit: null,
  byHash: new Map(),
  // each loaded commit's index in the log's order, and the history load's worktree marks
  positions: new Map(),
  marks: null,
  // the timeline's expanded combined drafts, by their merges' hashes, the commit it pins at the top or expands a combined draft for,
  // and its last layout
  expanded: new Set(),
  timelineTarget: null,
  timeline: null,
  // while Online drafts or Draft status is on: the main branches, the check the loaded drafts need and what the last one tells; the last
  // check, the one running and the one whose failure showed, by their params; and whether the main branch's version holds a website
  draftFacts: null,
  draftCheck: null,
  checking: null,
  checkFailed: null,
  checkNotice: null,
  website: { hash: null, found: null },
  // whether the repository keeps Heres' versions, from the keptVersions reply, and the versions the timeline shows, newest first
  kept: null,
  versions: [],
  // the notices of a recording failure and of the versions' failed read, while they show
  keptNotice: null,
  versionsNotice: null,
  head: null,
  refs: null,
  upstreams: null,
  remotes: [],
  counts: null,
  countsKey: null,
  countsFailure: null,
  // every branch's ahead/behind counts while the branch switcher is open, null until they load, and why they failed
  tracks: null,
  tracksError: null,
  // the refs reply's worktree list, and the overview the popover shows
  worktrees: [],
  overview: null,
  // the overview of the history load that gives the other worktrees' changes marks, the marks the log shows, and why the overview failed
  changesOverview: null,
  changesKey: null,
  changesFailure: null,
  running: null,
  downloading: null,
  finished: null,
  actionError: null,
  noticeRun: null,
  // whether the page has asked if it fetches on open, which it does once, after its first load that read the refs
  autoFetchTaken: false,
  // what the open Clean Up overlay shows: its phase and that phase's content; null while it is closed
  cleanup: null,
  // the listed worktrees' agent sessions (null when unread) and the read's failure, and the branch selector's options
  sessions: null,
  statusFailure: null,
  // the shown folder's last change in seconds (null when none, unread or not asked for), its read's failure, and whether the toolbar says it
  activity: null,
  activityFailure: null,
  activityShown: false,
  options: [],
  selected: null,
  details: null,
  // the selected commit's changes against the compared parent, null while they load, and why they failed to
  changes: null,
  changesError: null,
  target: null,
  uncommittedTarget: null,
  lineTarget: null,
  // the change, patch, classification and view the diff pane shows, null while it loads
  diffShown: null,
  // while What changed is chosen, the one scroll's reported section's key, null for none, and the place it was reported in
  reported: { place: null, key: null },
  // the change selectFile loads, what it's compared with and its kind while its view's switch is on, null for none
  fileLoad: null,
  // the shown Markdown file's images by version and path, and the file they belong to
  markdownImages: null,
  // what the panes show: the log's selected commit, the uncommitted changes, or the open range's combined changes
  view: 'commit',
  uncommitted: null,
  uncommittedError: null,
  listed: null,
  file: null,
  shown: null,
  range: null,
  loggedRange: null,
  rangeTarget: null,
  rangeLoad: null,
  rangeError: null,
  report: { ...NO_SELECTION },
  shared: null,
  shareFailure: null,
  // the agent's note set, its notes numbered from 1, and the note whose card waits to be revealed once it shows
  notes: null,
  noteReveal: null,
  // the notes agents kept: the commits with sets and their counts (null before they load) and the notice of their failed load; the sets read,
  // by commit, with the versionNotes event's count when read, and the reads running; each image's data URL promise by imageKey
  noteMarks: null,
  marksNotice: null,
  keptEvents: 0,
  keptSets: new Map(),
  keptReads: new Map(),
  imageURLs: new Map(),
  // the user's review, its current comment's key, the open editor, and the comment whose card waits to be revealed once it shows
  review: null,
  currentComment: null,
  editor: null,
  confirmingClose: false,
  commentReveal: null,
  // the data URL of each unmarked picture the comments and the editor hold, by its path, and the notice that a marked one wasn't saved
  pictureURLs: new Map(),
  markFailure: null,
  // while Send Review or Copy as message runs, which each refuses while the other runs
  reviewBusy: false,
  // the cloud session of each version read for the drafts, or null, the read running and the notice that it failed; the versions a main branch
  // had in a load; and the destinations of the Send Review that runs
  cloudSessions: new Map(),
  sessionRead: null,
  sessionsFailure: null,
  finishedVersions: new Set(),
  sending: null,
  // the sessions that can't take comments, and whether the `claude` command was found, with the drafts' sessions when it was looked for
  refusedSessions: new Set(),
  claude: { found: false, sessions: new Set() },
  // the last setReview params tried, so each change reaches the app once
  reviewReported: JSON.stringify({ review: null, drafts: 0 }),
  reviewShareFailure: null,
  // the notice that the commits' replies couldn't be read
  commitRepliesFailure: null,
  // the Website view: whether it shows, the place and changes its reads are for and what they found, each side's address to load and its
  // latest known one, the working tree's generation, how many addresses were picked, the side One at a time shows, and the preferences it
  // keeps; a Preview's path or a stepped-to comment until the view opens at it, and a Preview's path while Website preview is turned on for it
  site: {
    open: false,
    request: null,
    pending: null,
    place: null,
    changesKey: null,
    read: null,
    addresses: { before: '/', after: '/' },
    current: { before: null, after: null },
    title: null,
    generation: 0,
    pick: 0,
    shownSide: 'after',
    width: 'desktop',
    layout: 'sideBySide',
    // the folder or server chosen for the repository; what the view shows, the source whose start page it opened, what each side of a server's
    // site loads and the server's origin; the last lookup of the servers, by its reply or its `error`, and the one running; After's page, and
    // its last reload for a change with the server's processes then, until a lookup due after it compares them
    choice: { kind: 'automatic' },
    shown: null,
    opened: null,
    loads: NO_LOADS,
    origin: null,
    lookup: null,
    finding: null,
    page: NO_PAGE,
    reloaded: null,
    // the servers' rows being started or stopped, and why the app refused others, by row; the runs last seen running
    serverBusy: new Set(),
    serverRefusals: new Map(),
    runsSeen: new Set(),
    lastPage: null,
    // the last addresses viewed in the live preview, as stored
    viewed: [],
    // each side's served file, latest selection, pins found and last pins sent; how many selections came, pin mode, whether a comment is
    // being made, the comment whose pin waits to be revealed, and the margin last drawn
    files: { before: null, after: null },
    selections: { before: null, after: null },
    pins: { before: new Map(), after: new Map() },
    pinsSent: { before: null, after: null },
    marked: 0,
    pinMode: false,
    commenting: false,
    reveal: null,
    margin: null,
  },
  // the pictures kept of each version read, the versions being read for the view, and why each page's failed in this window, by version and
  // address; the site's choice the running plan was made for, and why the last check stopped early
  pictures: { kept: new Map(), reading: new Set(), failed: new Map(), choice: null, problem: null },
};
// each place's site read at a commit, by place and choice; the working tree's are read each time
const siteCache = new Map();
let siteReads = 0;
// the site and changes of the last version whose pictures were planned
let picturedSite = null;
// the pending lookup of the servers and its delay
let serverTimer = null;
let serverDelay = null;
let shareTimer;
let statusTimer = null;
let fileLoads = 0;

// an open range's log lists its commits in place of the branch scope's; All branches adds the other worktrees' detached HEADs
// `full` is the open popover's pending worktrees reply, which then serves the changes marks too
// the timeline loads All branches, and keeps the branch selector's scope for the lane graph
const fetchHistory = latest(async (scope, range, full, timelineShown, versionsShown) => {
  const refs = await bridge.request('refs');
  const options = scopeOptions(parseRefs(refs).refs, state.words);
  const available = !timelineShown && options.some((option) => option.value === scope) ? scope : 'all';
  const worktrees = parseWorktrees(refs);
  const marks = worktreeMarks(worktrees, state.root);
  const heads = detachedHeads(marks);
  let params = { scope: available };
  if (range !== null) params = { scope: 'range', base: range.base, head: range.head ?? undefined };
  else if (available === 'all' && heads.length > 0) params = { scope: 'all', heads };
  const versions = versionsShown ? bridge.request('versions').catch((error) => ({ error })) : null;
  // a folder's history has no commits: its HEAD is its newest version, which the versions hold
  const log = state.history === 'heres' ? NO_LOG : bridge.request('log', params);
  const [logged, changes, kept] = await Promise.all([log, otherChanges(worktrees, full), versions]);
  return { refs, worktrees, marks, changes, log: logged, versions: kept, options, scope: timelineShown ? scope : available, range };
});
// a Heres version's details are its record, which the versions reply already holds
const fetchDetails = latest(async (hash) => {
  if (hash === null) return null;
  const kept = state.byHash.get(hash)?.kept;
  return kept === undefined ? parseCommit(await bridge.request('commit', { hash })) : { hash, kept };
});
const fetchChanges = latest(async (hash, parent) => (hash === null ? null : parseChanges(await bridge.request('changes', { hash, parent }))));
const fetchCounts = latest(async (upstream) => parseAheadBehind(await bridge.request('aheadBehind', { upstream })));
const fetchTracks = latest(async () => parseTracks(await bridge.request('tracks')));
const fetchOverview = latest(async (reply) => (await reply).overview);
const fetchAgentStatus = latest(async () => parseAgentStatus(await bridge.request('agentStatus')));
const fetchActivity = latest(async () => parseActivity(await bridge.request('activity')));
const fetchCandidates = latest(async () => (await bridge.request('cleanupCandidates')).candidates);
const fetchMode = latest(async () => parseModeReply(await bridge.request('mode')));
const fetchKept = latest(async () => parseKeptState(await bridge.request('keptVersions')));
const fetchMarks = latest(async () => parseMarks(await bridge.request('versionNoteMarks')));
const sendSelection = latest((report) => bridge.request('setSelection', report));
const shareReview = latest((params) => bridge.request('setReview', params));
const fetchCombined = latest(async (params) => (await bridge.request('combinedDrafts', params)).combined);
const fetchWebsite = latest(hasSite);
const fetchCommitReplies = latest(async (params) => parseCommitReplies(await bridge.request('commitReplies', params)));
const fetchUncommitted = latest(readUncommitted);
// a range's combined changes: between its ends, or from its base to the working tree
const fetchRange = latest(async ({ base, head }) => {
  if (head !== null) return { changes: parseChanges(await bridge.request('changes', { hash: head, parent: base })), key: `${base} ${head}` };
  const reply = await bridge.request('uncommitted', { base });
  return { ...parseUncommitted(reply), key: [reply.head, reply.status, reply.diffIndex, reply.treeDiff, reply.keptUntracked].join('\0') };
});
const fetchDiff = latest(diffOf);
// one run at a time for the page, started by `checkPictures`
const pictureRuns = pictureRunner({
  request: (kind, params) => bridge.request(kind, params),
  plan: planPictures,
  isCurrent: isStillNewest,
  onKept: pictureKept,
  onFailed: pictureFailed,
});

// the uncommitted changes against HEAD, or against the version Heres `kept`, which they're counted against
async function readUncommitted(kept) {
  const reply = await bridge.request('uncommitted', kept === null ? {} : { base: kept.hash });
  const parsed = parseUncommitted(reply);
  const count = kept === null ? statusCount(reply) : parsed.changes.length;
  const key = [kept?.hash ?? '', reply.head, reply.status, reply.diffIndex, reply.treeDiff ?? '', reply.keptUntracked ?? ''].join('\0');
  return { ...parsed, count, kept, key };
}

// the diffs of changes in the working tree compare it with `parent`: HEAD, "empty" or a range's base
// a file shown by its view, `kind` the kind whose view is on, loads its whole-file patch for a document, or its sides' content for an image
async function diffOf(change, { uncommitted, hash, parent, kind }) {
  if (change === null) return null;
  const at = { hash, parent, uncommitted };
  if (uncommitted) return uncommittedDiff(change, at, kind);
  // blobs for every change, not only binary ones: an LFS pointer without a diff driver diffs as text
  const ids = blobIds(change);
  const request = (full) => bridge.request('fileDiff', { hash, parent, path: change.path, oldPath: change.oldPath, ...(full ? { full } : {}) });
  const [patch, blobs] = await Promise.all([request(WHOLE_FILE.has(kind)), ids.length === 0 ? null : bridge.request('blobs', { ids })]);
  const loadHunks = async () => shownDiff(change, (await request(false)).diff, blobs);
  return viewedDiff(shownDiff(change, patch.diff, blobs), kind, at, patch.diff.length, loadHunks);
}

// a section of the one scroll loads as the diff pane loads its file, in what the window shows, with the kind whose view was on; a commit's
// file keeps its content, so its key is the change and the kind
async function loadSection(change) {
  const kind = viewKind(change, state.tools);
  const { commit: hash, parent, uncommitted } = state.report;
  const shown = await diffOf(change, { uncommitted, hash, parent, kind });
  return { ...shown, kind, key: shown.key ?? JSON.stringify([change, kind]) };
}

// the view a section's height is estimated by
function sectionView(change) {
  const kind = viewKind(change, state.tools);
  if (kind === null || kind === 'sound') return 'lines';
  return isPreviewed(kind) ? 'image' : (SECTION_VIEWS[kind] ?? 'prose');
}

// the overview giving the other worktrees' changes marks, or why it failed; the history loads either way
async function otherChanges(worktrees, full) {
  if (worktreeOptions(worktrees, state.root, state.words).hidden) return { overview: null, error: null };
  try {
    return { overview: (await (full ?? bridge.request('worktrees', { full: false }))).overview, error: null };
  } catch (error) {
    return { overview: null, error };
  }
}

// `key` holds what the diff shows, so a reload redraws it only when that changed; an added untracked file's patch always holds the whole file
async function uncommittedDiff(change, at, kind) {
  const key = JSON.stringify(change);
  if (change.repository) return { change, file: null, result: { state: 'repository' }, view: LINES, key };
  const wholeFile = addsWholeFile(change);
  const ids = wholeFile ? [] : uncommittedBlobIds(change);
  const request = (full) =>
    wholeFile
      ? bridge.request('untrackedDiff', { path: change.path })
      : bridge.request('uncommittedDiff', { parent: at.parent, path: change.path, oldPath: change.oldPath, ...(full ? { full } : {}) });
  const [patch, blobs] = await Promise.all([request(WHOLE_FILE.has(kind)), ids.length === 0 ? null : bridge.request('blobs', { ids })]);
  const keys = [key, kind, patch.diff, patch.working];
  const shown = await viewedDiff(shownDiff(change, patch.diff, blobs, parseWorking(patch)), kind, at, patch.diff.length, async () => {
    const hunks = wholeFile ? patch : await request(false);
    keys.push(hunks.diff, hunks.working);
    return shownDiff(change, hunks.diff, blobs, parseWorking(hunks));
  });
  if (shown.working !== undefined) keys.push(shown.working);
  return { ...shown, key: keys.join('\0') };
}

// a document shown by its view renders its whole-file patch when that is at most 1 MiB and holds the whole file, else shows its patch with
// hunks and the fallback line; an image shown by its view compares its sides, and a workbook merges them; other states show as the line diff
async function viewedDiff(shown, kind, at, rawSize, loadHunks) {
  if (IMAGES.has(kind)) return comparedDiff(shown, kind, at);
  if (kind === 'sound') return { ...shown, view: offersView(kind, shown.result) ? SOUND : LINES };
  if (isPreviewed(kind)) return previewedDiff(shown, kind, at);
  if (kind === 'spreadsheet') return workbookView(shown, at);
  if (Object.hasOwn(OFFICE_VIEWS, kind)) return officeView(shown, kind, at);
  if (kind === 'pdf') return pdfView(shown, at);
  if (!WHOLE_FILE.has(kind) || (shown.result.state !== 'text' && shown.result.state !== 'large')) return { ...shown, view: LINES };
  if (kind === 'table') return tableView(shown, rawSize, loadHunks);
  if (kind === 'settings') return settingsView(shown, rawSize, loadHunks);
  if (kind === 'notebook') return notebookView(shown, at, rawSize, loadHunks);
  if (kind === 'code' || kind === 'translations') return shownTextView(shown, kind, rawSize, loadHunks);
  const prose = rawSize <= MAX_PROSE_SIZE ? proseDiff(shown.file, kind) : { whole: false };
  const loadImage = kind === 'markdown' ? markdownImages(shown.change, at) : null;
  if (prose.whole) return { ...shown, view: { kind: 'prose', prose, docKind: kind, loadImage } };
  return { ...(await loadHunks()), view: { kind: 'lines', tooLong: true } };
}

// a code file renders its shown texts when its whole-file patch is at most 1 MiB, and a translation file its rows at most 4 MiB, when the patch
// holds the whole file and, for translations, both sides read; else its patch shows with hunks and the fallback line
async function shownTextView(shown, kind, rawSize, loadHunks) {
  const limit = kind === 'code' ? MAX_PROSE_SIZE : MAX_TABLE_SIZE;
  const prose = rawSize <= limit ? proseDiff(shown.file, kind, shown.change.path) : { whole: false };
  if (!prose.whole) return { ...(await loadHunks()), view: { kind: 'lines', tooLong: true } };
  if (prose.error !== undefined) return { ...(await loadHunks()), view: { kind: 'lines', unreadableTranslations: prose.error } };
  return { ...shown, view: { kind: 'prose', prose, docKind: kind, loadImage: null } };
}

// an image while git reads it as binary, or an SVG while it reads as text, shows its sides' content; `working` is the working side's size
async function comparedDiff(shown, kind, at) {
  const { state } = shown.result;
  if (kind === 'image' ? state !== 'binary' : state !== 'text' && state !== 'large') return { ...shown, view: LINES };
  const sides = imageSides(shown.change, at);
  const replies = await Promise.all([sides.old, sides.new].map((side) => side && bridge.request('content', side)));
  const [old, updated] = replies.map((reply, index) => reply && parseContent(reply, [sides.old, sides.new][index].path));
  const compare = compareState(shown.change, old, updated);
  const view = compare.state === 'info' ? { kind: 'lines', reason: compare.reason } : { kind: 'image', compare };
  return { ...shown, view, working: replies[1]?.working ?? '' };
}

// a file macOS previews compares its sides' pictures, read as text only for the kinds that offer it, or shows its sizes or line diff with the
// reason there are none; `working` is the working side's size
async function previewedDiff(shown, kind, at) {
  if (!PREVIEWED_STATES.has(shown.result.state) || !offersView(kind, shown.result)) return { ...shown, view: LINES };
  const sides = imageSides(shown.change, at);
  const replies = await Promise.all([sides.old, sides.new].map((side) => side && bridge.request('filePreview', side)));
  const [old, updated] = replies.map((reply) => reply && readPreview(reply));
  return { ...shown, view: previewView(shown.change, old, updated), working: replies[1]?.working ?? '' };
}

// a CSV or TSV file renders its whole-file patch as one sheet when that is at most 4 MiB, holds the whole file and reads, else shows its
// patch with hunks and the fallback line
async function tableView(shown, rawSize, loadHunks) {
  const diff = rawSize <= MAX_TABLE_SIZE ? csvDiff(shown.file, shown.change.path) : { whole: false };
  if (!diff.whole) return { ...(await loadHunks()), view: { kind: 'lines', tooLong: true } };
  if (diff.error !== undefined) return { ...(await loadHunks()), view: { kind: 'lines', unreadable: diff.error } };
  const sheet = { name: null, oldName: null, status: diff.status, shown: true, table: diff.table };
  return { ...shown, view: { kind: 'table', status: diff.status, sheets: [sheet] } };
}

// a JSON or YAML file renders its changed settings when its whole-file patch is at most 1 MiB, holds the whole file and both sides read, else
// shows its patch with hunks and the fallback line
async function settingsView(shown, rawSize, loadHunks) {
  const settings = rawSize <= MAX_SETTINGS_SIZE ? settingsDiff(shown.file, shown.change.path) : { whole: false };
  if (!settings.whole) return { ...(await loadHunks()), view: { kind: 'lines', tooLong: true } };
  if (settings.error !== undefined) return { ...(await loadHunks()), view: { kind: 'lines', unreadableSettings: settings.error } };
  return { ...shown, view: { kind: 'settings', settings } };
}

// a notebook renders its cells when its whole-file patch is at most 10 MiB, holds the whole file and both sides read as nbformat 4, else
// shows its patch with hunks and the fallback line; its Markdown cells load images as documents do
async function notebookView(shown, at, rawSize, loadHunks) {
  const notebook = rawSize <= MAX_NOTEBOOK_SIZE ? notebookDiff(shown.file) : { whole: false };
  if (!notebook.whole) return { ...(await loadHunks()), view: { kind: 'lines', tooLong: true } };
  if (notebook.error !== undefined) return { ...(await loadHunks()), view: { kind: 'lines', unreadableNotebook: notebook.error } };
  return { ...shown, view: { kind: 'notebook', notebook, loadImage: markdownImages(shown.change, at) } };
}

// a workbook while git reads it as binary reads its sides' content into sheets, else shows the sizes with the reason; `working` is the
// working side's size
async function workbookView(shown, at) {
  if (shown.result.state !== 'binary') return { ...shown, view: LINES };
  const sides = imageSides(shown.change, at);
  const replies = await Promise.all([sides.old, sides.new].map((side) => side && bridge.request('content', side)));
  const working = replies[1]?.working ?? '';
  const read = replies.map((reply) => reply && contentOf(reply));
  for (const reason of ['tooLarge', 'notRegular']) {
    if (read.some((side) => side?.state === reason)) return { ...shown, view: { kind: 'lines', reason }, working };
  }
  try {
    const [old, updated] = await Promise.all(read.map((side) => (side?.state === 'present' ? readWorkbook(side.bytes) : null)));
    return { ...shown, view: { kind: 'table', ...workbookDiff(old, updated) }, working };
  } catch (error) {
    if (!(error instanceof WorkbookError)) throw error;
    return { ...shown, view: { kind: 'lines', unreadableWorkbook: error.reason }, working };
  }
}

// a Word document or deck while git reads it as binary reads its sides' content into its view, else shows the sizes with the reason;
// `working` is the working side's size
async function officeView(shown, kind, at) {
  if (shown.result.state !== 'binary') return { ...shown, view: LINES };
  const sides = imageSides(shown.change, at);
  const replies = await Promise.all([sides.old, sides.new].map((side) => side && bridge.request('content', side)));
  const working = replies[1]?.working ?? '';
  const read = replies.map((reply) => reply && contentOf(reply));
  for (const reason of ['tooLarge', 'notRegular']) {
    if (read.some((side) => side?.state === reason)) return { ...shown, view: { kind: 'lines', reason }, working };
  }
  const { read: readFile, view } = OFFICE_VIEWS[kind];
  try {
    const [old, updated] = await Promise.all(read.map((side) => (side?.state === 'present' ? readFile(side.bytes) : null)));
    return { ...shown, view: { ...view(old, updated), loadImage: officePictures(old?.pkg ?? null, updated?.pkg ?? null) }, working };
  } catch (error) {
    if (!(error instanceof OfficeError)) throw error;
    if (error.reason === 'tooMuchText') return { ...shown, view: { kind: 'lines', tooMuchText: true }, working };
    const { reason, part, line } = error;
    return { ...shown, view: { kind: 'lines', unreadableOffice: { kind, reason, part, line } }, working };
  }
}

// a PDF while git reads it as binary reads its sides' pages into the merged pages, else shows the sizes with the reason; `working` is the
// working side's size
async function pdfView(shown, at) {
  if (shown.result.state !== 'binary') return { ...shown, view: LINES };
  const sides = imageSides(shown.change, at);
  const replies = await Promise.all([sides.old, sides.new].map((side) => side && bridge.request('pdf', side)));
  const working = replies[1]?.working ?? '';
  const read = replies.map((reply) => reply && readPdf(reply));
  for (const reason of ['tooLarge', 'notRegular']) {
    if (read.some((side) => side?.state === reason)) return { ...shown, view: { kind: 'lines', reason }, working };
  }
  for (const pdfReason of ['unreadable', 'locked', 'tooManyPages']) {
    if (read.some((side) => side?.state === pdfReason)) return { ...shown, view: { kind: 'lines', pdfReason }, working };
  }
  const [old, updated] = read.map((side) => (side?.state === 'pages' ? side.pages : null));
  return { ...shown, view: { kind: 'pdf', pdf: pdfDiff(old, updated), loadPage: pdfDrawings(sides) }, working };
}

// a PDF's page loader: page `index` from 0 of a side drawn `width` pixels wide, as a `data:` URL, or why it isn't; kept while the view shows
function pdfDrawings(sides) {
  const loaded = new Map();
  return ({ side, index, width }) => {
    const key = `${side}\0${index}\0${width}`;
    if (!loaded.has(key)) loaded.set(key, drawPdfPage(sides[side], index, width));
    return loaded.get(key);
  };
}

async function drawPdfPage({ hash, path }, index, width) {
  try {
    const reply = await bridge.request('pdfPage', { hash, path, page: index + 1, width });
    if (reply.state !== 'drawn') return { reason: reply.state };
    if (typeof reply.png !== 'string') return { reason: 'failed', error: `expected the drawing as base64 PNG, got ${JSON.stringify(reply.png)}` };
    return { url: `data:image/png;base64,${reply.png}`, width: reply.width, height: reply.height };
  } catch (error) {
    return { reason: 'failed', error: error.message };
  }
}

// an Office file's picture loader: each part from the package of the side showing it, kept by side and part while the view shows
function officePictures(old, updated) {
  const loaded = new Map();
  return ({ src, side }) => {
    const pkg = side === 'old' ? old : updated;
    if (pkg === null) return Promise.resolve({ reason: 'notFound', path: src });
    const key = `${side}\0${src}`;
    if (!loaded.has(key)) loaded.set(key, pictureUrl(pkg, src).catch((error) => ({ reason: 'failed', error: error.message })));
    return loaded.get(key);
  };
}

// a Markdown document's image loader: each source at the version of the block showing it, kept by version and path while the same file shows
function markdownImages(change, { hash, parent, uncommitted }) {
  const file = JSON.stringify([change.path, change.oldPath, hash, parent, uncommitted]);
  if (state.markdownImages?.file !== file) state.markdownImages = { file, loaded: new Map() };
  const { loaded } = state.markdownImages;
  return ({ src, side }) => {
    const resolved = resolveImage(src, side === 'old' ? (change.oldPath ?? change.path) : change.path);
    if (resolved.path === undefined) return Promise.resolve(resolved);
    const version = side === 'old' ? parent : uncommitted ? null : hash;
    if (version === 'empty') return Promise.resolve({ reason: 'notFound', path: resolved.path });
    const key = `${version ?? ''}\0${resolved.path}`;
    if (!loaded.has(key)) loaded.set(key, loadImage(version, resolved.path));
    return loaded.get(key);
  };
}

async function loadImage(hash, path) {
  try {
    const side = parseContent(await bridge.request('content', { hash, path }), path);
    if (side.state === 'shown') return { url: side.url };
    return side.state === 'absent' ? { reason: 'notFound', path } : { reason: side.state };
  } catch (error) {
    return { reason: 'failed', error: error.message };
  }
}

function isPreviewed(kind) {
  return viewTool(kind) === 'quickLook';
}

// the kind of a change's file while its view's switch is on, else null
function viewKind(change, tools) {
  const kind = change === null ? 'other' : fileKind(change);
  const tool = viewTool(kind);
  return tool !== null && isActive(tools, tool) ? kind : null;
}

function shownDiff(change, diff, blobs, working) {
  const file = findPatch(parsePatch(diff), change.path);
  if (file === null) throw new Error(fill(state.words.notices.noPatch, { file: change.path }));
  return { change, file, result: classify(change, file, blobs === null ? new Map() : parseBlobs(blobs), diff.length, working) };
}

async function start() {
  log.showLoading();
  try {
    const [info, prefs, mode] = await Promise.all([bridge.request('repoInfo'), bridge.request('prefs'), bridge.request('mode')]);
    state.history = info.history;
    applyTools(parseModeReply(mode));
    document.title = info.name;
    state.root = info.root;
    if (typeof prefs.repo.scope === 'string') state.scope = prefs.repo.scope;
    followHead.checked = prefs.repo.followHead === true;
    diff.setLayout(prefs.global.diffLayout === 'split' ? 'split' : 'unified');
    diff.setImageLayout(imageLayout(prefs.global.imageLayout));
    scroll.setLayout(prefs.global.diffLayout === 'split' ? 'split' : 'unified');
    scroll.setImageLayout(imageLayout(prefs.global.imageLayout));
    panes.set(storedSplits(prefs));
    log.setColumns(prefs.global.logColumns);
    applySitePrefs(prefs);
  } catch (error) {
    log.showError(error.message, start);
    return;
  }
  state.ready = true;
  loadAgentStatus();
  loadKeptVersions();
  loadMarks();
  await takeNavigation();
  // focusing clears a selection outside the log, so it comes before the mode's diff can show a target's lines
  historyView().focus();
  loadUncommitted();
  await load();
}

function active(id) {
  return isActive(state.tools, id);
}

// applies the mode's tools, as the window uses them: a tool turned off hides its controls, closes its dialog and leaves its view, keeping its state for
// when it's back on
function applyTools(modeTools) {
  const tools = windowTools(modeTools, state.history);
  const before = state.tools;
  const words = vocabulary(tools);
  const wordsChanged = words !== state.words;
  Object.assign(state, { tools, words });
  showModeNotice(tools.error);
  const shown = shownControls(tools);
  uncommittedToggle.hidden = !shown.uncommittedToggle;
  if (!shown.websiteToggle) closeSite();
  showWebsiteToggle();
  if (isActive(before, 'sitePreview') !== active('sitePreview')) followSiteTool();
  if (isActive(before, 'sitePictures') !== active('sitePictures')) showSite();
  if (isActive(before, 'startPreview') !== active('startPreview')) {
    showSite();
    findServers();
  }
  timeline.setHeaderTools(shown);
  followHeadToggle.hidden = !shown.laneGraphControls;
  search.hidden = !shown.laneGraphControls;
  showAgentsToggle();
  showRangeControl();
  diff.setCommenting(shown.comments);
  scroll.setCommenting(shown.comments);
  panes.setChanges(shown.filesPane ? 'lineDiff' : 'whatChanged');
  const historyChanged = showHistoryPane();
  if (wordsChanged) showWords();
  if (historyChanged) historyView().showLoading();
  placeDetails();
  if (!state.ready) return;
  if (!shown.newBranch) newBranch.close();
  if (!shown.cleanUp) cleanup.close();
  showWorktrees(worktreeOptions(state.worktrees, state.root, state.words));
  if (!isActive(before, 'plainStatus') && active('plainStatus')) loadActivity();
  else showAgentStatus();
  showSync();
  if (!isActive(before, 'notes') && active('notes')) loadMarks();
  showMarks();
  showNotes();
  showReviewBar();
  const redraws = ['unsaved', 'onlineDrafts', 'draftStatus'].some((tool) => isActive(before, tool) !== active(tool));
  if (!historyChanged && active('timeline') && redraws) {
    showTimeline();
    redrawDetails();
    checkDrafts();
  }
  if (isActive(before, 'keptVersions') !== active('keptVersions')) {
    loadKeptVersions();
    if (!historyChanged && active('timeline')) load();
  }
  showToolViews(before);
  showFileView();
  if (isActive(before, 'whatChanged') !== active('whatChanged')) showChangesTool();
  else showSectionViews();
  // the other history view reloads afresh, whatever the last load read
  if (historyChanged) {
    state.raw = null;
    load();
  }
  applyOffered();
  checkPictures();
}

// shows the log or, while it's chosen, the timeline in the log pane's place; true when that changed
function showHistoryPane() {
  const shown = active('timeline');
  if (timelinePane.hidden === !shown) return false;
  logPane.hidden = shown;
  timelinePane.hidden = !shown;
  return true;
}

function historyView() {
  return active('timeline') ? timeline : log;
}

// the selected commit: the log's, or the timeline's selected version, HEAD's while the folder's unsaved card is selected
function selectedHash() {
  if (!active('timeline')) return log.selected();
  const key = timeline.selected();
  return key?.startsWith(UNSAVED) ? (state.refs?.head.hash ?? null) : key;
}

// redraws the texts the page shows in the window's words; a notice already showing keeps its words, and applyTools redraws the bars
function showWords() {
  const { words } = state;
  uncommittedLabel.textContent = words.uncommitted.toggle;
  for (const [key, selector] of Object.entries(PANE_LABELS)) document.querySelector(selector).setAttribute('aria-label', words.panes[key]);
  timelinePane.setAttribute('aria-label', words.panes.log);
  followHeadLabel.textContent = words.laneGraph.follow;
  scopeSelect.setAttribute('aria-label', words.laneGraph.scope);
  agentsToggle.title = words.laneGraph.agents;
  search.placeholder = words.laneGraph.search;
  search.setAttribute('aria-label', words.laneGraph.searchLabel);
  log.setWords(words);
  timeline.setWords(words);
  // who made each version and the drafts' names come from the layout
  if (active('timeline')) showTimeline();
  overview.setWords(words);
  drafts.setWords(words);
  if (state.overview !== null) drafts.redraw(draftsContent());
  details.setWords(words);
  files.setWords(words);
  diff.setWords(words);
  scroll.setWords(words);
  showChangesSummary();
  sync.setWords(words);
  branches.setWords(words);
  newBranch.setWords(words);
  relabelCleanup();
  cleanup.setWords(words);
  showToggles();
  showWebsiteToggle();
  showSite();
  if (state.refs !== null) showScopes(scopeOptions(state.refs.refs, words));
  if (!state.ready) return;
  // the commit's labels come from the log, which has redrawn them
  if (state.view === 'commit' && state.details !== null && state.details.hash === selectedHash()) showDetails();
  if (state.view === 'range') showRangeSummary();
  if (state.view !== 'uncommitted') return;
  // the files pane's text without changes, and the summary, come from the words
  state.listed = null;
  showUncommitted();
}

// the uncommitted view, which Uncommitted or Unsaved changes shows, or the range view, that a tool turned off leaves shows again once it's back on
// the log lists or drops an open range as Ranges turns
function showToolViews(before) {
  const uncommitted = active('uncommitted') || active('unsaved');
  const leaving = (state.view === 'uncommitted' && !uncommitted) || (state.view === 'range' && !active('ranges'));
  if (leaving) {
    const { view } = state;
    leaveView(selectedHash());
    state.hiddenView = view;
  } else if (state.view === 'commit' && state.hiddenView === 'uncommitted' && uncommitted) {
    enterMode();
  } else if (state.view === 'commit' && state.hiddenView === 'range' && state.range !== null && active('ranges')) {
    showRange();
  }
  showRangeControl();
  if (state.range !== null && isActive(before, 'ranges') !== active('ranges')) load();
}

// the file whose diff shows, or loads, loads again when the tools change its view; else its chooser follows the tools and words
function showFileView() {
  const { fileLoad, diffShown } = state;
  if (fileLoad !== null && viewKind(fileLoad.change, state.tools) !== fileLoad.kind) selectFile(fileLoad.change, fileLoad.parent, true);
  else if (diffShown !== null) showFileTools(diffShown);
}

// the diff pane's chooser and Quick Look button, as the tools and words are
function showFileTools({ change, result }) {
  diff.setChooser(chooserState(change, result, state.tools, state.words));
  diff.setQuickLook(offersQuickLook(change, result, state.tools));
}

// the one scroll's sections reload when the tools change their kind's view; else their choosers follow the tools and words
function showSectionViews() {
  scroll.reload((reply) => viewKind(reply.change, state.tools) !== reply.kind);
  scroll.refreshChoosers();
}

// the files and diff panes, or the one scroll, show what the window shows afresh when the Changes tool changes; the files pane lists it either way
function showChangesTool() {
  Object.assign(state, { listed: null, shown: null, diffShown: null, fileLoad: null, file: null, lineTarget: null, reported: { place: null, key: null } });
  updateReport({ file: null, lines: [] });
  diff.clear();
  scroll.clear();
  if (state.view === 'uncommitted') showUncommitted();
  else if (state.view === 'range') showRangeChanges();
  else if (state.selected !== null) loadChanges(state.selected, 0);
}

// the modeChanged that follows a success shows the file in its new view
async function chooseView(tool, on) {
  try {
    await bridge.request('setTool', { tool, on });
  } catch (error) {
    showNotice(`${TOOL_NAMES[tool]} couldn't be turned ${on ? 'on' : 'off'}: ${error.message}`, { failure: true });
    showFileView();
    scroll.refreshChoosers();
  }
}

// a failed read keeps the current tools, and lets an offer waiting for the read be tried again
async function reloadMode() {
  try {
    applyTools(await fetchMode());
  } catch (error) {
    showNotice(`The window's mode couldn't be read: ${error.message}`, { failure: true });
    if (state.offer?.phase !== 'busy') return;
    state.offer = { ...state.offer, phase: 'failed', message: error.message };
    showOffer();
  }
}

// the modes' failure stays in the footer while the mode reply carries it: showNotice('') shows it again
function showModeNotice(error) {
  const previous = state.modeNotice;
  state.modeNotice = error === null ? '' : `Heres couldn't read its modes: ${error}`;
  if (state.modeNotice !== '') showNotice(state.modeNotice, { failure: true });
  else if (previous !== '' && notice.textContent === previous) showNotice('');
}

// offers the tool something that arrived needs, replacing an earlier offer; `kind` is navigation, replies or key, and `apply` shows what arrived
// false, as a target that needs no loads; a tool a folder's history hides gets a notice, since turning it on wouldn't show it
function offer(fields) {
  if (state.tools.folder && hiddenInFolder(fields.tool)) {
    showNotice(folderRefusal(fields, state.words));
    return false;
  }
  state.offer = { kind: 'key', apply: null, ...fields, phase: 'offering', message: null };
  showOffer();
  return false;
}

function offerTarget(tool, apply) {
  return offer({ kind: 'navigation', arrived: TARGET_ARRIVALS[tool], tool, apply });
}

function showOffer() {
  if (state.offer === null) {
    offerBar.show({ kind: 'hidden' });
    return;
  }
  const { arrived, tool, phase, message } = state.offer;
  offerBar.show({ kind: phase, ...offerText({ arrived, tool, mode: state.tools.mode }, state.words), message });
}

// the modeChanged that follows a success shows what arrived; a failure for an offer replaced meanwhile shows as a notice
async function turnOnOffered() {
  const busy = { ...state.offer, phase: 'busy' };
  state.offer = busy;
  showOffer();
  try {
    await bridge.request('setTool', { tool: busy.tool, on: true });
  } catch (error) {
    if (state.offer !== busy) {
      showNotice(`${TOOL_NAMES[busy.tool]} couldn't be turned on: ${error.message}`, { failure: true });
      return;
    }
    state.offer = { ...busy, phase: 'failed', message: error.message };
    showOffer();
  }
}

function dismissOffer() {
  state.offer = null;
  showOffer();
}

// what an offer holds shows once its tool is on, however it was turned on; a key's offer only closes, for the next press to send
function applyOffered() {
  const { offer: offered } = state;
  if (offered === null || !active(offered.tool)) {
    showOffer();
    return;
  }
  dismissOffer();
  offered.apply?.();
}

async function load(full = null) {
  try {
    const history = await fetchHistory(state.scope, listedRange(), full, active('timeline'), versionsShown());
    const { raw } = state;
    const same = raw && raw.range === history.range && raw.log === history.log.log && raw.versions === (history.versions?.versions ?? null);
    const refsChanged = ['forEachRef', 'head', 'agentPatterns', 'worktrees', 'upstreams'].some((key) => raw?.refs[key] !== history.refs[key]);
    state.changesOverview = history.changes.overview;
    showChangesNotice(history.changes.error);
    if (!same || refsChanged) showHistory(history);
    else showChanges();
    updateTracking(history.refs);
  } catch (error) {
    Object.assign(state, { raw: null, upstreams: null });
    historyView().showError(error.message, () => {
      historyView().showLoading();
      load();
    });
    finishAction(false);
    showSync();
    return;
  }
  const { finished } = state;
  finishAction(true);
  showSync();
  checkPictures();
  checkDrafts();
  // a running sync action's own reload reads the commits' replies, and Get latest once it's done, so its notice doesn't replace theirs
  if (finished?.name !== 'getLatest' && !SYNC_ACTIONS.has(state.running)) {
    readCommitReplies(finished === null || finished.auto ? '' : notice.textContent);
  }
  if (state.target !== null) navigate();
  if (!state.autoFetchTaken) fetchOnOpen();
}

// runs Fetch when the app says the window just opened and Fetch or Get latest is on; without remotes or while another action runs, it skips silently
async function fetchOnOpen() {
  state.autoFetchTaken = true;
  let fetch;
  try {
    ({ fetch } = await bridge.request('takeAutoFetch'));
  } catch (error) {
    showNotice(fill(state.words.notices.fetchOnOpen, { error: error.message }), { failure: true });
    return;
  }
  if (fetch && (active('fetch') || active('getLatest')) && syncStates().actions?.fetch.enabled) runAction('fetch', { auto: true });
}

// whether loads read Heres' versions: while the timeline shows them
function versionsShown() {
  return active('timeline') && active('keptVersions');
}

// the versions reply's versions, or none with its failure's notice
function readVersions(reply) {
  if (reply === null) {
    showFailure('versionsNotice', null);
    return [];
  }
  try {
    if (reply.error !== undefined) throw reply.error;
    const versions = parseVersions(reply);
    showFailure('versionsNotice', null);
    return versions;
  } catch (error) {
    showFailure('versionsNotice', fill(state.words.keptVersions.readFailure, { error: error.message }));
    return [];
  }
}

// the version the folder's unsaved changes compare with: its newest on HEAD, or a history's HEAD, while the timeline shows versions, else null for HEAD
function unsavedVersion() {
  if (!versionsShown() || state.refs === null) return null;
  return unsavedBase(state.versions, { folder: state.root, head: state.refs.head.hash, history: state.history });
}

// whether the loaded unsaved changes compare with the version they should
function comparesWithNewest() {
  return (unsavedVersion()?.hash ?? null) === (state.uncommitted?.kept?.hash ?? null);
}

// asks whether the repository keeps versions while Heres' versions is on, showing a recording failure as a notice until it clears
async function loadKeptVersions() {
  if (!active('keptVersions')) {
    state.kept = null;
    showFailure('keptNotice', null);
    return;
  }
  try {
    state.kept = await fetchKept();
  } catch (error) {
    state.kept = null;
    showFailure('keptNotice', fill(state.words.keptVersions.readFailure, { error: error.message }));
    return;
  }
  const { failure } = state.kept;
  showFailure('keptNotice', failure === null ? null : fill(state.words.keptVersions.failure, { folder: folderName(state.root), error: failure }));
}

// turns keeping versions on, which the app asks about in a sheet and announces with keptVersionsChanged
async function keepVersions() {
  try {
    await bridge.request('setKeptVersions', { on: true });
  } catch (error) {
    showNotice(fill(state.words.keptVersions.keepFailure, { error: error.message }), { failure: true });
  }
}

// shows a failure's notice once, held in state[field], and clears it with the failure unless another notice replaced it
function showFailure(field, text) {
  const shown = state[field];
  state[field] = text;
  if (text === null && shown !== null && notice.textContent === shown) showNotice('');
  else if (text !== null && text !== shown) showNotice(text, { failure: true });
}

function showHistory(history) {
  const { refs, head } = parseRefs(history.refs);
  const { commits, truncated } = parseLog(history.log);
  const { patterns, ignored } = parseAgentPatterns(history.refs);
  const agents = logAgents(commits, patterns);
  const graph = layoutGraph(commits);
  const versions = readVersions(history.versions);
  const byHash = new Map([...commits, ...versionEntries(versions, state.words)].map((commit) => [commit.hash, commit]));
  const positions = new Map(commits.map((commit, index) => [commit.hash, index]));
  const raw = { refs: history.refs, log: history.log.log, range: history.range, versions: history.versions?.versions ?? null };
  const loaded = { raw, refs: { refs, head }, commits, agents, byHash, positions, truncated, limit: history.log.limit, marks: history.marks };
  Object.assign(state, { ...loaded, versions, scope: history.scope, loggedRange: history.range });
  state.worktrees = history.worktrees;
  const { main, online } = mainBranches();
  // kept across loads, since an open range or one branch's log can lack the main branch's commits
  for (const hash of reachedFrom(commits, [main?.hash, online?.hash].filter(Boolean))) state.finishedVersions.add(hash);
  showReviewBar();
  // the folder's unsaved changes compare with its newest version on HEAD, which this load may have changed
  if (!comparesWithNewest()) loadUncommitted();
  showWorktrees(worktreeOptions(history.worktrees, state.root, state.words));
  showAgentStatus();
  showScopes(history.options);
  const changes = currentChanges();
  state.changesKey = JSON.stringify(changes);
  // the timeline follows the folder's version while its previous version is selected
  const onHead = active('timeline') && state.view === 'commit' && state.head !== null && timeline.selected() === state.head;
  if (active('timeline')) showTimeline();
  else log.setData({ commits, agents, graph, refs, head, marks: history.marks, changes, truncated, limit: history.log.limit, inRange: history.range !== null });
  showAgentsToggle();
  applyFilter();
  showPatternsNotice(ignoredPatternsNotice(ignored));
  // a history view shown afresh may select what the panes don't show yet
  if (state.view === 'commit' && (state.selected?.hash ?? null) !== selectedHash()) selectCommit(selectedHash());
  // the selection survived the reload, but its refs and which parents are loaded may have changed
  else if (state.view === 'commit' && state.details !== null && state.details.hash === selectedHash()) showDetails();
  // the branch in the mode's summary, the refs naming the range's ends and its commit count may have changed
  if (state.view === 'uncommitted') showSummary();
  if (state.view === 'range') showRangeSummary();
  showToggles();
  const followed = followTarget({
    enabled: active('timeline') ? onHead : followHead.checked,
    previousHead: state.head,
    head: head.hash,
    isLoaded: (hash) => state.byHash.has(hash),
    rangeShown: state.view === 'range',
  });
  state.head = head.hash;
  if (followed === null) return;
  if (state.view === 'uncommitted') leaveView(followed);
  else showCommit(followed);
}

function updateTracking(reply) {
  state.upstreams = parseUpstreams(reply);
  state.remotes = parseRemotes(reply);
  // the counts depend only on HEAD and its upstream, so they hold until the refs or upstreams change
  const key = [reply.forEachRef, reply.head, reply.upstreams].join('\n');
  if (key !== state.countsKey) Object.assign(state, { counts: null, countsKey: key });
  if (syncStates().tracking.kind === 'tracking') loadCounts(state.upstreams.get(state.refs.head.ref));
}

async function loadCounts(upstream) {
  try {
    state.counts = await fetchCounts(upstream);
    if (state.countsFailure !== null && notice.textContent === state.countsFailure) showNotice('');
    state.countsFailure = null;
  } catch (error) {
    state.counts = null;
    state.countsFailure = `The ahead/behind counts couldn't be read: ${error.message}`;
    showNotice(state.countsFailure, { failure: true });
  }
  showSync();
}

function syncStates() {
  if (state.upstreams === null) return { tracking: null, actions: null };
  const tracking = trackingState({ ...state.refs, upstreams: state.upstreams, counts: state.counts });
  return { tracking, actions: actionStates({ tracking, remotes: state.remotes, running: state.running }, state.words) };
}

function showSync() {
  const states = syncStates();
  const shown = shownControls(state.tools);
  sync.show({ ...states, error: state.actionError, fetch: shown.fetch, pull: shown.pull, getLatest: shown.getLatest });
  cleanupOpen.hidden = states.actions === null || !shown.cleanUp;
  cleanupOpen.disabled = states.actions?.cleanUp.enabled === false;
  cleanupOpen.title = states.actions?.cleanUp.reason ?? '';
  if (state.overview !== null) overview.redraw(overviewContent(worktreeStatuses(state.sessions ?? [], state.worktrees)));
  showCleanup();
  showBranches();
  showVersionActions();
}

// load() finishes the action: the reload started here, or a refresh that supersedes it; an automatic one keeps the notice it found
// Get latest starts with a fetch, and finishGetLatest runs the rest
async function runAction(name, { auto = false } = {}) {
  const { tracking, actions } = syncStates();
  if (actions === null) {
    showNotice("The history hasn't loaded yet.");
    return;
  }
  if (!actions[name].enabled) {
    showNotice(actions[name].reason);
    return;
  }
  const before = { refs: state.refs.refs, head: state.refs.head.hash, tracking };
  Object.assign(state, { running: name, actionError: null });
  if (!auto) showNotice('');
  showSync();
  let error = null;
  try {
    await bridge.request(name === 'getLatest' ? 'fetch' : name);
  } catch (failure) {
    error = failure.message;
  }
  state.finished = { name, before, error, auto };
  load();
}

// after the fetch's reload, pulls when the branch is behind and not ahead, and load() finishes the pull as it did the fetch; then one notice
// the counts are read here, since a refresh during the sequence would supersede the reload's own read
async function finishGetLatest({ before, error, pulling = null, pullError = null }, loaded) {
  const words = state.words;
  const finish = (result) => {
    state.running = null;
    if (result !== null) showNotice(result.text, { failure: result.failure });
    showSync();
    if (loaded) readCommitReplies(result?.text);
  };
  const fields = { before: before.refs, after: loaded ? state.refs.refs : before.refs, fetchError: error, pull: null, pullError, blocker: null };
  if (error !== null || pullError !== null) return finish(getLatestNotice(fields, words));
  if (!loaded) return finish(null);
  if (pulling !== null) return finish(getLatestNotice({ ...fields, pull: { ...pulling, after: state.refs.head.hash } }, words));
  let tracking;
  try {
    tracking = await currentTracking();
  } catch (failure) {
    return finish({ text: `The ahead/behind counts couldn't be read: ${failure.message}`, failure: true });
  }
  if (!pullsAfterFetch(tracking)) return finish(getLatestNotice({ ...fields, blocker: pullBlocker(tracking, words) }, words));
  const { branch, upstream, behind } = tracking;
  const next = { before, error: null, pulling: { branch, upstream, before: state.refs.head.hash, count: behind }, pullError: null };
  try {
    await bridge.request('pull');
  } catch (failure) {
    next.pullError = failure.message;
  }
  state.finished = { name: 'getLatest', ...next, auto: false };
  load();
}

async function currentTracking() {
  const tracking = trackingState({ ...state.refs, upstreams: state.upstreams, counts: null });
  if (tracking.kind !== 'tracking') return tracking;
  const counts = parseAheadBehind(await bridge.request('aheadBehind', { upstream: state.upstreams.get(state.refs.head.ref) }));
  return trackingState({ ...state.refs, upstreams: state.upstreams, counts });
}

// a switch's notice shows even when the reload failed, since it may name the stash that keeps the changes
function finishAction(loaded) {
  const { finished } = state;
  if (finished === null) return;
  if (finished.name === 'getLatest') {
    state.finished = null;
    finishGetLatest(finished, loaded);
    return;
  }
  Object.assign(state, { finished: null, running: null });
  const { name, before, reply, error, auto } = finished;
  if (auto) {
    const result = error !== null || loaded ? autoFetchNotice({ before: before.refs, after: state.refs.refs, error }, state.words) : null;
    if (result !== null) showNotice(result.text, { failure: result.failure });
  } else if (error !== null) {
    state.actionError = error;
  } else if (name === 'checkout') {
    const result = switchNotice({ ...before, reply, after: loaded ? state.refs.head.hash : null }, state.words);
    state.actionError = result.banner;
    showNotice(result.text, { failure: result.failure });
  } else if (loaded && name === 'fetch') {
    showNotice(fetchNotice(before.refs, state.refs.refs, state.words));
  } else if (loaded) {
    const { branch, upstream } = before.tracking;
    showNotice(pullNotice({ branch, upstream, before: before.head, after: state.refs.head.hash }, state.words));
  }
}

// takes what to show: a target, or a note set whose first note shows; true when that needs a navigation's loads
async function takeNavigation() {
  try {
    return applyNavigation(await bridge.request('takeNavigation'));
  } catch (error) {
    showNotice(`What to show couldn't be read: ${error.message}`, { failure: true });
    return false;
  }
}

// shows a target or a note set, or offers the tool it needs; either replaces an offered navigation, as it replaces the current one
function applyNavigation(reply) {
  const tool = targetTool(reply, state.tools);
  if (tool !== null && !active(tool)) return offerTarget(tool, () => showNavigation(reply));
  const shows = reply.notes !== undefined || reply.commit !== undefined || reply.uncommitted === true;
  if (shows && state.offer?.kind === 'navigation') dismissOffer();
  return reply.notes === undefined ? applyTarget(reply) : receiveNotes(reply.notes);
}

function showNavigation(reply) {
  const hadRange = state.range !== null;
  if (applyNavigation(reply)) loadTarget(hadRange);
}

// a commit target waits for the history to load, and an uncommitted one turns the mode on and waits for the next load of the changes
// a target with a base opens its range, and one without closes an open range first
function applyTarget(target) {
  if (target.commit === undefined && target.uncommitted !== true) return false;
  if (target.file != null) closeSite();
  showNotice('');
  if (target.base !== undefined) {
    openRange(target);
    return true;
  }
  if (state.range !== null) closeRange();
  const uncommitted = target.uncommitted === true;
  Object.assign(state, { target: uncommitted ? null : target, uncommittedTarget: uncommitted ? target : null });
  if (uncommitted && state.view !== 'uncommitted') enterMode();
  return true;
}

async function navigateToPending() {
  const hadRange = state.range !== null;
  if (await takeNavigation()) loadTarget(hadRange);
}

function loadTarget(hadRange) {
  if (state.uncommittedTarget !== null) loadUncommitted();
  // the log reloads for a commit target, and for a range opened, replaced or closed
  if (state.uncommittedTarget === null || hadRange) load();
}

// replaces any open set and shows its first note
function receiveNotes({ title = null, notes }) {
  state.notes = { title, notes: notes.map((note, index) => ({ ...note, number: index + 1 })), current: null };
  return showNote(1);
}

// makes a note current and shows what it is on: in place when the window shows it already, else as a target; true when that needs a navigation's loads
function showNote(number) {
  state.noteReveal = null;
  state.notes.current = number;
  showNotice('');
  showNotes();
  const note = state.notes.notes[number - 1];
  if (note.file != null) closeSite();
  if (isShowing(note, shownPlace(), shownFileOf(note.file))) {
    if (!active('whatChanged')) {
      diff.select(note.lines === undefined ? null : lineSelection(state.diffShown, note.lines));
      revealNote(number);
    } else if (note.file == null) {
      details.revealNote(number);
    } else {
      revealSectionNote(note, (shown) => (note.lines === undefined ? null : lineSelection(shown, note.lines)));
    }
    return false;
  }
  state.noteReveal = number;
  const tool = targetTool(note, state.tools);
  if (tool !== null && !active(tool)) {
    return offerTarget(tool, () => {
      if (state.notes?.notes[number - 1] === note) goToNote(number);
    });
  }
  // a note carries a target's fields, so it applies as one
  if (keepsRange(note, { range: state.range, isLoaded: (hash) => state.byHash.has(hash) })) {
    state.target = note;
    navigate();
    return false;
  }
  return applyTarget(note);
}

function goToNote(number) {
  const hadRange = state.range !== null;
  if (showNote(number)) loadTarget(hadRange);
}

function stepNote(step) {
  if (state.notes === null) {
    showNotice(NO_NOTES);
    return;
  }
  const number = state.notes.current + step;
  if (number >= 1 && number <= state.notes.notes.length) goToNote(number);
}

// a clicked card's note is in view already
function pickNote(number) {
  state.noteReveal = null;
  state.notes.current = number;
  showNotes();
}

function closeNotes() {
  Object.assign(state, { notes: null, noteReveal: null });
  showNotes();
}

// the bar and the cards' highlight follow the set and its current note, and the cards and the report's note follow what the window shows
function showNotes() {
  const current = state.notes?.current ?? null;
  if (state.notes === null || !active('notes')) notesBar.hide();
  else notesBar.show({ title: state.notes.title, current, count: state.notes.notes.length });
  details.setCurrentNote(current);
  diff.setCurrentNote(current);
  scroll.setCurrentNote(current);
  placeNotes();
}

// places the notes and comments on what the window shows in the details pane and the shown diff, and updates the report's note
function placeNotes() {
  const { kind, details: entries, byFile, kept } = notePlacement();
  const isKept = (entry) => entry.note.kept === true;
  details.setVersionNotes(kept === null ? [] : detailsGroups(kept.sets, entries.filter(isKept)), kind, kept?.error ?? null);
  details.setNotes(entries.filter((entry) => !isKept(entry)), kind, noteCount());
  diff.setNotes(state.diffShown === null ? [] : (byFile.get(state.diffShown.change.path) ?? []), noteCount());
  const comments = commentPlacement();
  details.setComments(comments.details, comments.kind, state.editor);
  const shownPath = state.diffShown?.change.path;
  diff.setComments(comments.byFile.get(shownPath) ?? [], state.editor, comments.older.get(shownPath) ?? []);
  if (active('whatChanged')) scroll.setCards(cardsByFile(byFile, comments), noteCount(), state.editor);
  updateReport({});
  revealPendingNote();
  revealPendingComment();
}

// each file's notes, comments and older comments, by path, as the one scroll takes them
function cardsByFile(notes, { byFile: comments, older }) {
  const byFile = new Map();
  const entry = (path) => byFile.get(path) ?? byFile.set(path, { notes: [], comments: [], older: [] }).get(path);
  for (const [path, fileNotes] of notes) entry(path).notes = fileNotes;
  for (const [path, fileComments] of comments) entry(path).comments = fileComments;
  for (const [path, fileOlder] of older) entry(path).older = fileOlder;
  return byFile;
}

// the kept notes go before the walk-through's
function notePlacement() {
  const shown = shownPlace();
  const notes = state.notes === null || shown === null || !active('notes') ? [] : notesOn(state.notes.notes, shown);
  const kept = shownSets(shown);
  return { kind: shown?.kind ?? null, kept, ...notesByPane([...keptNotes(kept?.sets ?? []), ...notes], shownChanges()) };
}

// reads which commits have kept notes while the Notes tool is on; a failure shows its notice once and leaves the marks as they were
async function loadMarks() {
  if (!active('notes')) return;
  try {
    state.noteMarks = await fetchMarks();
  } catch (error) {
    showFailure('marksNotice', fill(state.words.versionNotes.loadFailed, { error: error.message }));
    return;
  }
  showFailure('marksNotice', null);
  showMarks();
  placeNotes();
}

function showMarks() {
  const labels = new Map();
  for (const [commit, mark] of active('notes') ? (state.noteMarks ?? []) : []) {
    const label = markLabel(mark, state.words);
    if (label !== null) labels.set(commit, label);
  }
  timeline.setMarks(labels);
}

// a set kept or pruned makes every commit's sets read again once shown, while the ones read before show until then
function versionNotesChanged() {
  state.keptEvents += 1;
  loadMarks();
}

// the shown commit's kept sets, `{ sets, error }`, while the Notes tool is on and it is marked and compared with its first parent; reads them when
// they're unread or older than the last versionNotes event; null when none show
function shownSets(shown) {
  if (!active('notes') || shown?.kind !== 'commit' || shown.parent !== shown.firstParent || !state.noteMarks?.has(shown.hash)) return null;
  const read = state.keptSets.get(shown.hash) ?? null;
  if (read?.events !== state.keptEvents && state.keptReads.get(shown.hash) !== state.keptEvents) readSets(shown.hash);
  return read;
}

async function readSets(hash) {
  const events = state.keptEvents;
  state.keptReads.set(hash, events);
  let read;
  try {
    read = { sets: parseSets(await bridge.request('versionNotes', { commit: hash }), hash), error: null };
  } catch (error) {
    read = { sets: [], error: error.message };
  }
  if (state.keptReads.get(hash) !== events) return;
  state.keptReads.delete(hash);
  state.keptSets.set(hash, { ...read, events });
  placeNotes();
}

// an image's data URL, read once for the window's life; a failed read is tried again when its card next shows
function loadKeptImage(note) {
  const key = imageKey(note);
  let url = state.imageURLs.get(key);
  if (url === undefined) {
    url = bridge.request('versionNoteImage', { commit: note.commit, set: note.set, name: note.image.name }).then(imageURL);
    url.catch(() => state.imageURLs.delete(key));
    state.imageURLs.set(key, url);
  }
  return url;
}

function noteCount() {
  return state.notes?.notes.length ?? 0;
}

// while What changed is chosen, a note on a listed file shows in its section, which loads first
function revealNote(number) {
  if (!active('whatChanged')) return diff.revealNote(number) || details.revealNote(number);
  const note = state.notes.notes[number - 1];
  if (note.file == null || !isShowing(note, shownPlace(), shownFileOf(note.file))) return details.revealNote(number);
  revealSectionNote(note, null);
  return true;
}

// reports the section of a note on a listed file and reveals its card there, after selecting what `toTarget` gives unless it's null
async function revealSectionNote(note, toTarget) {
  reportSection({ type: 'reveal', key: sectionKey(shownFileOf(note.file)) });
  if (toTarget === null || (await scroll.selectLines(note.file, toTarget))) scroll.revealNote(note.number, note.file);
}

// the change a note's or comment's file names, as isShowing takes it: the diff pane's file, or one the one scroll lists while What changed is chosen
function shownFileOf(path) {
  if (!active('whatChanged')) return state.diffShown?.change ?? null;
  return path == null ? null : scroll.changeOf(path);
}

// a note shown as a target has its card revealed once its diff, its section or the details pane shows it
function revealPendingNote() {
  if (state.noteReveal !== null && revealNote(state.noteReveal)) state.noteReveal = null;
}

// the review's comments on what the window shows, and a new comment's editor in the place of its card; the Website view's margin holds page comments;
// `older` holds the listed files' comments from older versions, without page comments, as `{ comment, from }`
function commentPlacement() {
  const shown = shownPlace();
  const inMargin = (comment) => state.site.open && comment.page != null;
  const comments = active('reviews') ? (state.review?.comments ?? []).filter((comment) => !inMargin(comment)) : [];
  const items = state.editor?.key === null && active('reviews') && !inMargin(state.editor.place) ? [...comments, state.editor.place] : comments;
  const earlier = commentsByPane(olderOnShown().filter((comment) => comment.page == null), shownChanges()).byFile;
  const older = new Map([...earlier].map(([path, fileOlder]) => [path, fileOlder.map((comment) => ({ comment, from: commentFrom(comment) }))]));
  return { kind: shown?.kind ?? null, ...commentsByPane(shown === null ? [] : notesOn(items, shown), shownChanges()), older };
}

function olderOnShown() {
  if (!active('reviews') || state.review === null) return [];
  return olderComments(state.review.comments, shownPlace(), { head: state.head, parentsOf: (hash) => state.byHash.get(hash)?.parents });
}

function commentFrom(comment) {
  return fromText(comment, (hash) => state.byHash.get(hash)?.subject, state.words);
}

// a comment written on the working tree keeps the HEAD it was written on, which tells the versions made after it
function withHead(fields) {
  return fields.uncommitted === true && state.head !== null ? { ...fields, head: state.head } : fields;
}

// opens the editor on the mark of the acted file view, selected text or cells, with its screenshot, else on the selected lines of the diff pane's file
// or the reported section's, or on the file without them; while the Website view shows, on a side's selection or page
async function addComment() {
  if (state.site.open) {
    await commentOnSite();
    return;
  }
  flushSelection();
  const refusal = addRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const { change, file, rows } = actedSelection();
  const mark = actedMark();
  const result = commentFromSelection(shownPlace(), change, file, mark === null ? rows : NO_ROWS, state.words);
  if (result.refused !== undefined) {
    showNotice(result.refused);
    return;
  }
  if (mark === null) {
    openEditor(result.fields);
    return;
  }
  const selected = markFields(mark, file);
  if (selected.refused !== undefined) {
    showNotice(selected.refused);
    return;
  }
  const shot = await takeScreenshot('page', mark.rect);
  if (refusedLate(shot)) return;
  clearActedMark();
  openEditor({ ...result.fields, ...selected.fields, ...shot.fields }, shot.failure);
}

// a mark's comment fields by its view's kind: a prose or Word view's selected runs, a units view's, or a table view's cells
function markFields(mark, file) {
  if (mark.kind === 'cells') return cellFields(mark.view, file, mark.cells, state.words);
  if (UNIT_VIEWS.has(mark.view.kind)) return unitSelectionFields(mark.view, file, mark.runs, state.words);
  return selectionFields(mark.view.prose.items, file, mark.runs, state.words, { word: mark.view.kind === 'word' });
}

// opens the editor on a unit a file view offers Comment on, a table's sheet, a setting, a notebook cell, a slide or a PDF page, with its screenshot
async function commentOnUnit(unit, shown) {
  const refusal = addRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const result = commentFromSelection(shownPlace(), shown.change, null, NO_ROWS, state.words);
  if (result.refused !== undefined) {
    showNotice(result.refused);
    return;
  }
  const { fields } = unit.sheet !== undefined ? sheetFields(shown.view, unit.sheet) : unitFields(shown.view, shown.file, unit.at);
  const shot = await takeScreenshot('page', unit.rect);
  if (refusedLate(shot)) return;
  openEditor({ ...result.fields, ...fields, ...shot.fields }, shot.failure);
}

// adds a change's Undo this or Keep this draft at once, with its screenshot, as the current comment
async function addChangeDraft(acted, shown) {
  const refusal = addRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const result = commentFromSelection(shownPlace(), shown.change, null, NO_ROWS, state.words);
  const draft = result.refused === undefined ? viewChangeDraft(acted, shown) : result;
  if (draft.refused !== undefined) {
    showNotice(draft.refused);
    return;
  }
  const shot = await takeScreenshot('page', acted.rect);
  if (refusedLate(shot)) return;
  state.review = addDraft(state.review, withHead({ ...result.fields, ...draft.fields, ...shot.fields }), draft.text, newId);
  state.currentComment = state.review.comments.at(-1).key;
  showNotice(shot.failure, { failure: shot.failure !== '' });
  showReview();
}

// a change's draft by its view's kind: a table's cells or rows, a setting, or a prose or Word view's change
function viewChangeDraft({ sheet, at, change, action }, shown) {
  if (shown.view.kind === 'table') return tableChangeDraft(shown.view, shown.file, { sheet, at, change }, action, state.words);
  if (shown.view.kind === 'settings') return settingDraft(shown.view, shown.file, at, action, state.words);
  return changeDraft(shown.view.prose.items, shown.file, at, change, action, state.words, { word: shown.view.kind === 'word' });
}

// a screenshot of the page or a preview side around `rect` while Screenshots is on: the comment's field, or the notice that it failed
async function takeScreenshot(view, rect) {
  if (!active('screenshots')) return { fields: {}, failure: '' };
  try {
    const { path } = await bridge.request('screenshot', { view, rect });
    return { fields: { screenshot: path }, failure: '' };
  } catch (error) {
    return { fields: {}, failure: fill(state.words.review.screenshotFailed, { error: error.message }) };
  }
}

// an editor opened while the screenshot was taken refuses the comment, whose screenshot goes
function refusedLate(shot) {
  const refusal = addRefusal(state.review, state.editor);
  if (refusal === null) return false;
  discardScreenshots([shot.fields]);
  showNotice(refusal);
  return true;
}

// Comment and ⇧⌘K in the Website view comment on the latest selection on a side, else on the shown side's page
function commentOnSite() {
  const view = state.site;
  const shownSide = view.layout === 'single' && view.shown?.sides?.before != null ? view.shownSide : 'after';
  const { previewSide, mark } = commentMark(view.selections, shownSide);
  return siteComment(mark, previewSide);
}

// opens the editor in a side's margin on a mark, with its element's lines when the side's file reads, and its screenshot; no mark comments on the page
// the margin stays while the comment is made, so the sides keep their layout for the screenshot; a pin the page drew itself is replaced by the side's pins
async function siteComment(mark, previewSide, { pinned = false } = {}) {
  const view = state.site;
  view.commenting = true;
  try {
    await makeSiteComment(mark, previewSide);
  } finally {
    view.commenting = false;
    if (pinned) view.pinsSent[previewSide] = null;
    showSite();
  }
}

async function makeSiteComment(mark, previewSide) {
  const refusal = addRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const view = state.site;
  const placed = placeFields(shownPlace(), state.words);
  if (placed.refused !== undefined) {
    showNotice(placed.refused);
    return;
  }
  const place = view.shown?.state === 'shown' ? shownPage(previewSide) : null;
  const page = view.current[previewSide]?.split('#', 1)[0] ?? null;
  const read = mark === null || place?.file === undefined ? { source: null, failure: '' } : await readPage(view.shown.sides[previewSide], place.file);
  const result = pageCommentFields({ previewSide, page, place, mark, source: read.source, words: state.words });
  if (result.refused !== undefined) {
    showNotice(result.refused);
    return;
  }
  // a version without the page's picture shows nothing to take
  const shot = sidePicture(previewSide)?.picture === null ? { fields: {}, failure: '' } : await takeScreenshot(previewSide, mark?.rect ?? WHOLE_VIEW);
  if (refusedLate(shot)) return;
  openEditor({ ...placed.fields, ...result.fields, ...shot.fields }, [read.failure, shot.failure].filter((text) => text !== '').join(' '));
}

// a side's page as its comments know it
function shownPage(side) {
  const { shown, files, current } = state.site;
  const version = shown?.sides?.[side] ?? null;
  return version === null ? null : sidePage({ file: files[side], address: current[side], live: version.origin !== undefined, picture: isPicture(version) });
}

// whether a side shows a version's pictures, which have no elements to find pins on
function showsPicture(side) {
  const version = state.site.shown?.sides?.[side] ?? null;
  return version !== null && isPicture(version);
}

// a side's page source, at its commit or in the working tree, or null with the notice that its lines can't be named
async function readPage(side, file) {
  const unread = (error) => ({ source: null, failure: fill(state.words.site.linesUnread, { error }) });
  try {
    const source = pageSource(await bridge.request('content', side.hash === null ? { path: file } : { hash: side.hash, path: file }));
    return source === null ? unread(state.words.site.sourceUnread) : { source, failure: '' };
  } catch (error) {
    return unread(error.message);
  }
}

// deletes the screenshots and pictures of comments that go
function discardScreenshots(comments) {
  discardFiles(screenshotPaths(comments));
}

// deletes files of the screenshots folder; a failure is only logged, since the window's close deletes what's left
function discardFiles(paths) {
  if (paths.length === 0) return;
  for (const path of paths) state.pictureURLs.delete(path);
  bridge.request('discardScreenshots', { paths }).catch((error) => console.error(`Screenshots weren't deleted: ${error.message}`));
}

// closes the open editor without saving: the pictures written in it go, and a new comment's screenshot with them
function discardEditor() {
  const { editor } = state;
  if (editor === null) return;
  pictureMarker.close();
  const before = editor.place.picture ?? null;
  discardFiles([...(editor.key === null ? screenshotPaths([editor.place]) : []), ...editorDiscards({ before, after: before, written: editor.written })]);
  state.editor = null;
}

// opens the editor on a changed file, which the files pane selects as a click does
function commentOnFile(path) {
  const refusal = addRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const change = shownChanges()?.find((candidate) => candidate.path === path) ?? null;
  const result = commentFromSelection(shownPlace(), change, null, { positions: [], column: null }, state.words);
  if (result.refused !== undefined) {
    showNotice(result.refused);
    return;
  }
  files.select(path);
  openEditor(result.fields);
}

// while What changed is chosen, the editor's file's section is the reported one, and loads to show it, unless the Website view's margin holds the
// editor; `failure` is a notice of what went wrong
function openEditor(fields, failure = '') {
  showNotice(failure, { failure: failure !== '' });
  discardEditor();
  // the editor's place stands in for the card of the comment it writes
  const place = { key: null, number: null, ...withHead(fields), text: '', reply: null };
  state.editor = { key: null, place, text: '', caret: { start: 0, end: 0 }, focused: true, picture: null, written: [], busy: null };
  showReview();
  const change = active('whatChanged') && !(state.site.open && fields.page != null) ? shownFileOf(fields.file) : null;
  if (change === null) return;
  reportSection({ type: 'editor', key: sectionKey(change) });
  scroll.revealComment(null, fields.file);
}

function editComment(key) {
  const refusal = editRefusal(state.editor, key);
  if (refusal !== null) {
    showNotice(refusal);
    return;
  }
  const draft = state.review.comments.find((comment) => comment.key === key);
  const end = draft.text.length;
  discardEditor();
  const editor = { key, place: draft, text: draft.text, caret: { start: end, end }, focused: true, picture: draft.picture ?? null, written: [], busy: null };
  Object.assign(state, { currentComment: key, editor });
  showReview();
}

// a draft's editor keeps its card's place; a new comment's adds a draft there; a new mark's outlined copy is written first, and the files the
// comment doesn't hold go
async function saveComment(text) {
  showFailure('markFailure', null);
  if (needsOutline(state.editor.picture) && !(await outlinePicture())) return;
  const { key, place, picture, written } = state.editor;
  state.review =
    key === null
      ? addDraft(state.review, picture === null ? place : { ...place, picture }, text, newId)
      : updateDraft(state.review, key, text, picture);
  Object.assign(state, { currentComment: key ?? state.review.comments.at(-1).key, editor: null });
  discardFiles(editorDiscards({ before: place.picture ?? null, after: picture, written }));
  showReview();
}

// writes the outlined copy of the editor's picture; false when it failed, which keeps the editor open, or when the editor closed meanwhile
async function outlinePicture() {
  const { source, rect } = state.editor.picture;
  const editor = changeEditor({ busy: 'saving' });
  let path;
  try {
    ({ path } = await bridge.request('markPicture', { path: source, rect }));
  } catch (error) {
    if (state.editor !== editor) return false;
    changeEditor({ busy: null });
    showFailure('markFailure', fill(state.words.review.markNotSaved, { error: error.message }));
    return false;
  }
  if (state.editor !== editor) {
    discardFiles([path]);
    return false;
  }
  changeEditor({ picture: withOutline(editor.picture, path), written: [...editor.written, path], busy: null });
  return true;
}

function closeEditor() {
  discardEditor();
  showReview();
}

// a new object for the editor and its place, by which the panes and the margin tell that it is to be drawn again
function changeEditor(changes) {
  const { editor } = state;
  state.editor = { ...editor, ...changes, place: { ...editor.place } };
  showReview();
  return state.editor;
}

function choosePicture() {
  showNotice('');
  addPicture(() => bridge.request('choosePicture', {}));
}

function pastePicture(file) {
  showNotice('');
  addPictureFile(file);
}

function addPictureFile(file) {
  if (file.size > MAX_PICTURE_BYTES && state.editor.busy === null) {
    showNotice(state.words.review.pictureTooLarge, { failure: true });
    return;
  }
  addPicture(async () => bridge.request('importPicture', { content: await base64Of(file) }));
}

// adds the picture `request` replies with to the open editor, in place of its own; one that comes after the editor closed goes
async function addPicture(request) {
  if (state.editor.busy !== null) {
    showNotice(state.words.review.pictureBusy);
    return;
  }
  const editor = changeEditor({ busy: 'adding' });
  let reply;
  try {
    reply = await request();
  } catch (error) {
    if (state.editor !== editor) return;
    changeEditor({ busy: null, focused: true });
    const text = PICTURE_REFUSALS.has(error.code) ? error.message : fill(state.words.review.pictureNotAdded, { error: error.message });
    showNotice(text, { failure: true });
    return;
  }
  if (state.editor !== editor) {
    if (reply.cancelled !== true) discardFiles([reply.path]);
    return;
  }
  if (reply.cancelled === true) {
    changeEditor({ busy: null, focused: true });
    return;
  }
  if (notice.textContent === state.words.review.pictureBusy) showNotice('');
  state.pictureURLs.set(reply.path, `data:image/png;base64,${reply.content}`);
  changeEditor({ picture: addedPicture(reply), written: [...editor.written, reply.path], busy: null, focused: true });
  document.querySelector('.comment-editor')?.scrollIntoView({ block: 'nearest' });
}

function base64Of(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.addEventListener('load', () => resolve(reader.result.slice(reader.result.indexOf(',') + 1)));
    reader.addEventListener('error', () => reject(reader.error));
    reader.readAsDataURL(file);
  });
}

// opens the marker on the editor's picture; a mark drawn the same changes nothing
function markPicture() {
  const { editor } = state;
  const { picture } = editor;
  pictureMarker.open({
    url: state.pictureURLs.get(picture.source),
    picture,
    alt: pictureAlt(picture, state.words),
    words: state.words,
    onDone: (rect) => {
      const marked = withMark(picture, rect);
      if (state.editor === editor && marked !== picture) changeEditor({ picture: marked });
    },
  });
}

// a card's picture at full size, with its mark
function openPicture(key) {
  const { picture } = state.review.comments.find((comment) => comment.key === key);
  const mark = picture.rect === null ? null : markBox(picture.rect, picture);
  imageViewer.open(state.pictureURLs.get(picture.source), pictureAlt(picture, state.words), mark);
}

// whether the open editor is on screen, not on a place the window doesn't show
function editorShown() {
  const node = document.querySelector('.comment-editor');
  return node !== null && node.getClientRects().length > 0;
}

// dropped files give a picture to the shown editor, or to the one Comment opens, whose refusal shows and leaves the files unread
async function dropPicture(files) {
  if (!active('reviews')) {
    showNotice(state.words.review.reviewsOff);
    return;
  }
  if (files.length === 0) {
    showNotice(state.words.review.noFileDropped, { failure: true });
    return;
  }
  if (editorShown()) {
    showNotice('');
  } else {
    const before = state.editor;
    await addComment();
    if (state.editor === null || state.editor === before) return;
  }
  if (files.length > 1) showNotice(state.words.review.onePicture);
  addPictureFile(files[0]);
}

// the editor's text, caret and focus, which redraws restore; a removed editor's last report is ignored
function editorInput(change, editor) {
  if (editor !== state.editor) return;
  Object.assign(state.editor, change);
  showReviewBar();
  reportReview();
}

// a deleted current comment hands over to the next in step order, or none
function deleteComment(key) {
  const order = stepOrder(state.review);
  const next = order[order.indexOf(key) + 1] ?? null;
  discardScreenshots(state.review.comments.filter((comment) => comment.key === key));
  state.review = deleteDraft(state.review, key);
  if (state.currentComment === key) state.currentComment = next;
  showReview();
}

// a clicked card's comment is in view already; in the Website view, its side scrolls to its pin
function pickComment(key) {
  Object.assign(state, { currentComment: key, commentReveal: null });
  state.site.reveal = state.site.open ? key : null;
  showReview();
}

// with no current comment, the next is the first in step order and the previous the last
function stepComment(step) {
  if (state.review === null) {
    showNotice(NO_COMMENTS);
    return;
  }
  const order = stepOrder(state.review);
  const at = order.indexOf(state.currentComment);
  const index = at === -1 ? (step > 0 ? 0 : order.length - 1) : at + step;
  if (index >= 0 && index < order.length) goToComment(order[index]);
}

function goToComment(key) {
  if (key === null) return;
  const hadRange = state.range !== null;
  if (showComment(key)) loadTarget(hadRange);
}

// makes a comment current and shows its place as showNote does, its card revealed once it shows; true when that needs a navigation's loads
// with Website preview on, a page comment opens the Website view at its page once its place shows, unless neither its site's server nor pictures
// show that place
function showComment(key) {
  const comment = state.review.comments.find((candidate) => candidate.key === key);
  const live = comment.file != null || isOnLivePlace(comment, newestVersion(), takesPictures() ? state.pictures.kept : undefined);
  const onPage = comment.page != null && active('sitePreview') && live;
  // closed first, so the card is revealed where it shows then
  if ((comment.file != null || comment.page != null) && !onPage) closeSite();
  Object.assign(state, { currentComment: key, commentReveal: key });
  showNotice('');
  showReview();
  const loads = showCommentPlace(comment, onPage);
  if (onPage) {
    state.site.reveal = key;
    openSite({ comment: key });
  }
  return loads;
}

// shows a comment's place, and its file unless the Website view shows the comment; true when that needs a navigation's loads
function showCommentPlace(comment, onPage) {
  const showing = onPage ? notesOn([comment], shownPlace()).length > 0 : isShowing(comment, shownPlace(), shownFileOf(comment.file));
  if (showing) return false;
  // the comment's place and file apply as a target; its lines are selected where its card is, once the diff shows it
  const target = { commit: comment.commit, uncommitted: comment.uncommitted, base: comment.base, file: comment.file };
  if (keepsRange(target, { range: state.range, isLoaded: (hash) => state.byHash.has(hash) })) {
    state.target = target;
    navigate();
    return false;
  }
  return applyTarget(target);
}

function revealPendingComment() {
  const comment = state.review?.comments.find((candidate) => candidate.key === state.commentReveal);
  if (comment === undefined) state.commentReveal = null;
  else if (revealComment(comment)) state.commentReveal = null;
}

// selects the lines where a comment's card sits in the shown diff or its section, in place or moved, and scrolls to the card; false when no pane shows it
function revealComment(comment) {
  if (state.site.open && comment.page != null) {
    site.revealComment(comment.key);
    return true;
  }
  const change = shownFileOf(comment.file);
  if (comment.file == null || !isShowing(comment, shownPlace(), change)) return details.revealComment(comment.key);
  if (!active('whatChanged')) {
    diff.select(commentSelection(comment, state.diffShown));
    return diff.revealComment(comment.key);
  }
  reportSection({ type: 'reveal', key: sectionKey(change) });
  scroll.selectLines(comment.file, (shown) => commentSelection(comment, shown)).then((shows) => {
    if (shows) scroll.revealComment(comment.key, comment.file);
  });
  return true;
}

// the diff view's target for a comment's lines where its card sits in a shown diff, in place or moved, else null; a prose view marks a quote instead
function commentSelection(comment, shown) {
  const { file, result } = shown;
  if (shown.view?.kind === 'prose' && comment.quote != null) return null;
  const located = comment.lines !== undefined && (result.state === 'text' || result.state === 'large') ? locateComment(file, comment) : null;
  const lines = located?.state === 'inPlace' || located?.state === 'moved' ? located.lines : null;
  return lines === null ? null : lineSelection(shown, lines);
}

async function sendReview() {
  await deliverDrafts((groups) => groups);
}

// copies the drafts of a session whose send failed, and opens it
async function copyToSession(session) {
  const results = await deliverDrafts((groups) => groups.filter((group) => group.session === session).map((group) => ({ ...group, by: 'copy' })));
  if (results?.length === 0) showNotice(state.words.review.noneForSession);
}

// delivers the drafts of the destinations `choose` keeps in turn, once it's known where they go; a destination that fails keeps its drafts
// returns the results, or null when nothing was tried
async function deliverDrafts(choose) {
  const refusal = sendRefusal(state.review, state.editor);
  if (refusal !== null) {
    showNotice(refusal);
    return null;
  }
  if (state.reviewBusy) return null;
  state.reviewBusy = true;
  const results = [];
  let waits = false;
  try {
    if (!(await readSessions())) return null;
    const id = state.review?.id;
    state.sending = choose(draftDestinations());
    showReviewBar();
    const planned = deliveries(state.sending);
    waits = planned.waits;
    for (const destination of planned.steps) {
      const result = state.review?.id === id ? await deliverTo(destination) : null;
      if (result !== null) results.push(result);
      showReview();
    }
  } finally {
    Object.assign(state, { reviewBusy: false, sending: null });
  }
  showSent(results, waits);
  showReview();
  if (results.some(({ session, error }) => session !== null && error === null)) readCommitReplies(notice.textContent);
  return results;
}

// numbers a destination's drafts after the sent comments, then sends them, or copies them and opens the session; drafts written or deleted
// meanwhile keep their state; null when none are left
async function deliverTo({ session, keys, by }) {
  const { review: numbered, sent } = numberDrafts(state.review, keys);
  if (sent.length === 0) return null;
  const chosen = numbered.comments.filter((comment) => sent.includes(comment.number)).sort((a, b) => a.number - b.number);
  const comments = session === null ? chosen : chosen.map((comment) => ({ ...comment, session }));
  const screenshots = session !== null && by === 'send' && comments.some(({ screenshot }) => screenshot != null);
  const { messageInstructions: instructions } = state.tools;
  const options = { review: numbered.id, instructions, subjects: commitSubjects(), cloud: true, attached: by === 'copy' };
  const message = session === null ? null : reviewMessage(comments, options);
  const result = { session, by, count: sent.length, error: null, then: null, screenshots, unstored: null, noun: null, unopened: null };
  try {
    if (session === null) await bridge.request('sendReview', { review: reviewParams(numbered), sent, drafts: unsentCount(numbered, state.editor) });
    else if (by === 'copy') await bridge.request('copyText', { text: message.text });
    else await bridge.request('sendToCloud', { session, message: message.text });
  } catch (error) {
    const then = session === null || by === 'copy' ? null : afterFailure(error.code);
    if (then === 'refuse') state.refusedSessions.add(session);
    return { ...result, error: error.message, then };
  }
  carryNumbered(numbered.id, comments);
  if (session === null) return result;
  const unstored = await storeReview();
  if (by === 'send') return { ...result, unstored };
  return { ...result, unstored, noun: message.noun, attachments: message.attachments, unopened: await requestSession(session) };
}

// stores the review without a Send, so agents on this Mac see which comments went to a session; the error's message when it failed
async function storeReview() {
  const params = { review: reviewParams(state.review), drafts: unsentCount(state.review, state.editor) };
  state.reviewReported = JSON.stringify(params);
  try {
    await bridge.request('setReview', params);
    return null;
  } catch (error) {
    return error.message;
  }
}

function showSent(results, waits) {
  const sent = sendNotice(results, state.words, { waits });
  if (sent === null) return;
  const texts = state.words.review;
  const copied = results.find(({ noun }) => noun !== null);
  const actions = {
    copySentence: () => ({ title: 'Copy', run: copyCheckComments }),
    openSession: () => ({ title: texts.openSession, run: () => openSession(sent.session) }),
    copyAndOpen: () => ({ title: texts.copyAndOpen, run: () => copyToSession(sent.session) }),
    copyAttachments: () => attachmentsAction(copied),
  };
  showNotice(sent.text, { failure: sent.failure, action: actions[sent.action]?.() ?? null });
}

// the notice's action copying a message's attached files; null when it has none
function attachmentsAction({ attachments, noun }) {
  if (noun === null) return null;
  return { title: state.words.review[ATTACHMENT_WORDS[noun].action], run: () => copyAttachments({ attachments, noun }) };
}

async function openSession(session) {
  const error = await requestSession(session);
  if (error !== null) showNotice(fill(state.words.review.sessionNotOpened, { error }), { failure: true });
}

// opens a session in the browser; the error's message when it failed
async function requestSession(session) {
  try {
    await bridge.request('openCloudSession', { session });
    return null;
  } catch (error) {
    return error.message;
  }
}

function commitSubjects() {
  return new Map([...state.byHash].map(([hash, commit]) => [hash, commit.subject]));
}

// Copy as message numbers the drafts as Send Review does and stores them, without a Send, then copies the message for its comments
async function copyMessage() {
  const copy = messageComments(state.review, state.editor);
  if (copy.refusal !== undefined) {
    showNotice(copy.refusal);
    return;
  }
  if (state.reviewBusy) return;
  state.reviewBusy = true;
  try {
    if (copy.numbered) {
      try {
        await bridge.request('setReview', { review: reviewParams(copy.review), drafts: unsentCount(copy.review, state.editor) });
      } catch (error) {
        showNotice(`Your comments couldn't be numbered: ${error.message}`, { failure: true });
        return;
      }
      carryNumbered(copy.review.id, copy.comments);
      showReview();
    }
    const { messageInstructions: instructions } = state.tools;
    const message = reviewMessage(copy.comments, { review: copy.review.id, instructions, subjects: commitSubjects() });
    try {
      await bridge.request('copyText', { text: message.text });
    } catch (error) {
      showNotice(`The message couldn't be copied: ${error.message}`, { failure: true });
      return;
    }
    showNotice(fill(state.words.review.messageCopied, { count: copy.comments.length }), { action: attachmentsAction(message) });
  } finally {
    state.reviewBusy = false;
    if (copy.numbered) readCommitReplies(notice.textContent);
  }
}

// the numbered comments replace their drafts while the review is still open; drafts written or deleted meanwhile keep their state
// the review keeps when its first comments were numbered, for reading the commits that reply to them
function carryNumbered(id, comments) {
  const carried = new Map(comments.map((comment) => [comment.key, comment]));
  if (state.review?.id === id) {
    const numbered = state.review.comments.map((comment) => carried.get(comment.key) ?? comment);
    state.review = { ...state.review, numberedAt: state.review.numberedAt ?? Date.now(), comments: numbered };
  }
  if (carried.has(state.editor?.key)) discardEditor();
}

// copies a message's attached files, `noun` naming what they are
async function copyAttachments({ attachments, noun }) {
  try {
    const { count } = await bridge.request('copyScreenshots', { paths: attachments });
    showNotice(fill(state.words.review[ATTACHMENT_WORDS[noun].copied], { count }));
  } catch (error) {
    showNotice(error.code === 'screenshotsGone' ? error.message : `The ${noun} couldn't be copied: ${error.message}`, { failure: true });
  }
}

async function copyCheckComments() {
  try {
    await bridge.request('copyText', { text: CHECK_COMMENTS });
  } catch (error) {
    showNotice(`The sentence couldn't be copied: ${error.message}`, { failure: true });
  }
}

function closeReview() {
  if (unsentCount(state.review, state.editor) === 0) {
    endReview();
    return;
  }
  state.confirmingClose = true;
  showReviewBar();
}

function endReview() {
  discardScreenshots(state.review?.comments ?? []);
  discardEditor();
  state.review = null;
  showFailure('commitRepliesFailure', null);
  showReview();
}

// takes the replies the app holds
async function takeReplies() {
  let batches;
  try {
    ({ replies: batches } = await bridge.request('takeReplies'));
  } catch (error) {
    showNotice(`Your agent's replies couldn't be read: ${error.message}`, { failure: true });
    return;
  }
  receiveReplies(batches);
}

// takes the replies in commits while a sent comment has none, each commit once; their notice follows `result`, the notice of the action before the read
async function readCommitReplies(result = '') {
  const params = repliesParams(state.review);
  if (params === null) return;
  const { id } = state.review;
  let commits;
  try {
    commits = await fetchCommitReplies(params);
  } catch (error) {
    if (state.review?.id === id) showFailure('commitRepliesFailure', `Your agent's replies couldn't be read: ${error.message}`);
    return;
  }
  if (state.review?.id !== id) return;
  showFailure('commitRepliesFailure', null);
  const applied = state.review.appliedCommits ?? [];
  const { batches, hashes } = newReplies(state.review, commits, applied);
  if (batches.length === 0) return;
  state.review = { ...state.review, appliedCommits: [...applied, ...hashes] };
  receiveReplies(batches, result);
}

// applies the replies, or with Reviews off, adds them to the replies an offer holds
function receiveReplies(batches, result = '') {
  if (batches.length > 0 && !active('reviews')) {
    const held = [...(state.offer?.kind === 'replies' ? state.offer.batches : []), ...batches];
    offer({ kind: 'replies', arrived: 'replies', tool: 'reviews', batches: held, apply: () => applyReplyBatches(held) });
    return;
  }
  applyReplyBatches(batches, result);
}

// applies each batch in the order it arrived; the notice follows `result` while the footer still shows it
function applyReplyBatches(batches, result = '') {
  const outcomes = batches.map((batch) => {
    const outcome = applyReplies(state.review, batch);
    state.review = outcome.review;
    return outcome;
  });
  const text = repliesNotice(outcomes);
  if (text !== '' && result !== '' && notice.textContent === result) extendNotice(text);
  else if (text !== '') showNotice(text);
  showReview();
}

// the bar, the cards' highlight, the cards and the app's copy follow the review, its current comment and the editor
function showReview() {
  if (state.review === null) Object.assign(state, { currentComment: null, commentReveal: null, confirmingClose: false });
  showReviewBar();
  details.setCurrentComment(state.currentComment);
  diff.setCurrentComment(state.currentComment);
  scroll.setCurrentComment(state.currentComment);
  placeNotes();
  showSite();
  reportReview();
}

function showReviewBar() {
  const { review } = state;
  // a session that left the drafts' destinations counts as joining them when it comes back
  if (unreadVersions().length === 0) state.claude.sessions = state.claude.sessions.intersection(draftSessions());
  if (review === null || !active('reviews')) {
    reviewBar.hide();
    return;
  }
  const unsent = unsentCount(review, state.editor);
  if (unsent === 0) state.confirmingClose = false;
  const order = stepOrder(review);
  const at = order.indexOf(state.currentComment);
  const counts = reviewCounts(review);
  const confirming = state.confirmingClose ? unsent : null;
  const copyable = counts.drafts > 0 || counts.sent > counts.addressed + counts.answered;
  // after a failed read, the next one is Send's
  if (destinationsUnread() && state.sessionsFailure === null) readSessions();
  const enabled = counts.drafts > 0 && state.sending === null && state.sessionRead === null;
  const send = { ...sendLabel(state.sending ?? draftDestinations(), state.words), enabled };
  reviewBar.show({ position: at === -1 ? null : at + 1, count: order.length, countsText: countsText(counts), send, copyable, confirming });
}

function sendsToCloud() {
  return active('reviews') && active('cloudSend');
}

function unreadVersions() {
  return sendsToCloud() ? versionsToRead(state.review, state.cloudSessions) : [];
}

// where the drafts go, and how; no session is named until every draft's version is read
function draftDestinations() {
  const { cloudSessions: sessions, finishedVersions: finished, refusedSessions: refused, claude } = state;
  const groups = destinations(state.review, { sessions, finished, refused, on: sendsToCloud() && unreadVersions().length === 0 });
  return withDelivery(groups, state.review, claude);
}

// whether a draft's version is unread, or a session joined the drafts' destinations since `claude` was last looked for
function destinationsUnread() {
  return unreadVersions().length > 0 || !draftSessions().isSubsetOf(state.claude.sessions);
}

function draftSessions() {
  return new Set(draftDestinations().map(({ session }) => session).filter((session) => session !== null));
}

// reads the sessions of the drafts' versions and looks for `claude`, joining a read that runs; false when it failed, which its notice says
function readSessions() {
  state.sessionRead ??= readUnreadSessions().finally(() => {
    state.sessionRead = null;
    showReviewBar();
  });
  return state.sessionRead;
}

async function readUnreadSessions() {
  showFailure('sessionsFailure', null);
  try {
    // drafts written meanwhile can add versions and sessions
    while (destinationsUnread()) {
      const unread = unreadVersions();
      if (unread.length > 0) {
        await Promise.all(unread.map(readSession));
      } else {
        const sessions = draftSessions();
        state.claude = { found: (await bridge.request('claudeCommand')).found, sessions };
      }
    }
    return true;
  } catch (error) {
    showFailure('sessionsFailure', fill(state.words.review.destinationsUnread, { error: error.message }));
    return false;
  }
}

// a version Heres kept isn't a session's
async function readSession(hash) {
  const isKept = state.byHash.get(hash)?.kept !== undefined;
  state.cloudSessions.set(hash, isKept ? null : sessionOf(parseCommit(await bridge.request('commit', { hash }))));
}

async function reportReview() {
  const params = { review: reviewParams(state.review), drafts: unsentCount(state.review, state.editor) };
  const key = JSON.stringify(params);
  if (key === state.reviewReported) return;
  state.reviewReported = key;
  try {
    await shareReview(params);
    if (state.reviewShareFailure !== null && notice.textContent === state.reviewShareFailure) showNotice('');
    state.reviewShareFailure = null;
  } catch (error) {
    state.reviewShareFailure = `Your review couldn't be shared with agents: ${error.message}`;
    showNotice(state.reviewShareFailure, { failure: true });
  }
}

// a version 4 UUID in uppercase, as Swift's uuidString writes it, from getRandomValues, which pages outside a secure context have too
function newId() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('').toUpperCase();
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

// what the window shows, as notes.js takes it: the selected commit against a parent, the uncommitted changes or the open range; null without a commit
function shownPlace() {
  if (state.view === 'uncommitted') return { kind: 'uncommitted' };
  if (state.view === 'range') return { kind: 'range', base: state.range.base, head: state.range.head };
  const commit = state.selected;
  if (commit === null || commit.hash !== state.report.commit) return null;
  return { kind: 'commit', hash: commit.hash, parent: state.report.parent, firstParent: commit.parents[0] ?? 'empty' };
}

// the changes the files pane lists for what the window shows, or null while they load or after they failed to
function shownChanges() {
  if (state.view === 'uncommitted') return state.uncommittedError === null ? (state.uncommitted?.changes ?? null) : null;
  if (state.view === 'range') return state.rangeError === null ? (state.rangeLoad?.changes ?? null) : null;
  return state.changes;
}

// runs on the loaded history; widening the scope reloads, and the reload runs it again
function navigate() {
  const target = state.target;
  const scope = active('timeline') ? 'all' : state.scope;
  const step = navigationStep(target.commit, { isLoaded: (hash) => state.byHash.has(hash), scope, isFilteredOut });
  if (step.kind === 'widen') {
    state.scope = 'all';
    scopeSelect.value = 'all';
    load();
    saveScope();
    return;
  }
  state.target = null;
  // kept until the target file's diff shows
  state.lineTarget = step.kind === 'missing' || target.lines === undefined ? null : { commit: target.commit, base: null, file: target.file, lines: target.lines };
  if (step.kind === 'missing') {
    showNotice(fill(state.words.notices.notInHistory, { version: shortHash(target.commit) }));
    return;
  }
  if (step.clearFilter) clearFiltersHiding(target.commit);
  if (state.view !== 'commit') leaveView(target.commit);
  else showCommit(target.commit);
  historyView().focus();
  // supersedes the changes request the selection just made, so the changes shown are the ones preferring the file
  if (target.file !== undefined) loadChanges(state.selected, 0, target.file);
}

async function loadAgentStatus() {
  try {
    state.sessions = await fetchAgentStatus();
    if (state.statusFailure !== null && notice.textContent === state.statusFailure) showNotice('');
    state.statusFailure = null;
  } catch (error) {
    state.sessions = null;
    state.statusFailure = `The agent statuses couldn't be read: ${error.message}`;
    showNotice(state.statusFailure, { failure: true });
  }
  loadActivity();
}

// read while Plain status is on and no session reports a status for the shown folder; a failure shows in the footer once, until a read succeeds
async function loadActivity() {
  if (!active('plainStatus') || (state.sessions ?? []).some((session) => session.worktree === state.root)) {
    state.activity = null;
  } else {
    try {
      state.activity = await fetchActivity();
      if (state.activityFailure !== null && notice.textContent === state.activityFailure) showNotice('');
      state.activityFailure = null;
    } catch (error) {
      state.activity = null;
      if (state.activityFailure === null) {
        state.activityFailure = activityFailed(error);
        showNotice(state.activityFailure, { failure: true });
      }
    }
  }
  showAgentStatus();
}

function activityFailed(error) {
  return `The folder's last change couldn't be read: ${error.message}`;
}

// the overview's rows show the worktrees' states; the toolbar's status and sentence re-render each minute while either shows, for their times
function showAgentStatus() {
  const statuses = worktreeStatuses(state.sessions ?? [], state.worktrees);
  if (state.overview !== null) {
    overview.redraw(overviewContent(statuses));
    drafts.redraw(draftsContent(statuses));
  }
  const badge = showStatus(agentStatus, toolbarStatus(statuses, state.root, Date.now(), {}, state.words), active('status'));
  const plain = plainStatus(statuses, state.root, folderPlaces(), Date.now(), state.words, { lastActivity: state.activity });
  const sentence = showStatus(agentSentence, plain, active('plainStatus'));
  state.activityShown = sentence && plain.state === 'activity';
  showTrackStatuses(statuses);
  if (!badge && !sentence) {
    clearInterval(statusTimer);
    statusTimer = null;
  } else {
    statusTimer ??= setInterval(tickStatus, STATUS_INTERVAL);
  }
}

// the folder's last change is read again each minute while the toolbar says it, so it counts up and hides after the hour
function tickStatus() {
  if (state.activityShown) loadActivity();
  else showAgentStatus();
}

function showStatus(node, status, on) {
  node.hidden = !on || status.hidden;
  node.textContent = status.text;
  node.title = status.title;
  node.dataset.state = status.state ?? '';
  return !node.hidden;
}

function showTrackStatuses(statuses = worktreeStatuses(state.sessions ?? [], state.worktrees)) {
  const shown = active('plainStatus') && active('timeline');
  const folders = state.timeline?.folders ?? new Map();
  timeline.setStatuses(shown ? trackStatuses(statuses, folders, folderPlaces(), state.words) : new Map());
}

function folderPlaces() {
  return new Map(state.worktrees.map(({ path, branch }, at) => [path, folderPlace({ path, branch, main: at === 0 }, state.words)]));
}

// the worktree switcher and the drafts switcher, each while its tool is on and the repository has more than one folder
function showWorktrees({ hidden, options }) {
  worktreeButton.hidden = hidden || !active('worktrees');
  if (worktreeButton.hidden) overview.close();
  worktreeLabel.textContent = options.find((option) => option.current)?.label ?? state.root;
  worktreeButton.title = state.root;
  draftsButton.hidden = hidden || !active('drafts');
  if (draftsButton.hidden) drafts.close();
  drafts.setLabel(folderPlaces().get(state.root) ?? folderName(state.root), state.root);
}

// one load serves both switchers: each shows its rows from the overview whichever popover asked for it
async function loadOverview(reply = bridge.request('worktrees', { full: true })) {
  overview.showLoading();
  drafts.showLoading();
  try {
    state.overview = await fetchOverview(reply);
    const statuses = worktreeStatuses(state.sessions ?? [], state.worktrees);
    overview.show(overviewContent(statuses));
    drafts.show(draftsContent(statuses));
  } catch (error) {
    overview.showError(error.message);
    drafts.showError(error.message);
  }
}

function draftsContent(statuses = worktreeStatuses(state.sessions ?? [], state.worktrees)) {
  const shown = active('plainStatus') ? statuses : new Map();
  return draftRows(state.overview, state.root, Date.now(), state.words, { statuses: shown, layout: active('timeline') ? state.timeline : null });
}

function overviewContent(statuses) {
  const { reviewWork, removeWorktree } = shownControls(state.tools);
  const shown = active('status') ? statuses : new Map();
  const content = overviewRows(state.overview, state.root, Date.now(), { statuses: shown, busy: actionBlocker('remove') }, state.words);
  return { ...content, reviewWork, removeWorktree };
}

// why the action can't run now, or null
function actionBlocker(name) {
  const { actions } = syncStates();
  return actions === null ? "The history hasn't loaded yet." : actions[name].reason;
}

async function removeWorktree({ path, head, agentSession }) {
  const blocker = actionBlocker('remove');
  if (blocker !== null) {
    showNotice(blocker);
    return;
  }
  Object.assign(state, { running: 'remove', actionError: null });
  const busy = syncStates().actions.remove.reason;
  showNotice('');
  showSync();
  let removed = false;
  try {
    ({ removed } = await bridge.request('removeWorktree', { path, head, agentSession }));
  } catch (error) {
    state.actionError = error.message;
  }
  state.running = null;
  showSync();
  if (removed) showNotice(fill(state.words.notices.removedWorktree, { folder: folderName(path) }));
  // an action clicked during the removal left the busy reason, and no result notice replaces it
  else if (notice.textContent === busy) showNotice('');
  reload();
}

function openBranches() {
  Object.assign(state, { tracks: null, tracksError: null });
  showBranches();
  if (active('switch')) loadTracks();
}

async function loadTracks() {
  try {
    state.tracks = await fetchTracks();
    state.tracksError = null;
  } catch (error) {
    Object.assign(state, { tracks: null, tracksError: `The ahead/behind counts couldn't be read: ${error.message}` });
  }
  showBranches();
}

function showBranches() {
  const { actions } = syncStates();
  branches.show({
    head: state.refs?.head ?? { hash: null, ref: null },
    action: actions?.checkout ?? null,
    switching: state.running === 'checkout',
    rows: actions === null ? { local: [], remote: [] } : branchRows({ ...branchFacts(state.tracks), busy: actions.checkout.reason }, state.words),
    countsError: state.tracksError,
    shown: { switching: active('switch'), newBranch: active('newBranch'), pull: active('pull'), branch: shownControls(state.tools).branch },
  });
  newBranch.update({ refs: state.refs?.refs ?? [], busy: actionBlocker('checkout') });
}

function branchFacts(tracks) {
  return { ...state.refs, upstreams: state.upstreams, tracks, remotes: state.remotes, worktrees: state.worktrees, root: state.root };
}

// Repository › Switch Branch… opens the switcher as its button does, or says why the button is hidden
function openSwitcher() {
  if (syncStates().actions === null) showNotice("The history hasn't loaded yet.");
  else if (state.refs.head.hash === null) showNotice(state.words.notices.unbornSwitch);
  else branches.open();
}

function pickBranch(action) {
  if (action.kind === 'showWorktree') showWorktree({ path: action.path }, 'showWorktree');
  else switchBranch(action);
}

// Repository › New Branch… starts a branch at HEAD's commit, as the switcher's New Branch… does, or says why there's none
function newBranchAtHead() {
  if (syncStates().actions === null) showNotice("The history hasn't loaded yet.");
  else if (state.refs.head.hash === null) showNotice(state.words.notices.unbornNewBranch);
  else openNewBranch(state.refs.head.hash);
}

function openNewBranch(hash) {
  const start = newBranchStart({ hash, subject: state.byHash.get(hash)?.subject ?? '', head: state.refs.head });
  newBranch.open({ start, refs: state.refs.refs, busy: actionBlocker('checkout') });
}

// the dialog shows a refusal or git's failure; a switch to the new branch runs as switchBranch, and false means a sheet cancelled it
async function createBranch({ name, start, switchTo }) {
  if (switchTo) return switchBranch({ target: { create: name, start }, pull: false }, { inDialog: true });
  const blocker = actionBlocker('checkout');
  if (blocker !== null) throw new Error(blocker);
  Object.assign(state, { running: 'checkout', actionError: null });
  const busy = syncStates().actions.checkout.reason;
  showNotice('');
  showSync();
  let error = null;
  try {
    await bridge.request('createBranch', { name, start });
  } catch (failure) {
    error = failure.message;
  }
  state.running = null;
  showSync();
  if (error !== null) {
    // an action clicked during the request left the busy reason
    if (notice.textContent === busy) showNotice('');
    throw new Error(error);
  }
  showNotice(fill(state.words.notices.createdBranch, { name, version: shortHash(start) }));
  reload();
  return true;
}

// load() finishes the switch, as it does Fetch and Pull, unless an answer in the app cancelled it; resolves to whether it went ahead
// `inDialog` rejects with a refusal or git's failure for the New Branch dialog to show, in place of the notice and the banner
async function switchBranch({ target, pull, upstream = null }, { inDialog = false } = {}) {
  const blocker = actionBlocker('checkout');
  if (blocker !== null) {
    if (inDialog) throw new Error(blocker);
    showNotice(blocker);
    return false;
  }
  const { head } = state.refs;
  const agentSession = worktreeStatuses(state.sessions ?? [], state.worktrees).has(state.root);
  const carried = state.uncommittedError === null && (state.uncommitted?.changes.length ?? 0) > 0;
  Object.assign(state, { running: 'checkout', actionError: null });
  const busy = syncStates().actions.checkout.reason;
  showNotice('');
  showSync();
  let reply = null;
  let error = null;
  try {
    reply = await bridge.request('switchBranch', { head: { branch: head.ref, commit: head.hash }, target, pull, agentSession });
  } catch (failure) {
    error = failure.message;
  }
  if (reply?.switched === false || (error !== null && inDialog)) {
    state.running = null;
    showSync();
    // an action clicked while the app asked left the busy reason
    if (notice.textContent === busy) showNotice('');
    if (error === null) return false;
    // a failed Bring Changes may have changed the working tree
    reload();
    throw new Error(error);
  }
  state.finished = { name: 'checkout', before: { target, upstream: pull ? upstream : null, carried }, reply, error, auto: false };
  reload();
  return true;
}

// the card's buttons, and the ⋯ buttons of a commit's files
function showVersionActions() {
  details.setActions(cardActions(state.tools, { kind: state.view }, versionGate()));
  const files = state.view === 'commit' && (active('getBack') || active('saveCopy'));
  diff.setFileActions(files);
  scroll.setFileActions(files);
}

function versionGate() {
  const reason = "The history hasn't loaded yet.";
  return syncStates().actions ?? { getBack: { enabled: false, reason }, saveCopy: { enabled: false, reason } };
}

// a file's ⋯ menu on the shown commit, a deleted file taken from the parent its changes are compared with
function showFileActions(change, { x, y }) {
  const place = shownPlace();
  const actions = change === null ? null : fileActions(change, { place, parent: place?.parent }, state.tools, versionGate());
  if (actions !== null) showMenu(fileActionsMenu(actions, state.words), x, y);
}

// the app asks in a sheet first, for a file only when its changes or an agent's session call for it; a cancelled sheet changes nothing
async function getBack(hash, file = null) {
  const blocker = actionBlocker('getBack');
  // without a commit, Get back keeps the files as versions, so only a folder that keeps them gets versions back
  if (blocker !== null || (state.refs.head.hash === null && !state.kept?.on)) {
    showNotice(blocker ?? state.words.versionActions.unborn);
    return;
  }
  const { head } = state.refs;
  // a file's label is the shown commit's, even when the file comes from its parent
  const label = versionLabel(file === null ? state.byHash.get(hash) : state.selected, Date.now(), state.words);
  const agentSession = worktreeStatuses(state.sessions ?? [], state.worktrees).has(state.root);
  const busy = startVersionAction('getBack');
  let reply = null;
  let error = null;
  try {
    const shown = head.hash === null ? null : { branch: head.ref, commit: head.hash };
    const params = { head: shown, source: hash, ...(file !== null && { file }), label, agentSession };
    reply = await bridge.request('getBack', params);
  } catch (failure) {
    error = failure.message;
  }
  state.running = null;
  showSync();
  const result = error === null ? getBackNotice(reply, label, state.words, file) : { text: error, failure: true, action: null };
  if (result === null) {
    // an action clicked while the app asked left the busy reason
    if (notice.textContent === busy) showNotice('');
    return;
  }
  const undo = result.action === null ? null : { title: result.action.title, run: () => undoGetBack(result.action) };
  showNotice(result.text, { failure: result.failure, action: undo });
  reload();
}

// a blocked Undo keeps its button, so it can run once the other action is done
async function undoGetBack(action) {
  const blocker = actionBlocker('getBack');
  if (blocker !== null) {
    showNotice(blocker, { action: { title: action.title, run: () => undoGetBack(action) } });
    return;
  }
  startVersionAction('getBack');
  let outcome;
  try {
    outcome = { reply: await bridge.request('undoGetBack', { undo: action.undo }) };
  } catch (failure) {
    outcome = { error: failure.message };
  }
  state.running = null;
  showSync();
  const result = undoNotice(outcome, state.words, { before: action.before ?? null, now: Date.now() });
  showNotice(result.text, { failure: result.failure });
  reload();
}

// nothing in the folder changes, so nothing reloads
async function saveCopy(hash, file = null, name = null) {
  const blocker = actionBlocker('saveCopy');
  if (blocker !== null) {
    showNotice(blocker);
    return;
  }
  const busy = startVersionAction('saveCopy');
  let reply = null;
  let error = null;
  try {
    const params = file === null ? { commit: hash, name: archiveName(folderName(state.root), hash) } : { commit: hash, file, name };
    reply = await bridge.request('saveCopy', params);
  } catch (failure) {
    error = failure.message;
  }
  state.running = null;
  showSync();
  if (error !== null) {
    showNotice(error, { failure: true });
    return;
  }
  const result = saveNotice(reply, state.words);
  if (result === null) {
    if (notice.textContent === busy) showNotice('');
    return;
  }
  showNotice(result.text, { action: { title: result.action.title, run: () => revealSaved(result.action.saved) } });
}

async function revealSaved(saved) {
  try {
    await bridge.request('revealSaved', { saved });
  } catch (error) {
    showNotice(error.message, { failure: true });
  }
}

// marks the action running, with its busy reason in the notice, and returns that reason
function startVersionAction(name) {
  Object.assign(state, { running: name, actionError: null });
  const busy = syncStates().actions[name].reason;
  showNotice(busy);
  showSync();
  return busy;
}

// the footer button and Repository › Clean Up… open the overlay, unless another action runs
function openCleanup() {
  if (cleanup.isOpen()) return;
  const blocker = actionBlocker('cleanUp');
  if (blocker !== null) {
    showNotice(blocker);
    return;
  }
  loadCleanup();
}

// a reply that arrives once the overlay has closed or reloaded is dropped
async function loadCleanup() {
  const loading = { phase: 'loading' };
  state.cleanup = loading;
  showCleanup();
  let candidates;
  try {
    candidates = await fetchCandidates();
  } catch (error) {
    if (state.cleanup === loading) state.cleanup = { phase: 'failure', error: error.message };
    showCleanup();
    return;
  }
  if (state.cleanup !== loading) return;
  const statuses = worktreeStatuses(state.sessions ?? [], state.worktrees);
  const { header, note, items } = cleanupItems(candidates, state.root, { statuses }, state.words);
  state.cleanup = items.length === 0 ? { phase: 'empty' } : { phase: 'list', header, note, items, candidates, statuses, toggles: [] };
  showCleanup();
}

function showCleanup() {
  const shown = state.cleanup;
  if (shown === null) return;
  const listed = shown.phase === 'list' || shown.phase === 'running';
  cleanup.show(listed ? { ...shown, button: cleanupButton(shown.items, actionBlocker('cleanUp')) } : shown);
}

// the overlay's texts in the window's words: its items as listed and then ticked, and its results' lines
function relabelCleanup() {
  const shown = state.cleanup;
  if (shown?.candidates === undefined) return;
  const listed = cleanupItems(shown.candidates, state.root, { statuses: shown.statuses }, state.words);
  const items = shown.toggles.reduce((current, [id, ticked]) => toggleItem(current, id, ticked), listed.items);
  const lines = shown.reply === undefined ? {} : { lines: cleanupResults(items, shown.reply, state.words).lines };
  state.cleanup = { ...shown, header: listed.header, note: listed.note, items, ...lines };
}

function toggleCleanup(id, ticked) {
  if (state.cleanup?.phase !== 'list') return;
  const { items, toggles } = state.cleanup;
  state.cleanup = { ...state.cleanup, items: toggleItem(items, id, ticked), toggles: [...toggles, [id, ticked]] };
  showCleanup();
}

// the results stay in the overlay, the summary goes to the footer, and the history and overview reload
async function runCleanup() {
  const listed = state.cleanup;
  if (listed?.phase !== 'list' || !cleanupButton(listed.items, actionBlocker('cleanUp')).enabled) return;
  Object.assign(state, { running: 'cleanUp', actionError: null, cleanup: { ...listed, phase: 'running' } });
  const busy = syncStates().actions.cleanUp.reason;
  showNotice('');
  showSync();
  let results = null;
  try {
    const reply = await bridge.request('cleanUp', cleanupRequest(listed.items));
    results = cleanupResults(listed.items, reply, state.words);
    state.cleanup = { ...listed, phase: 'results', lines: results.lines, reply };
  } catch (error) {
    state.cleanup = { phase: 'failure', error: error.message };
  }
  state.running = null;
  showSync();
  if (results !== null) showNotice(results.summary, { failure: results.failure });
  // an action clicked during the cleanup left the busy reason, and no result notice replaces it
  else if (notice.textContent === busy) showNotice('');
  reload();
}

// the changes marks: the other worktrees' from the history load's overview, the page's own from its latest uncommitted reply
function currentChanges() {
  const own = state.uncommittedError === null && state.uncommitted !== null ? state.uncommitted : { head: null, count: 0 };
  return changesOf(state.changesOverview, state.root, { head: own.head, count: own.count });
}

function showChanges() {
  const changes = currentChanges();
  const key = JSON.stringify(changes);
  if (key === state.changesKey) return;
  state.changesKey = key;
  if (active('timeline')) showTimeline();
  else log.setChanges(changes);
  if (state.view === 'commit' && state.details !== null && state.details.hash === selectedHash()) showDetails();
}

// shows `text` in the footer, red when it reports a failure, in full in its tooltip; an empty text clears it, back to the modes' failure if any
// `action`, { title, run }, puts a button beside it until the next notice
function showNotice(text, { failure = false, action = null } = {}) {
  if (text === '' && state.modeNotice !== '') [text, failure] = [state.modeNotice, true];
  notice.textContent = text;
  notice.title = text;
  notice.classList.toggle('failure', failure);
  state.noticeRun = action?.run ?? null;
  noticeAction.hidden = action === null;
  noticeAction.textContent = action?.title ?? '';
  noticeAction.disabled = false;
}

// adds to the footer's notice, which keeps its failure and its action
function extendNotice(text) {
  notice.textContent = `${notice.textContent} ${text}`;
  notice.title = notice.textContent;
}

// runs the notice's action once; the button stays disabled until the notice changes
function runNoticeAction() {
  const run = state.noticeRun;
  if (run === null) return;
  state.noticeRun = null;
  noticeAction.disabled = true;
  run();
}

function showChangesNotice(error) {
  const text = error === null ? null : fill(state.words.notices.otherChanges, { error: error.message });
  if (text !== null) showNotice(text, { failure: true });
  else if (state.changesFailure !== null && notice.textContent === state.changesFailure) showNotice('');
  state.changesFailure = text;
}

// true once the window shows the worktree, which hides this page unless it's this page's own; `failure` is the key of its notice's text
async function showWorktree(params, failure) {
  try {
    await bridge.request('showWorktree', params);
    return true;
  } catch (error) {
    showNotice(fill(state.words.notices[failure], { error: error.message }), { failure: true });
    return false;
  }
}

// a label's menu, a worktree's or a ref's, comes before its row's commit items; the HEAD label has none
async function showLogMenu({ hash, label, x, y }) {
  const commit = state.byHash.get(hash);
  if (commit === undefined) return;
  let labelMenu = null;
  if (label?.worktreePath != null) labelMenu = labelWorktreeMenu(label);
  else if (label?.ref != null) labelMenu = await labelRefMenu(label);
  const commitItems = commitMenu(commit, state.words, { busy: actionBlocker('getBack') });
  showMenu(labelMenu === null ? commitItems : joinMenus(labelMenu, commitItems), x, y);
}

// a local branch's counts, read first, decide its Switch and Pull; a failed read leaves them unknown, and the menu offers Switch alone
async function labelRefMenu(label) {
  if (!active('switch')) return refMenu(label, {}, state.words);
  let tracks = null;
  if (label.kind === 'local') {
    try {
      tracks = parseTracks(await bridge.request('tracks', { branch: label.ref }));
    } catch {
      tracks = null;
    }
  }
  const { actions } = syncStates();
  if (actions === null) return refMenu(label, {}, state.words);
  const row = labelRow(label.ref, branchRows({ ...branchFacts(tracks), busy: null }, state.words));
  return refMenu(label, { row, busy: actions.checkout.reason }, state.words);
}

// the worktree's branch from the worktree list, its count from the changes marks, and the base from the history's overview, unknown without one
function labelWorktreeMenu({ worktreePath: path, count }) {
  const { branch = null, prunable = false } = state.worktrees.find((worktree) => worktree.path === path) ?? {};
  const own = state.uncommittedError === null ? (state.uncommitted?.count ?? null) : null;
  const other = state.changesOverview?.worktrees.find((entry) => entry.path === path)?.uncommitted ?? null;
  const baseName = state.changesOverview === null ? undefined : (state.changesOverview.base?.name ?? null);
  return worktreeMenu({ path, branch, prunable }, { root: state.root, baseName, count: count ?? (path === state.root ? own : other) }, state.words);
}

function showOverviewMenu({ path, x, y }) {
  const entry = state.overview?.worktrees.find((worktree) => worktree.path === path);
  if (entry === undefined) return;
  const agentSession = worktreeStatuses(state.sessions ?? [], state.worktrees).has(path);
  const baseName = state.overview.base?.name ?? null;
  const context = { root: state.root, baseName, count: entry.uncommitted, hints: entry.hints, agentSession, busy: actionBlocker('remove') };
  showMenu(worktreeMenu(entry, context, state.words), x, y);
}

// acts on the window's selection as the shortcuts do; no menu while no file's diff is shown
function showDiffMenu({ x, y, hasText }) {
  if (state.diffShown === null) return;
  diff.flushSelection();
  const { positions, column } = diff.selectedRows();
  const { change, file } = state.diffShown;
  const { lines } = selectedLines(file, positions);
  const drafts = state.review === null ? 0 : reviewCounts(state.review).drafts;
  showMenu(diffMenu({ place: shownPlace(), file: change, lines, column, hasText, drafts }), x, y);
}

// a right-click in a section reports it, then opens the file's menu on its header, else the diff's on its selected rows
function showSectionMenu(key, { x, y, hasText, header }) {
  reportSection({ type: 'click', key });
  if (state.reported.key !== key) return;
  scroll.flushSelection();
  const { change, file, rows } = actedSelection();
  if (header) {
    showFileMenu({ change, x, y });
    return;
  }
  const { lines } = selectedLines(file, rows.positions);
  const drafts = state.review === null ? 0 : reviewCounts(state.review).drafts;
  showMenu(diffMenu({ place: shownPlace(), file: change, lines, column: rows.column, hasText, drafts }), x, y);
}

function showFileMenu({ change, x, y }) {
  const drafts = state.review === null ? 0 : reviewCounts(state.review).drafts;
  const place = shownPlace();
  const actions = fileActions(change, { place, parent: place?.parent }, state.tools, versionGate());
  showMenu(fileMenu(change, { place, drafts, actions, words: state.words }), x, y);
}

function showDetailsMenu({ x, y, hasText }) {
  if (state.view === 'commit' && state.selected === null) return;
  showMenu(detailsMenu({ place: shownPlace(), commit: state.selected, hasText, busy: actionBlocker('getBack') }, state.words), x, y);
}

async function showMenu(menu, x, y) {
  const { items, actions } = activeItems(menu, state.tools);
  if (items.length === 0) return;
  let chosen;
  try {
    ({ chosen } = await bridge.request('contextMenu', { items, x, y }));
  } catch (error) {
    showNotice(`The menu couldn't be shown: ${error.message}`, { failure: true });
    return;
  }
  const action = chosen === null ? null : (actions.get(chosen) ?? null);
  if (action !== null) runMenuAction(action);
}

// a switch, or the work or changes it opens, closes the overview once the window shows it, as the overview's own buttons do
async function runMenuAction(action) {
  const shows = { switch: 'showWorktree', work: 'openWork', uncommitted: 'openUncommitted' };
  if (action.kind in shows) {
    const params = action.kind === 'switch' ? { path: action.path } : { path: action.path, open: action.kind };
    if (await showWorktree(params, shows[action.kind])) overview.close();
    return;
  }
  if (action.kind === 'remove') {
    removeWorktree(action);
    return;
  }
  const commands = { sendSelection: sendToAgent, addComment, sendReview };
  if (action.kind in commands) {
    commands[action.kind]();
    return;
  }
  if (action.kind === 'send') {
    sendNarrowed(action.scope);
    return;
  }
  if (action.kind === 'commentFile') {
    commentOnFile(action.path);
    return;
  }
  if (action.kind === 'switchBranch') {
    switchBranch(action);
    return;
  }
  if (action.kind === 'newBranch') {
    openNewBranch(action.start);
    return;
  }
  if (action.kind === 'getBack') {
    getBack(action.commit, action.file);
    return;
  }
  if (action.kind === 'saveCopy') {
    saveCopy(action.commit, action.file, action.name);
    return;
  }
  if (action.kind === 'keepVersions') {
    keepVersions();
    return;
  }
  const failures = { copy: "The text couldn't be copied: {error}", link: "The link couldn't be copied: {error}", reveal: state.words.notices.reveal };
  try {
    if (action.kind === 'copy') await bridge.request('copyText', { text: action.text });
    if (action.kind === 'link') {
      const { kind, ...place } = action;
      await bridge.request('copyText', { text: (await bridge.request('link', place)).url });
    }
    if (action.kind === 'reveal') await bridge.request('revealInFinder', { path: action.path });
  } catch (error) {
    showNotice(fill(failures[action.kind], { error: error.message }), { failure: true });
  }
}

function showScopes(options) {
  if (JSON.stringify(options) !== JSON.stringify(state.options)) {
    state.options = options;
    const groups = new Map();
    scopeSelect.replaceChildren();
    for (const { value, label, group } of options) {
      if (group !== null && !groups.has(group)) {
        groups.set(group, Object.assign(document.createElement('optgroup'), { label: group }));
        scopeSelect.append(groups.get(group));
      }
      (groups.get(group) ?? scopeSelect).append(new Option(label, value));
    }
  }
  scopeSelect.value = state.scope;
}

function applyFilter() {
  const filtered = search.value.trim() !== '' || state.agentsOnly;
  log.setFilter(filtered ? filterCommits(state.commits, search.value, state.agentsOnly ? state.agents : null) : null);
}

function clearSearch() {
  search.value = '';
  applyFilter();
}

function showAgentsToggle() {
  agentsToggle.hidden = !active('laneGraph') || (!state.agentsOnly && !state.agents.some((agents) => agents.length > 0));
  agentsToggle.setAttribute('aria-pressed', String(state.agentsOnly));
}

function toggleAgents() {
  state.agentsOnly = !state.agentsOnly;
  showAgentsToggle();
  applyFilter();
}

function showPatternsNotice(text) {
  if (text !== '') showNotice(text);
  else if (state.patternsNotice !== '' && notice.textContent === state.patternsNotice) showNotice('');
  state.patternsNotice = text;
}

function filtersHiding(hash) {
  return {
    search: search.value.trim() !== '' && filterCommits([state.byHash.get(hash)], search.value).length === 0,
    agents: state.agentsOnly && log.agents(hash).length === 0,
  };
}

// the timeline has no filters
function isFilteredOut(hash) {
  if (active('timeline')) return false;
  const hiding = filtersHiding(hash);
  return hiding.search || hiding.agents;
}

function clearFiltersHiding(hash) {
  const hiding = filtersHiding(hash);
  if (hiding.search) search.value = '';
  if (hiding.agents) {
    state.agentsOnly = false;
    showAgentsToggle();
  }
  applyFilter();
}

// the timeline lays a loaded commit it has no card for out again as its target, pinned at the top or expanding its combined draft
function showCommit(hash) {
  if (active('timeline')) {
    if (hash === null || timeline.select(hash)) return;
    state.timelineTarget = hash;
    showTimeline();
    timeline.select(hash);
    return;
  }
  if (isFilteredOut(hash)) clearFiltersHiding(hash);
  log.select(hash);
}

// lays the loaded history out as the timeline; a version target's combined draft stays expanded, and a pinned target stays until replaced
function showTimeline({ keepsTop = false } = {}) {
  if (state.raw === null) return;
  const { refs, head } = state.refs;
  state.draftFacts = readDraftFacts();
  const layout = layoutTimeline(
    {
      commits: state.commits,
      agents: state.agents,
      refs,
      head,
      originHead: parseOriginHead(state.raw.refs),
      worktrees: state.worktrees,
      root: state.root,
      userEmail: parseUserEmail(state.raw.refs),
      unsaved: active('unsaved') ? currentChanges() : [],
      expanded: state.expanded,
      range: state.loggedRange !== null,
      target: state.timelineTarget,
      versions: versionsShown() ? state.versions : [],
      online: state.draftFacts && { main: state.draftFacts.online, drafts: state.draftFacts.drafts, shown: active('onlineDrafts') },
    },
    state.words,
  );
  const targeted = layout.cards[layout.rows.get(state.timelineTarget)];
  if (targeted?.kind === 'version') {
    if (targeted.track.startsWith(COMBINED)) state.expanded.add(targeted.track.slice(COMBINED.length));
    state.timelineTarget = null;
  }
  const emptyText = state.loggedRange === null ? state.words.log.empty : state.words.log.emptyRange;
  state.timeline = layout;
  showTrackStatuses();
  // a draft combined by a merge shows so in the switcher's rows
  if (state.overview !== null) drafts.redraw(draftsContent());
  timeline.setData(layout, { truncated: state.truncated, limit: state.limit, emptyText, root: state.root, keepsTop });
  showHistorySelection();
}

function usesDraftFacts() {
  return active('onlineDrafts') || active('draftStatus');
}

// the main branches, the check the loaded drafts need and what the last one tells; null without a tool that uses them, or in an open range, whose
// log holds its commits alone
function readDraftFacts() {
  if (state.loggedRange !== null || !usesDraftFacts()) return null;
  const { refs } = state.refs;
  const { commits, worktrees, draftCheck: last } = state;
  const { main, online } = mainBranches();
  const asked = draftTips({ commits, refs, worktrees, main, online });
  const shown = new Set(state.timeline?.tracks.filter((track) => track.kind === 'onlineDraft').map((track) => track.ref));
  return { main, online, asked, ...checkedDrafts({ asked, last, refs, commits, shown }) };
}

// the main branch and the online copy's, each null for none
function mainBranches() {
  const { refs } = state.refs;
  const originHead = parseOriginHead(state.raw.refs);
  return { main: mainBranch(refs, originHead), online: onlineMain(refs, originHead, parseUpstreams(state.raw.refs)) };
}

// asks which drafts the main branches hold when their params changed, or again after a failure, then shows the timeline and the card's status with it
async function checkDrafts() {
  readWebsite();
  const neededCheck = () => (usesDraftFacts() ? (state.draftFacts?.asked ?? null) : null);
  const asked = neededCheck();
  const key = JSON.stringify(asked);
  if (asked === null || key === JSON.stringify(state.draftCheck?.asked)) {
    state.checkFailed = null;
    showFailure('checkNotice', null);
    return;
  }
  if (key === state.checking) return;
  state.checking = key;
  let failure = null;
  let combined = null;
  try {
    combined = await fetchCombined(asked);
  } catch (error) {
    failure = error;
  }
  state.checking = null;
  // the drafts changed, or both tools went off, while it ran
  if (key !== JSON.stringify(neededCheck())) return;
  if (failure !== null && key === state.checkFailed) return;
  Object.assign(state, { draftCheck: failure === null ? { asked, combined } : null, checkFailed: failure === null ? null : key });
  showFailure('checkNotice', failure === null ? null : fill(state.words.notices.combinedDrafts, { error: failure.message }));
  // the drafts that arrive above the first cards show when nothing was scrolled yet
  showTimeline({ keepsTop: true });
  redrawDetails();
}

// reads whether the main branch's version holds a website, for the status line's words, unless the user chose its site
async function readWebsite() {
  const hash = (state.draftFacts?.main ?? state.draftFacts?.online)?.hash;
  if (!active('draftStatus') || hash === undefined || hash === state.website.hash || state.site.choice.kind !== 'automatic') return;
  try {
    state.website = { hash, found: await fetchWebsite(hash) };
  } catch {
    // counts as none until the next load reads it again
    state.website = { hash: null, found: false };
  }
  redrawDetails();
}

// whether the preview finds a site in a commit, in its files or from what its package.json builds
async function hasSite(hash) {
  const { root, project } = await siteFolder({ hash }, null);
  return siteSource({ choice: { kind: 'automatic' }, root, built: project.built, servers: null }) !== 'none';
}

// the selected version's status line, null until the folder is known to hold a website or not
function statusOf(hash) {
  const { draftFacts, timeline: layout, commits, website, site } = state;
  if (!active('draftStatus') || draftFacts === null || layout === null) return null;
  const isWebsite = site.choice.kind !== 'automatic' || website.found;
  if (isWebsite === null) return null;
  const { main, online, tips, combined } = draftFacts;
  const place = versionPlace({ hash, timeline: layout, commits, main, online, tips, combined });
  return placeText({ place, website: isWebsite, main, online }, state.words);
}

// draws the selected version's details again for its status
function redrawDetails() {
  if (state.view === 'commit' && state.details !== null && state.raw !== null) showDetails();
}

// a version card shows its changes as the log's selection does, and the folder's unsaved card the uncommitted changes
function selectCard(key) {
  if (!key?.startsWith(UNSAVED)) selectCommit(key);
  else if (state.view !== 'uncommitted') enterMode();
}

// another folder's unsaved card shows that folder with its changes, as its worktree menu's item does
function chooseCard(key) {
  if (!key?.startsWith(UNSAVED)) {
    chooseCommit(key);
    return;
  }
  const path = key.slice(UNSAVED.length);
  if (path !== state.root) showWorktree({ path, open: 'uncommitted' }, 'openUncommitted');
}

// a collapsed draft's selected version hands the selection to the version that combined it
function expandCombined(hash, expand) {
  if (expand) state.expanded.add(hash);
  else state.expanded.delete(hash);
  const selected = timeline.selected();
  showTimeline();
  if (!expand && timeline.selected() !== selected) timeline.select(hash);
}

// a card's menu: a version's commit menu, another folder's worktree menu, the folder's own an offer to keep versions; a draft's header: its
// worktree's menu, else its local or remote branch's
async function showTimelineMenu({ card, track, x, y }) {
  if (card?.kind === 'unsaved') {
    if (card.path !== state.root) showMenu(labelWorktreeMenu({ worktreePath: card.path, count: card.count }), x, y);
    else if (state.kept !== null && shownControls(state.tools).keepOffer) showMenu(unsavedMenu({ keeps: state.kept.on }, state.words), x, y);
  } else if (card !== null) {
    const commit = state.byHash.get(card.hash);
    if (commit !== undefined) showMenu(commitMenu(commit, state.words, { busy: actionBlocker('getBack') }), x, y);
  } else if (track?.kind === 'draft' && track.worktree !== null) {
    showMenu(labelWorktreeMenu({ worktreePath: track.worktree, count: null }), x, y);
  } else if (track?.kind === 'draft') {
    showMenu(await labelRefMenu({ ref: track.ref, kind: 'local', text: track.ref.replace(/^refs\/heads\//, '') }), x, y);
  } else if (track?.kind === 'onlineDraft') {
    showMenu(await labelRefMenu({ ref: track.ref, kind: 'remote', text: track.ref.replace(/^refs\/remotes\//, '') }), x, y);
  }
}

// the log's own reloads change nothing in the panes while they show the uncommitted changes or a range's
function selectCommit(hash) {
  if (state.view !== 'commit') return;
  state.selected = state.byHash.get(hash) ?? null;
  state.details = null;
  files.setCommit(state.selected && { hash: state.selected.hash, parents: state.selected.parents });
  loadDetails(state.selected?.hash ?? null);
  loadChanges(state.selected, 0);
}

async function loadDetails(hash) {
  if (hash === null) details.clear();
  else details.showLoading();
  try {
    const loaded = await fetchDetails(hash);
    if (state.view !== 'commit') return;
    state.details = loaded;
    if (state.details !== null) showDetails();
  } catch (error) {
    if (state.view === 'commit') details.showError(error.message);
  }
}

function showDetails() {
  const { hash, kept } = state.details;
  if (kept !== undefined) {
    const compared = compareWith(kept, state.versions);
    details.setVersion(kept, { compared: compared === 'empty' ? null : compared, isLoaded: (parent) => state.byHash.has(parent) });
    showVersionActions();
    return;
  }
  const card = state.raw === null ? { userEmail: null, main: null } : { userEmail: parseUserEmail(state.raw.refs), main: mainRef() };
  const shown = { labels: labelsOf(hash), agents: agentsOf(hash), isLoaded: (parent) => state.byHash.has(parent), status: statusOf(hash) };
  details.setCommit(state.details, { ...shown, ...card });
  showVersionActions();
}

function mainRef() {
  return mainBranch(state.refs.refs, parseOriginHead(state.raw.refs))?.ref ?? state.refs.head.ref;
}

// the ref labels the log shows on a commit, computed as the log does while the timeline shows
function labelsOf(hash) {
  if (!active('timeline')) return log.labels(hash);
  return refLabels(state.refs.refs, state.refs.head, state.marks, currentChanges(), state.words).get(hash) ?? [];
}

function agentsOf(hash) {
  const index = state.positions.get(hash);
  return index === undefined ? [] : state.agents[index];
}

async function loadChanges(commit, index, preferred = null) {
  Object.assign(state, { changes: null, changesError: null });
  updateReport({ commit: commit?.hash ?? null, parent: commit === null ? null : (commit.parents[index] ?? 'empty'), uncommitted: false, range: false });
  reportSection({ type: 'changes' });
  showChangesSummary();
  placeNotes();
  followSite();
  if (active('whatChanged') && commit === null) scroll.clear();
  else if (active('whatChanged')) scroll.showLoading(scrollPlace());
  try {
    // a root commit has no parents and compares with the empty tree
    const changes = await fetchChanges(commit?.hash ?? null, commit?.parents[index] ?? 'empty');
    if (state.view !== 'commit') return;
    state.changes = changes;
    if (changes !== null && !files.setChanges(changes, index, preferred)) {
      state.lineTarget = null;
      showNotice(fill(state.words.notices.fileUnchanged, { file: preferred, version: shortHash(commit.hash) }));
    }
    if (changes !== null) scrollChanges(changes, state.words.scroll.none, preferred);
    showChangesSummary();
    placeNotes();
    followSite();
  } catch (error) {
    if (state.view !== 'commit') return;
    Object.assign(state, { lineTarget: null, changesError: error });
    followSite();
    if (error.code === 'contentsNotDownloaded') {
      showNotDownloaded({ commit, index, preferred }, error.message);
    } else {
      files.showError(error.message);
      if (active('whatChanged')) scroll.showError(error.message);
    }
  }
}

// what the one scroll's sections belong to: the selected commit against a parent, the uncommitted changes or the open range
function scrollPlace() {
  if (state.view === 'uncommitted') return JSON.stringify(['uncommitted']);
  if (state.view === 'range') return JSON.stringify(['range', state.range.base, state.range.head]);
  return JSON.stringify(['commit', state.report.commit, state.report.parent]);
}

// while What changed is chosen, the one scroll shows the listed changes, reloading those in the working tree, and scrolls to a target's file,
// which it reports, selecting the pending line target's rows or highlighting its blocks once the section loads; a pending card shows then
function scrollChanges(changes, emptyText, preferred) {
  if (!active('whatChanged')) return;
  scroll.show(changes, scrollPlace(), { live: state.report.uncommitted, emptyText });
  reportSection({ type: 'changes' });
  const pending = state.lineTarget;
  state.lineTarget = null;
  if (preferred !== null && scroll.revealFile(preferred)) {
    reportSection({ type: 'target', key: sectionKey(findChange(changes, preferred)) });
    const at = targetPlace();
    if (pending !== null) scroll.selectLines(preferred, (shown) => pendingSelection(pending, at, shown));
  }
  revealPendingNote();
  revealPendingComment();
}

// while What changed is chosen, the reported section follows `event`, a new place clearing it, and the report names its file and selected lines
function reportSection(event) {
  if (!active('whatChanged')) return;
  const place = scrollPlace();
  const changes = shownChanges();
  const current = place === state.reported.place ? state.reported.key : reportedKey(state.reported.key, { type: 'place' }, null);
  const key = reportedKey(current, event, changes === null ? null : changes.map(sectionKey));
  state.reported = { place, key };
  const { change, file, rows } = actedSelection();
  updateReport({ file: change && { path: change.path, oldPath: change.oldPath }, ...selectedLines(file, rows.positions) });
}

// the file the window acts on, its patch and its selected rows: the diff pane's, or the reported section's while What changed is chosen
function actedSelection() {
  if (!active('whatChanged')) return { change: state.diffShown?.change ?? null, file: state.diffShown?.file, rows: diff.selectedRows() };
  const { key } = state.reported;
  const shown = key === null ? null : scroll.shown(key);
  const change = shown?.change ?? (shownChanges() ?? []).find((candidate) => sectionKey(candidate) === key) ?? null;
  return { change, file: shown?.file, rows: key === null ? { positions: [], column: null } : scroll.selectedRows(key) };
}

// the mark of the file view the window acts on, selected text or cells, with its rectangle and the view; null when it shows none
function actedMark() {
  const { key } = state.reported;
  const scrolled = active('whatChanged');
  if (scrolled && key === null) return null;
  const shown = scrolled ? scroll.shown(key) : state.diffShown;
  const mark = scrolled ? scroll.selectedMark(key) : diff.selectedMark();
  return mark === null || shown == null ? null : { ...mark, view: shown.view };
}

// clears the cell selection of the file view the window acts on
function clearActedMark() {
  if (active('whatChanged')) scroll.clearMark(state.reported.key);
  else diff.clearMark();
}

// reports the diff pane's and the sections' selection changes now instead of after the selection delay
function flushSelection() {
  diff.flushSelection();
  scroll.flushSelection();
}

// a commit and parent selected again while they download show Downloading…; a range's target holds the range and compares its head with its base
function showNotDownloaded(target, text, failed = false) {
  const busy = samePair(state.downloading, pairOf(target));
  const download = { text: busy ? 'Downloading…' : text, error: failed, busy, onDownload: () => downloadContents(target) };
  files.showDownload(download);
  if (active('whatChanged')) scroll.showDownload(download);
}

async function downloadContents(target) {
  const { actions } = syncStates();
  if (actions === null) {
    showNotice("The history hasn't loaded yet.");
    return;
  }
  if (!actions.download.enabled) {
    showNotice(actions.download.reason);
    return;
  }
  const pair = pairOf(target);
  Object.assign(state, { running: 'download', downloading: pair });
  const busy = syncStates().actions.download.reason;
  showNotice('');
  showSync();
  showNotDownloaded(target, '');
  let error = null;
  try {
    await bridge.request('download', pair);
  } catch (failure) {
    error = failure.message;
  }
  Object.assign(state, { running: null, downloading: null });
  showSync();
  // an action clicked during the download left the busy reason, and no result notice replaces it
  if (notice.textContent === busy) showNotice('');
  const shows = target.range === undefined
    ? state.view === 'commit' && samePair({ hash: state.report.commit, parent: state.report.parent }, pair)
    : state.view === 'range' && state.range === target.range;
  if (!shows) return;
  if (error !== null) showNotDownloaded(target, error, true);
  else if (target.range === undefined) loadChanges(target.commit, target.index, target.preferred);
  else loadRange();
}

function pairOf({ commit, index }) {
  return { hash: commit.hash, parent: commit.parents[index] ?? 'empty' };
}

function samePair(a, b) {
  return a !== null && a.hash === b.hash && a.parent === b.parent;
}

function selectParent(hash) {
  if (!state.byHash.has(hash)) return;
  showCommit(hash);
  historyView().focus();
}

// with changes in the working tree, the file whose diff is shown loads again in place, redrawn only when what it shows changed; `fresh` shows it anew
async function selectFile(change, parent, fresh = false) {
  const { view, range } = state;
  const live = view === 'uncommitted' || (view === 'range' && range.head === null);
  const load = ++fileLoads;
  const reload = !fresh && live && change !== null && state.shown !== null && sameFile(state.shown.change, change);
  const kind = viewKind(change, state.tools);
  state.fileLoad = change === null ? null : { change, parent, kind };
  updateReport({ file: change && { path: change.path, oldPath: change.oldPath } });
  state.file = live ? change : null;
  if (!reload) {
    Object.assign(state, { shown: null, diffShown: null });
    if (change === null) diff.clear();
    else diff.showLoading(change);
  }
  const at = targetPlace();
  try {
    const shown = await fetchDiff(change, { uncommitted: live, hash: at.hash, parent, kind });
    // a reply that settled before a later file's request started still resumes here after it
    if (shown === null || state.view !== view || load !== fileLoads) return;
    if (reload && shown.key === state.shown.key) return;
    state.diffShown = shown;
    const path = shown.change.path;
    const notes = notePlacement().byFile.get(path) ?? [];
    const placed = commentPlacement();
    const cards = { notes, count: noteCount(), comments: placed.byFile.get(path) ?? [], older: placed.older.get(path) ?? [], editor: state.editor };
    if (reload) diff.update(shown.change, shown.file, shown.result, cards, shown.view);
    else diff.show(shown.change, shown.file, shown.result, takeLineTarget(at, shown), cards, shown.view);
    showFileTools(shown);
    state.shown = live ? shown : null;
    revealPendingNote();
    revealPendingComment();
  } catch (error) {
    if (state.view !== view || load !== fileLoads) return;
    Object.assign(state, { lineTarget: null, shown: null, diffShown: null });
    diff.showError(change, error.message);
  }
}

// where the window's diffs point, as line targets name it: the selected commit, both null in the mode, or the range's head and base
function targetPlace() {
  if (state.view === 'uncommitted') return { hash: null, base: null };
  if (state.view === 'range') return { hash: state.range.head, base: state.range.base };
  return { hash: state.selected?.hash ?? null, base: null };
}

function sameFile(a, b) {
  return a.path === b.path && a.oldPath === b.oldPath;
}

// loads the uncommitted changes, whether or not the mode is on, for the toggle's count
async function loadUncommitted() {
  const previousCount = state.uncommitted?.changes.length ?? null;
  try {
    state.uncommitted = await fetchUncommitted(unsavedVersion());
    state.uncommittedError = null;
  } catch (error) {
    state.uncommittedError = error;
  }
  showToggles();
  showChanges();
  const count = state.uncommitted?.changes.length ?? 0;
  const mode = state.view !== 'commit';
  const enabled = followHead.checked && !active('timeline');
  const follows = followUncommitted({ enabled, mode, previousCount, count, selected: selectedHash(), head: state.head });
  if (state.uncommittedTarget !== null) showUncommittedTarget();
  else if (follows && active('uncommitted')) enterMode();
  else if (state.view === 'uncommitted') showUncommitted();
  // whether the newest version is what a site's server shows changes with them
  showSite();
  checkPictures();
}

// clears `listed` and `shown`, so the files pane selects the target's file and its diff shows afresh, taking the line target
function showUncommittedTarget() {
  const { file = null, lines } = state.uncommittedTarget;
  Object.assign(state, { uncommittedTarget: null, listed: null, shown: null, lineTarget: lines === undefined ? null : { commit: null, base: null, file, lines } });
  const listed = showUncommitted(file);
  const changes = state.uncommittedError === null ? state.uncommitted.changes : null;
  if (changes !== null && changes.length === 0) showNotice(state.words.notices.noUncommitted);
  else if (changes !== null && !listed) showNotice(fill(state.words.notices.fileNoUncommitted, { file }));
  if (changes === null || changes.length === 0 || !listed) state.lineTarget = null;
}

function showToggles() {
  const { badge, title, warning } = toggleState({ changes: state.uncommitted?.changes ?? null, error: state.uncommittedError }, state.words);
  uncommittedToggle.setAttribute('aria-pressed', String(state.view === 'uncommitted'));
  uncommittedToggle.title = title;
  uncommittedBadge.textContent = badge;
  uncommittedBadge.hidden = badge === '';
  uncommittedWarning.hidden = !warning;
  if (state.range === null) return;
  const toggle = rangeToggle(rangeFacts(), state.words);
  rangeButton.setAttribute('aria-pressed', String(state.view === 'range'));
  rangeButton.title = toggle.title;
  rangeLabel.textContent = toggle.label;
  rangeBadge.textContent = toggle.badge;
  rangeBadge.hidden = toggle.badge === '';
}

function enterMode() {
  Object.assign(state, { view: 'uncommitted', rangeTarget: null, listed: null, shown: null, file: null, hiddenView: null });
  showHistorySelection();
  showToggles();
  showUncommitted();
}

// shows a commit, leaving the uncommitted changes or the range's: the log's selected one, or another it selects
function leaveView(hash) {
  Object.assign(state, { view: 'commit', uncommittedTarget: null, rangeTarget: null, listed: null, shown: null, file: null });
  showHistorySelection();
  showToggles();
  if (hash === historyView().selected()) selectCommit(hash);
  else showCommit(hash);
}

// the history's selection shows inactive while the uncommitted or range view shows, unless the timeline selects the folder's unsaved card for it
function showHistorySelection() {
  if (!active('timeline')) {
    log.setInactive(state.view !== 'commit');
  } else {
    const own = state.view === 'uncommitted' && active('unsaved') && timeline.select(`${UNSAVED}${state.root}`);
    timeline.setInactive(state.view !== 'commit' && !own);
  }
  placeDetails();
}

// while Timeline card is active the details go into the timeline: the selected card's version, the folder's unsaved card's summary, or the
// range's under its header; else they're the details pane in the grid
function placeDetails() {
  const card = active('timelineCard');
  details.setLayout(card ? 'card' : 'pane');
  showVersionActions();
  panes.setDetails(!card);
  if (!card) {
    timeline.host(null);
    if (detailsPane.parentNode !== panesRoot) filesPane.before(detailsPane);
    return;
  }
  const shown = state.view !== 'uncommitted' || timeline.selected() === `${UNSAVED}${state.root}`;
  timeline.host(shown ? detailsPane : null, { range: state.view === 'range' });
  if (!shown) detailsPane.remove();
}

function toggleMode() {
  if (state.view === 'uncommitted') leaveView(selectedHash());
  else enterMode();
}

function chooseCommit(hash) {
  if (state.view !== 'commit') leaveView(hash);
}

// shows the latest load in the mode's panes; selects `preferred` when the files pane redraws, and is false when the changes don't list it
function showUncommitted(preferred = null) {
  const loaded = state.uncommitted;
  const base = loaded === null ? null : (loaded.kept?.hash ?? loaded.head ?? 'empty');
  updateReport({ commit: null, parent: base, uncommitted: true, range: false });
  reportSection({ type: 'changes' });
  showSummary();
  placeNotes();
  followSite();
  return listChanges(loaded, state.uncommittedError, base, state.words.uncommitted.none, preferred);
}

// lists loaded changes against `base`: the files pane redraws when the load's key changed, else the shown diff of live changes loads again
function listChanges(loaded, error, base, emptyText, preferred) {
  if (error !== null && active('whatChanged')) scroll.showError(error.message);
  else if (loaded === null && active('whatChanged')) scroll.showLoading(scrollPlace());
  else if (loaded !== null) scrollChanges(loaded.changes, emptyText, preferred);
  if (error !== null) {
    state.listed = null;
    files.showError(error.message);
  } else if (loaded === null) {
    files.setCommit(null);
  } else if (loaded.key !== state.listed) {
    state.listed = loaded.key;
    return files.setCompared(loaded.changes, base, { emptyText, preferred });
  } else if (state.file !== null) {
    selectFile(state.file, base);
  }
  return preferred === null;
}

// replaces an open range; its combined changes show, selecting the target's file and lines once they load
function openRange(target) {
  const range = { base: target.base, head: target.uncommitted === true ? null : target.commit };
  Object.assign(state, { range, rangeTarget: target, rangeLoad: null, rangeError: null, target: null, uncommittedTarget: null });
  showRangeControl();
  showRange();
}

// the log reloads with the branch selector's scope on the next load, keeping the Uncommitted mode, else showing the log's selected commit
function closeRange() {
  const shown = state.view === 'range';
  Object.assign(state, { range: null, rangeTarget: null, rangeLoad: null, rangeError: null });
  if (state.hiddenView === 'range') state.hiddenView = null;
  showRangeControl();
  if (shown) leaveView(selectedHash());
}

function showRangeControl() {
  const shown = state.range !== null && active('ranges');
  rangeControl.hidden = !shown;
  scopeSelect.hidden = shown || !active('laneGraph');
}

// the open range, which the log lists while Ranges is on
function listedRange() {
  return active('ranges') ? state.range : null;
}

function toggleRange() {
  if (state.view === 'range') leaveView(selectedHash());
  else showRange();
}

// a commit range's ends are fixed, so its loaded changes show again without loading; a working-tree range's show, then load again
function showRange() {
  Object.assign(state, { view: 'range', uncommittedTarget: null, listed: null, shown: null, file: null, hiddenView: null });
  const fixed = state.range.head !== null;
  if (fixed && state.rangeLoad === null) state.rangeError = null;
  showHistorySelection();
  showToggles();
  showRangeChanges();
  if (!fixed || state.rangeLoad === null) loadRange();
}

async function loadRange() {
  const { range } = state;
  try {
    const loaded = await fetchRange(range);
    if (state.range !== range) return;
    Object.assign(state, { rangeLoad: loaded, rangeError: null });
  } catch (error) {
    if (state.range !== range) return;
    state.rangeError = error;
  }
  if (state.view === 'range') showRangeChanges();
}

function refreshRange() {
  if (state.view === 'range' && state.range.head === null) loadRange();
}

// shows the range's latest load; a pending target, kept through a download, selects its file as the files pane redraws, and its diff
// shows afresh, taking the line target
function showRangeChanges() {
  const { range, rangeLoad: loaded, rangeError: error, rangeTarget: target } = state;
  updateReport({ commit: range.head, parent: range.base, uncommitted: range.head === null, range: true });
  reportSection({ type: 'changes' });
  showRangeSummary();
  placeNotes();
  followSite();
  if (loaded === null && error === null) {
    files.setCommit(range.head === null ? null : { hash: range.head, parents: [range.base] });
    if (active('whatChanged')) scroll.showLoading(scrollPlace());
    return;
  }
  if (error?.code === 'contentsNotDownloaded') {
    state.listed = null;
    showNotDownloaded({ commit: { hash: range.head, parents: [range.base] }, index: 0, range }, error.message);
    return;
  }
  const { file = null, lines } = target ?? {};
  if (target !== null) {
    const lineTarget = lines === undefined ? null : { commit: range.head, base: range.base, file, lines };
    Object.assign(state, { rangeTarget: null, listed: null, shown: null, lineTarget });
  }
  const listed = listChanges(loaded, error, range.base, NO_RANGE_CHANGES, file);
  if (target === null) return;
  const changes = error === null ? loaded.changes : null;
  if (changes !== null && changes.length === 0) showNotice('The range has no changes.');
  else if (changes !== null && !listed) showNotice(`${file} isn't changed in this range.`);
  if (changes === null || changes.length === 0 || !listed) state.lineTarget = null;
}

function showRangeSummary() {
  details.setRange(rangeSummary({ ...rangeFacts(), changes: state.rangeLoad?.changes ?? null }, state.words));
  showChangesSummary();
}

// the open range's ends, the refs, and its commit count once the log lists it, as range.js takes them
function rangeFacts() {
  const logged = state.loggedRange === state.range;
  return { ...state.range, refs: state.refs?.refs ?? [], count: logged ? state.commits.length : null, truncated: logged && state.truncated };
}

// a failed load keeps the summary of the last changes read
function showSummary() {
  const loaded = state.uncommitted;
  const ref = state.refs?.head.ref ?? null;
  const branch = ref === null ? null : ref.replace(/^refs\/heads\//, '');
  if (loaded !== null) {
    details.setUncommitted(uncommittedSummary({ head: loaded.head, branch, changes: loaded.changes, kept: loaded.kept, now: Date.now() }, state.words));
  }
  else if (state.uncommittedError !== null) details.showError(state.uncommittedError.message);
  else details.showLoading();
  showChangesSummary();
}

// the one scroll's and the selected card's summary line of the changes shown, none while they load or after they failed
function showChangesSummary() {
  const text = changesSummary(shownChanges() ?? [], state.words);
  scroll.setSummary(text);
  details.setChangesSummary(text);
}

// consumes the pending line target with the first diff shown after it, and returns its diff view's target as pendingSelection does
function takeLineTarget(at, shown) {
  const pending = state.lineTarget;
  state.lineTarget = null;
  return pendingSelection(pending, at, shown);
}

// the diff view's target for a pending line target when the shown diff is its file where it points, `at`: its commit and base, both null in
// the mode and the base set in a range
function pendingSelection(pending, at, shown) {
  if (pending === null || at.hash !== pending.commit || at.base !== pending.base) return null;
  if (shown.change.path !== pending.file && shown.change.oldPath !== pending.file) return null;
  return lineSelection(shown, pending.lines);
}

// the diff view's target for lines in a shown diff, with a notice when the diff can't select them all
function lineSelection({ change, file, result, view }, lines) {
  const { side, start, end } = lines;
  const single = start === end;
  const name = `${side === 'old' ? 'old ' : ''}${single ? `line ${start}` : `lines ${start}–${end}`}`;
  const subject = name[0].toUpperCase() + name.slice(1);
  const { notices: texts } = state.words;
  if ((result.state !== 'text' && result.state !== 'large') || file.hunks.length === 0 || view.kind === 'image') {
    showNotice(fill(texts.noTextDiff, { file: change.path, lines: name }));
    return null;
  }
  const { positions, shown } = targetPositions(file, lines);
  const count = single ? 1 : 2;
  if (shown === 'none') {
    showNotice(fill(texts.linesNotInDiff, { lines: subject, count }));
    return null;
  }
  const notices = shown === 'some' ? [fill(texts.someLinesInDiff, { lines: name })] : [];
  if (result.state === 'large' && view.kind === 'lines') notices.push(fill(texts.selectedOnShow, { lines: shown === 'some' ? 'They' : subject, count }));
  if (notices.length > 0) showNotice(notices.join(' '));
  return { side, positions };
}

function selectLines(positions) {
  if (!active('whatChanged')) updateReport(selectedLines(state.diffShown?.file, positions));
}

// the report's note follows what the window shows
function updateReport(changes) {
  Object.assign(state.report, changes);
  const notes = active('notes') ? state.notes : null;
  state.report.note = notes === null ? null : reportedNote(notes.notes, notes.current, shownPlace(), state.report.file);
  clearTimeout(shareTimer);
  shareTimer = setTimeout(shareSelection, SHARE_DELAY);
}

async function shareSelection() {
  const report = state.report.commit === null && !state.report.uncommitted ? NO_SELECTION : { ...state.report };
  const key = JSON.stringify(report);
  if (key === state.shared) return;
  try {
    await sendSelection(report);
    state.shared = key;
    if (notice.textContent === SENT_NOTICE) showNotice('');
    if (state.shareFailure !== null && notice.textContent === state.shareFailure) showNotice('');
    state.shareFailure = null;
  } catch (error) {
    state.shareFailure = `Your selection couldn't be shared with agents: ${error.message}`;
    showNotice(state.shareFailure, { failure: true });
  }
}

// sends the report as shown, lines selected within the selection and share delays included, so the debounced share has nothing left to send
async function sendToAgent() {
  flushSelection();
  if (state.report.commit === null && !state.report.uncommitted) {
    showNotice(fill(state.words.notices.selectToSend, { tool: TOOL_NAMES.uncommitted }));
    return;
  }
  clearTimeout(shareTimer);
  const report = { ...state.report };
  try {
    await bridge.request('sendSelection', report);
    Object.assign(state, { shared: JSON.stringify(report), shareFailure: null });
    showNotice(SENT_NOTICE);
  } catch (error) {
    showNotice(`Your selection couldn't be sent: ${error.message}`, { failure: true });
  }
}

// sends what was right-clicked, then shares the window's own report again at once, so agents' reads keep describing what the window shows
async function sendNarrowed(scope) {
  const sent = narrowReport(state.report, scope);
  const shown = ['commit', 'parent', 'uncommitted', 'range'].every((key) => sent[key] === state.report[key]);
  if (shown && state.notes !== null && active('notes')) sent.note = reportedNote(state.notes.notes, state.notes.current, shownPlace(), sent.file);
  clearTimeout(shareTimer);
  try {
    await bridge.request('sendSelection', sent);
    Object.assign(state, { shared: JSON.stringify(sent), shareFailure: null });
  } catch (error) {
    showNotice(`Your selection couldn't be sent: ${error.message}`, { failure: true });
    shareSelection();
    return;
  }
  await shareSelection();
  if (state.shareFailure === null) showNotice(SENT_NOTICE);
}

// the Website toggle shows while Website preview is on, pressed while the view shows
function showWebsiteToggle() {
  websiteToggle.hidden = !active('sitePreview');
  websiteToggle.setAttribute('aria-pressed', String(state.site.open));
  websiteToggle.textContent = state.words.site.toggle;
  websiteToggle.title = state.words.site.toggleTitle;
}

function toggleSite() {
  if (state.site.open) closeSite();
  else openSite();
}

// the view takes the place of the files and diff panes or the one scroll, at a request's repository `path` or `comment` page, else the start
// page; a site not found, or whose read failed, is read again, and the working tree loads at a new origin, past the changes made while closed
function openSite(request = null) {
  const view = state.site;
  if (!active('sitePreview')) return;
  Object.assign(view, { request: request === null ? null : { ...request, place: scrollPlace() }, opened: null });
  if (!view.open) {
    view.open = true;
    view.generation += 1;
    panes.setWebsite(true);
    showWebsiteToggle();
    placeNotes();
  }
  const missing = view.read?.state === 'read' && view.read.root === null && view.shown?.state !== 'shown';
  if (view.read?.state === 'error' || missing) view.place = null;
  showSite();
  followSite();
  if (view.finding === null) findServers();
}

// its pages close, and its page comments go back to the panes; its reads go on while Website preview is on, for the one scroll's line
function closeSite() {
  const view = state.site;
  if (!view.open) return;
  if (view.pinMode) setPinMode(false);
  Object.assign(view, {
    open: false,
    request: null,
    shown: null,
    opened: null,
    loads: NO_LOADS,
    origin: null,
    lookup: null,
    finding: null,
    page: NO_PAGE,
    reloaded: null,
    current: { before: null, after: null },
    title: null,
    files: { before: null, after: null },
    selections: { before: null, after: null },
    pins: { before: new Map(), after: new Map() },
    pinsSent: { before: null, after: null },
    reveal: null,
    margin: null,
  });
  pollServers();
  panes.setWebsite(false);
  site.hide();
  showWebsiteToggle();
  placeNotes();
}

// Website preview turned on reads the site of what the window shows, opening the view for a Preview that turned it on; turned off, its
// reads still running are dropped
function followSiteTool() {
  const view = state.site;
  if (active('sitePreview')) {
    const { pending } = view;
    view.pending = null;
    if (pending !== null) openSite({ path: pending });
    else followSite();
    return;
  }
  siteReads += 1;
  Object.assign(view, { place: null, changesKey: null, read: null });
  showWebsiteLine();
}

// Preview in a file's header opens the view at its page, turning Website preview on first, as choosers do
async function previewChange(change) {
  if (active('sitePreview')) {
    openSite({ path: change.path });
    return;
  }
  state.site.pending = change.path;
  try {
    await bridge.request('setTool', { tool: 'sitePreview', on: true });
  } catch (error) {
    state.site.pending = null;
    showNotice(`${TOOL_NAMES.sitePreview} couldn't be turned on: ${error.message}`, { failure: true });
  }
}

// Quick Look in a file's header opens its versions in the app's window, as the window compares them
async function openQuickLook(change) {
  const { commit: hash, parent, uncommitted } = state.report;
  try {
    await bridge.request('openQuickLook', imageSides(change, { hash, parent, uncommitted }));
  } catch (error) {
    showNotice(error.message, { failure: true });
  }
}

// a Preview's page when it's in the site's folder, a stepped-to comment's page once its place shows, else the start page, with a notice for a
// page outside the folder
function openAt(found) {
  const view = state.site;
  const { request } = view;
  const comment = request?.comment === undefined ? null : (state.review?.comments.find((candidate) => candidate.key === request.comment) ?? null);
  if (comment !== null && view.place === scrollPlace() && notesOn([comment], shownPlace()).length > 0) {
    view.request = null;
    const side = comment.side === 'old' ? 'before' : 'after';
    const addresses = { before: comment.page, after: comment.page };
    // a side that moved on from the address it was last asked for is asked for it again
    if (SITE_SIDES.some((name) => view.addresses[name] === comment.page && (view.current[name] ?? comment.page) !== comment.page)) view.pick += 1;
    Object.assign(view, { addresses, current: { ...addresses }, title: null, shownSide: side });
    if (side === 'before') view.layout = 'single';
    return;
  }
  if (comment === null) view.request = null;
  const asked = request?.path !== undefined && request.place === view.place ? request.path : null;
  let start = asked === null ? null : askedAddress(asked, found);
  if (asked !== null && start === null) {
    const { notInFolder, notOnServer } = state.words.site;
    showNotice(found.root === null ? fill(notOnServer, { file: asked }) : fill(notInFolder, { file: asked, folder: found.root }));
  }
  start ??= startAddress(found.changed, { current: view.current.after, lastViewed: view.lastPage, pictures: found.pictured });
  Object.assign(view, { addresses: { before: start, after: start }, current: { before: start, after: start }, title: null, shownSide: 'after' });
}

// a file's address: a listed page's, else its path in the site's folder; null when neither tells it
function askedAddress(file, { root, pages }) {
  const folder = root ?? state.site.read.root;
  return pages.find(({ path }) => path === file)?.address ?? (folder === null ? null : pageAddress(file, folder));
}

// the stored width, layout, chosen folder or server and last page; one chosen in another page of the window reads the site again
function applySitePrefs(prefs) {
  const choice = siteChoice(prefs.window);
  Object.assign(state.site, {
    width: previewWidth(prefs.global.previewWidth),
    layout: previewLayout(prefs.global.previewLayout),
    lastPage: prefs.window.sitePage ?? null,
    viewed: prefs.window.sitePages ?? [],
  });
  if (JSON.stringify(choice) !== JSON.stringify(state.site.choice)) setSiteChoice(choice);
  else showSite();
}

// the site is read again for the choice, and its servers looked up; a chosen folder keeps the last servers in the menu
function setSiteChoice(choice) {
  const view = state.site;
  Object.assign(view, { choice, finding: null, lookup: choice.kind === 'folder' ? view.lookup : null });
  if (active('draftStatus')) {
    readWebsite();
    redrawDetails();
  }
  if (!active('sitePreview')) return;
  view.place = null;
  followSite();
  checkPictures();
}

// what the window shows, as previewSides takes it
function previewShown() {
  const { commit, parent } = state.report;
  if (state.view === 'uncommitted') return { view: 'uncommitted', base: parent };
  if (state.view === 'range') return { view: 'range', base: state.range.base, head: state.range.head };
  return { view: 'commit', commit, parent };
}

// why the changes of what the window shows failed to load, or null
function shownError() {
  if (state.view === 'uncommitted') return state.uncommittedError;
  if (state.view === 'range') return state.rangeError;
  return state.changesError;
}

// while Website preview is on, a new place reads its site once its changes load; the working tree's affected pages are read again when its
// changes change, keeping the address
function followSite() {
  const view = state.site;
  if (!active('sitePreview')) return;
  const place = scrollPlace();
  const fresh = place !== view.place;
  const changes = shownChanges();
  const error = shownError();
  view.place = place;
  if (fresh) {
    view.opened = null;
    findServers();
  }
  if ((state.view === 'commit' && state.report.commit === null) || error !== null || changes === null) {
    if (!fresh && changes === null && error === null) return;
    siteReads += 1;
    view.changesKey = null;
    if (state.view === 'commit' && state.report.commit === null) view.read = { state: 'none' };
    else view.read = error === null ? { state: 'loading', phase: 'root' } : { state: 'error', message: error.message };
    showSite();
    return;
  }
  const key = JSON.stringify(changes);
  if (!fresh && key === view.changesKey) return;
  const shown = previewShown();
  const sides = previewSides(shown);
  const keep = !fresh && view.read?.state === 'read' && sides.after.hash === null;
  view.changesKey = key;
  readSite({ place, shown, sides, changes, keep });
}

// reads where the After side's site is, what builds it and the pages the changes affect; `keep` keeps the last read's site shown meanwhile
async function readSite({ place, shown, sides, changes, keep }) {
  const read = ++siteReads;
  const view = state.site;
  const { choice } = view;
  const cacheKey = JSON.stringify([place, choice]);
  const phase = (name) => {
    if (read !== siteReads || keep) return;
    view.read = { state: 'loading', phase: name };
    showSite();
  };
  let found = siteCache.get(cacheKey);
  try {
    found ??= await siteFacts(sides.after.hash, choice, changes, phase);
  } catch (error) {
    if (read !== siteReads) return;
    view.read = { state: 'error', message: error.message };
    showSite();
    return;
  }
  if (sides.after.hash !== null) cacheSite(cacheKey, found);
  if (read !== siteReads) return;
  view.read = { state: 'read', shown, sides, changes, ...found };
  showSite();
}

// `siteFolder`'s facts at a version, null for the working tree, and the pages the changes affect, none for a site that needs its server
async function siteFacts(hash, choice, changes, phase) {
  const at = hash === null ? {} : { hash };
  const chosen = choice.kind === 'folder' ? choice.folder : null;
  phase('root');
  const { root, sizes, project } = await siteFolder(at, chosen);
  if (root === null || siteSource({ choice, root, built: project.built, servers: null }) !== 'files') return { root, sizes, project, pages: [] };
  phase('pages');
  const mentions = async (names) =>
    names.length === 0 ? null : parseMentions(await bridge.request('mentions', { ...at, root: root === '' ? undefined : root, names }), hash);
  const names = firstNames(changes, root);
  const first = await mentions(names);
  const second = first === null ? null : await mentions(secondNames(first, names));
  return { root, sizes, project, pages: affectedPages(changes, root, { first, second }) };
}

// the site's folder at a commit or in the working tree, the sizes of the index.html and package.json files found, and the project that builds the
// site Automatic detects
async function siteFolder(at, chosen) {
  const sizes = parseEntries(await bridge.request('entries', { ...at, paths: entriesPaths(chosen) }));
  const detected = detectRoot(sizes);
  const path = packagePath(detected);
  const read = sizes.has(path) ? await readPackage(at, path) : null;
  return { root: detectRoot(sizes, chosen), sizes, project: { folder: projectFolder(detected), ...(read ?? NO_PACKAGE) } };
}

// a package.json's scripts and framework, at a commit or in the working tree; null without a file to read
async function readPackage(at, path) {
  const text = pageSource(await bridge.request('content', { ...at, path }));
  return text === null ? null : parsePackage(text);
}

// looks up the worktree's servers while the view is open, unless a folder is chosen and Heres starts and runs none; one asked for while the same
// lookup runs follows it, and the promise settles once the last one asked for is done
async function findServers() {
  const view = state.site;
  if (!view.open || (view.choice.kind === 'folder' && !active('startPreview') && !runsServers())) return;
  const key = JSON.stringify([view.place, view.choice]);
  if (view.finding?.key === key) {
    view.finding.again = true;
    await view.finding.done;
    return;
  }
  const finding = { key, again: false, reloaded: view.reloaded?.due === true ? view.reloaded : null, done: null };
  view.finding = finding;
  finding.done = runLookup(finding);
  await finding.done;
}

async function runLookup(finding) {
  const view = state.site;
  let lookup;
  try {
    lookup = await lookUpServers(view.choice);
  } catch (error) {
    lookup = { error: fill(state.words.site.serversFailed, { error: error.message }) };
  }
  if (view.finding !== finding) return;
  Object.assign(view, { finding: null, lookup });
  if (lookup.error === undefined) view.serverRefusals = currentRefusals(view.serverRefusals, siteServerRows());
  showSite();
  // a site that shows without its servers only lacks them in the menu
  if (lookup.error !== undefined && view.shown.state !== 'error') showNotice(lookup.error, { failure: true });
  if (finding.reloaded !== null && finding.reloaded === view.reloaded) reloadRestarted();
  checkStartedPictures(lookup.servers ?? []);
  if (finding.again) await findServers();
}

// a server Heres started that runs since the last lookup can show the newest version's missing pictures
function checkStartedPictures(servers) {
  const view = state.site;
  const running = servers.filter(({ run }) => run?.phase === 'running').map(({ run }) => run.id);
  const started = running.some((id) => !view.runsSeen.has(id));
  view.runsSeen = new Set(running);
  if (started) checkPictures();
}

function siteServerRows() {
  return serverRows(state.site.lookup?.servers ?? [], { canStart: active('startPreview') });
}

// starts or stops a row's server; its button rests until the servers are looked up after the reply, and a refusal shows on the row
async function changeServer(server, kind, params) {
  const view = state.site;
  const key = rowKey(server);
  view.serverBusy.add(key);
  view.serverRefusals.delete(key);
  showSite();
  try {
    await bridge.request(kind, params);
  } catch ({ code, message }) {
    view.serverRefusals.set(key, { action: kind === 'startServer' ? 'start' : 'stop', code, message });
    showSite();
  }
  await findServers();
  view.serverBusy.delete(key);
  showSite();
}

// the servers, and the project in the folder where the picked one runs; null when that is the top level or has no package.json
async function lookUpServers(choice) {
  const found = parseServers(await bridge.request('servers'));
  const server = pickServer(found.servers, choice);
  const folder = server?.state === 'running' ? projectFolder(server.place) : '';
  const read = folder === '' ? null : await readPackage({}, packagePath(folder));
  return { ...found, project: read === null ? null : { folder, ...read } };
}

// looks for the servers again after a while when one starts, when the view shows that none runs, or pictures in its place, and while those Heres
// started stop after Start Preview is turned off; rests while the page is hidden
function pollServers() {
  const { shown, lookup } = state.site;
  const stopping = !active('startPreview') && runsServers();
  const delay = lookupDelay({ servers: lookup?.servers ?? [], waits: shown?.state === 'noServer' || shown?.awaitsServer === true || stopping });
  if (delay === serverDelay && (delay === null || serverTimer !== null)) return;
  clearTimeout(serverTimer);
  serverDelay = delay;
  serverTimer =
    delay === null
      ? null
      : setTimeout(() => {
          serverTimer = null;
          if (document.hidden) pollServers();
          else findServers();
        }, delay);
}

// whether the last lookup found a server Heres started, a failed one included
function runsServers() {
  return (state.site.lookup?.servers ?? []).some(({ run }) => run !== null);
}

// the version the uncommitted changes are compared with, null without one, and whether they are loaded and there are none
function newestVersion({ uncommitted, uncommittedError } = state) {
  return { newest: uncommitted?.kept?.hash ?? uncommitted?.head ?? null, unchanged: uncommittedError === null && uncommitted?.changes.length === 0 };
}

// Show the site now shows what the server runs: the uncommitted changes, or the newest version when nothing changed since
function showSiteNow() {
  const { newest, unchanged } = newestVersion();
  if (!unchanged || newest === null) enterMode();
  else if (state.view === 'commit') showCommit(newest);
  else leaveView(newest);
}

// takes the pictures the newest version lacks; called when the uncommitted changes or the history load, and when the site's choice or the mode changes
async function checkPictures() {
  try {
    await pictureRuns.check();
    state.pictures.problem = null;
  } catch (error) {
    state.pictures.problem = error.message;
  }
}

function takesPictures() {
  return active('sitePreview') && active('sitePictures');
}

// the newest version's pages to take, whatever is selected and with the Website view closed too; null unless the files are the version's, both
// loads agree on which that is, and its site shows from a server
async function planPictures() {
  const { choice, viewed } = state.site;
  const { newest, unchanged } = newestVersion();
  const loaded = state.refs !== null && state.uncommitted?.head === state.refs.head.hash && comparesWithNewest();
  if (!takesPictures() || !loaded || !unchanged || newest === null || choice.kind === 'folder') return null;
  const { root, project, changes } = await readPicturedSite(newest, choice);
  if (siteSource({ choice, root, built: project.built, servers: null }) === 'files') return null;
  const lookup = await lookUpServers(choice);
  const { server = null } = siteState({ choice, root, built: project.built, lookup, live: true });
  if (server === null) return null;
  const { folder, framework } = lookup.project ?? project;
  const folders = pageFolders(folder, framework);
  const files = folders.length === 0 ? [] : parseFiles(await bridge.request('siteFiles', { hash: newest, folders }));
  const pages = wantedPages({
    changed: routePages(changes, folder, framework).filter(({ reason }) => reason !== 'removed').map(({ address }) => address),
    viewed,
    all: routeAddresses(files, folder, framework),
    pictures: await loadPictures(newest),
    tried: pictureRuns.tried(newest),
  });
  state.pictures.choice = choice;
  return { hash: newest, origin: server.origin, pages };
}

// a version's site and its changes since its first parent, kept until another's are read
async function readPicturedSite(hash, choice) {
  const key = JSON.stringify([hash, choice]);
  if (picturedSite?.key === key) return picturedSite;
  const { parents } = state.byHash.get(hash) ?? parseCommit(await bridge.request('commit', { hash }));
  const changes = parseChanges(await bridge.request('changes', { hash, parent: parents[0] ?? 'empty' }));
  // without changes, the site's facts leave out the pages they affect
  const { root, project } = await siteFacts(hash, choice, [], () => {});
  picturedSite = { key, root, project, changes };
  return picturedSite;
}

// whether a version is still the newest and the files are still its own, read anew; not once the tools or the site's choice changed
async function isStillNewest(hash) {
  const { newest, unchanged } = newestVersion({ uncommitted: await readUncommitted(unsavedVersion()), uncommittedError: null });
  return takesPictures() && state.site.choice === state.pictures.choice && unchanged && newest === hash;
}

async function loadPictures(hash) {
  const pictures = parsePictures(await bridge.request('sitePictures', { hash }));
  state.pictures.kept.set(hash, pictures);
  showSite();
  return pictures;
}

// the versions whose pictures the Website view may show: its sides' while Version pictures is on, unless the site shows from files
function pictureVersions() {
  const { open, read, choice } = state.site;
  if (!open || !takesPictures() || read?.state !== 'read') return [];
  if (siteSource({ choice, root: read.root, built: read.project.built, servers: null }) === 'files') return [];
  return Object.values(read.sides).map((side) => side?.hash ?? null).filter((hash) => hash !== null);
}

// reads a version's pictures for the view; one whose read fails keeps those it had, or shows as having none
async function readPictures(hash) {
  const { kept, reading } = state.pictures;
  if (reading.has(hash)) return;
  reading.add(hash);
  try {
    await loadPictures(hash);
  } catch (error) {
    kept.set(hash, kept.get(hash) ?? []);
    showNotice(fill(state.words.site.picturesUnread, { error: error.message }), { failure: true });
    showSite();
  } finally {
    reading.delete(hash);
  }
}

// another window may have kept pictures while this worktree wasn't shown; the shown sides' stay until they are read again
function rereadPictures() {
  const { kept } = state.pictures;
  const shown = pictureVersions();
  for (const hash of [...kept.keys()]) if (!shown.includes(hash)) kept.delete(hash);
  shown.forEach(readPictures);
}

async function pictureKept(hash, address) {
  const { kept, failed } = state.pictures;
  failed.get(hash)?.delete(address);
  try {
    await loadPictures(hash);
  } catch {
    // read again when they are next needed
    kept.delete(hash);
    showSite();
  }
}

function pictureFailed(hash, address, message) {
  const { failed } = state.pictures;
  if (!failed.has(hash)) failed.set(hash, new Map());
  failed.get(hash).set(address, message);
  showSite();
}

// what the Website view shows of the site read: its files, a server's page, versions' pictures, or why none; `changed` are the changed pages, and
// `pictured` the pictures of the sides that show them
function siteShown() {
  const { read, lookup, choice, opened } = state.site;
  if (read?.state !== 'read') return { ...(read ?? { state: 'loading', phase: 'root' }), folders: [] };
  const { root, sizes, sides, project } = read;
  const { built } = project;
  const source = siteSource({ choice: { kind: 'automatic' }, root: detectRoot(sizes), built, servers: lookup?.servers ?? null });
  const servers = lookup?.servers ?? [];
  const common = { folders: folderMenu(sizes, choice, { servers, source }), servers, problem: lookup?.problem ?? null };
  const live = isLive(read.shown, newestVersion());
  const kept = Object.fromEntries(SITE_SIDES.map((side) => [side, takesPictures() ? (state.pictures.kept.get(sides[side]?.hash) ?? []) : []]));
  const { server = null, pictures = null, ...found } = siteState({
    choice, root, built, lookup, live, pictures: pictureSides({ live: false, sides, ...kept }),
  });
  if (found.state === 'files') return { ...common, state: 'shown', server, sides, root, pages: read.pages, changed: read.pages, pictured: [] };
  // the start page depends on the pictures, which come at once
  if (opened === null && pictureVersions().some((hash) => !state.pictures.kept.has(hash))) return { ...common, state: 'loading', phase: 'pictures' };
  if (server === null && pictures === null) return { ...common, ...found };
  const shownSides = pictures ?? pictureSides({ live: true, sides: { ...sides, after: { origin: server.origin } }, ...kept }).sides;
  const [before, after] = SITE_SIDES.map((side) => (shownSides[side] !== null && isPicture(shownSides[side]) ? kept[side] : []));
  const { folder, framework } = lookup?.project ?? project;
  const changed = routePages(read.changes, folder, framework);
  return {
    ...common,
    state: 'shown',
    server,
    sides: shownSides,
    root: null,
    pages: picturedPages(changed, before, after),
    changed,
    pictured: [...before, ...after],
    lacksEarlier: sides.before !== null && shownSides.before === null,
    offersNow: !live,
    awaitsServer: server === null && live && lookup !== null && lookup.error === undefined,
  };
}

// where the site shows from, 'files' until it's read
function shownSource() {
  const { read, choice, lookup } = state.site;
  if (read?.state !== 'read') return 'files';
  return siteSource({ choice, root: read.root, built: read.project.built, servers: lookup?.servers ?? null });
}

// a picture side's picture of the page it's at, or why it has none; null for any other side
function sidePicture(side) {
  const { shown, current, addresses } = state.site;
  if (!showsPicture(side)) return null;
  const version = shown.sides[side];
  const { kept, failed } = state.pictures;
  return pictureAt(current[side] ?? addresses[side], kept.get(version.pictures), failed.get(version.pictures) ?? new Map());
}

function cacheSite(key, found) {
  siteCache.delete(key);
  siteCache.set(key, found);
  if (siteCache.size > SITE_CACHE_SIZE) siteCache.delete(siteCache.keys().next().value);
}

// the view's state, and the one scroll's line, which shows whether or not the view does
function showSite() {
  const view = state.site;
  showWebsiteLine();
  if (!view.open) return;
  for (const hash of pictureVersions()) if (!state.pictures.kept.has(hash)) readPictures(hash);
  view.shown = siteShown();
  const rows = siteServerRows();
  startSite(view.shown);
  if (view.pinMode && view.shown.state === 'shown' && !offersPin(view.shown.sides)) {
    setPinMode(false);
    return;
  }
  pollServers();
  site.show({
    ...view.shown,
    pictures: Object.fromEntries(SITE_SIDES.map((side) => [side, sidePicture(side)])),
    takesPictures: takesPictures(),
    rows,
    offersServers: offersServers(rows, { source: shownSource() }),
    startsServers: active('startPreview'),
    serverBusy: view.serverBusy,
    serverRefusals: view.serverRefusals,
    chosen: view.choice.kind === 'folder' ? view.choice.folder : null,
    addresses: view.addresses,
    generation: view.generation,
    current: view.current.after ?? view.current.before ?? view.addresses.after,
    title: view.title,
    width: view.width,
    layout: view.layout,
    shownSide: view.shownSide,
    comments: siteMargin(),
    pinMode: view.pinMode,
    canComment: active('reviews'),
    pick: view.pick,
    words: state.words,
  });
  sendPins();
}

// opens the start page once per place, choice and source, a server's page and versions' pictures being one; a side of them that shows again, or
// something else than before, shows the page After was at
function startSite(shown) {
  const view = state.site;
  if (shown.state !== 'shown') {
    Object.assign(view, { loads: NO_LOADS, origin: null, reloaded: null });
    return;
  }
  const source = shown.root === null ? 'server' : 'files';
  const origin = shown.server?.origin ?? null;
  const loads = Object.fromEntries(SITE_SIDES.map((side) => [side, JSON.stringify(shown.sides[side])]));
  if (view.opened !== source) {
    view.opened = source;
    // neither a server's page nor a picture has a file
    if (source === 'server') Object.assign(view, { files: { before: null, after: null }, selections: { before: null, after: null } });
    openAt(shown);
  } else if (source === 'server') {
    const address = view.current.after ?? view.addresses.after;
    for (const side of SITE_SIDES) {
      if (loads[side] === view.loads[side]) continue;
      Object.assign(view, { addresses: { ...view.addresses, [side]: address }, current: { ...view.current, [side]: address } });
    }
  }
  // another server's page loads from it, with nothing to compare
  if (origin !== view.origin) view.reloaded = null;
  Object.assign(view, { loads, origin });
}

// each side's cards and editor in margin order while the window has a review, an editor, pin mode or a comment being made, else null; the same
// nodes while what they show is the same, so an editor isn't drawn again as its text changes
function siteMargin() {
  const view = state.site;
  if (!active('reviews') || (state.review === null && state.editor === null && !view.pinMode && !view.commenting)) {
    view.margin = null;
    return null;
  }
  const shown = shownPlace();
  const items = [...(state.review?.comments ?? []), ...(state.editor?.key === null ? [state.editor.place] : [])];
  const sideBySide = view.layout !== 'single' || view.shown?.sides?.before == null;
  const from = new Map(olderOnShown().map((comment) => [comment, commentFrom(comment)]));
  const older = [...from.keys()];
  const onSide = (side) => commentsOnSide(items, { shown, previewSide: side, place: shownPage(side), older });
  const ordered = Object.fromEntries(SITE_SIDES.map((side) => [side, marginOrder(onSide(side), showsPicture(side) ? NO_PINS : view.pins[side])]));
  const entries = keepEditor(ordered, state.editor?.place ?? null, sideBySide ? null : view.shownSide);
  const fromKeys = [...from].map(([comment, text]) => [comment.key, text]);
  const key = JSON.stringify({ entries, fromKeys, sideBySide, current: state.currentComment });
  if (view.margin?.key === key && view.margin.editor === state.editor && view.margin.words === state.words) return view.margin.comments;
  const node = (side) => ({ comment, located }) =>
    commentNode(comment, {
      label: commentLabel(comment, { placement: 'margin', kind: shown?.kind ?? null, located }, state.words),
      side: sideBySide ? state.words.site[side] : null,
      from: from.get(comment) ?? null,
      located,
      current: comment.key === state.currentComment,
      quoted: false,
      editor: state.editor,
      actions: commentActions,
      words: state.words,
    });
  const comments = Object.fromEntries(SITE_SIDES.map((side) => [side, entries[side].map(node(side))]));
  view.margin = { key, editor: state.editor, words: state.words, comments };
  return comments;
}

// each loaded side's pins, sent when they change, and none for a picture; a comment to reveal goes with its side's pins once that side's page shows it
function sendPins() {
  const view = state.site;
  if (!view.open) return;
  const shown = shownPlace();
  const comments = active('reviews') ? (state.review?.comments ?? []) : [];
  const older = olderOnShown();
  for (const side of SITE_SIDES) {
    const place = shownPage(side);
    if (place === null) continue;
    const onSide = (items, earlier = []) => commentsOnSide(items, { shown, previewSide: side, place, older: earlier });
    const listed = onSide(comments, older);
    const editor = active('reviews') && state.editor !== null && onSide([state.editor.place]).length > 0 ? state.editor : null;
    const params = pinsParams(side, listed, { current: state.currentComment, editor });
    let reveal = null;
    if (view.reveal !== null && listed.some((comment) => comment.key === view.reveal)) {
      reveal = params.pins.some((pin) => pin.key === view.reveal) ? view.reveal : null;
      view.reveal = null;
    }
    if (showsPicture(side)) {
      view.pinsSent[side] = null;
      continue;
    }
    const key = JSON.stringify(params);
    if (key === view.pinsSent[side] && reveal === null) continue;
    view.pinsSent[side] = key;
    bridge
      .request('previewPins', reveal === null ? params : { ...params, reveal })
      .catch((error) => showNotice(fill(state.words.site.pinsFailed, { error: error.message }), { failure: true }));
  }
}

// Pin turns pin mode on in the live pages, or off; it ends on its own once something is pinned or Esc is pressed in a page
async function setPinMode(on) {
  state.site.pinMode = on;
  showSite();
  try {
    await bridge.request('previewPinMode', { on });
  } catch (error) {
    state.site.pinMode = false;
    showSite();
    showNotice(fill(state.words.site.pinFailed, { error: error.message }), { failure: true });
  }
}

// what the user marks in a live page: a selection kept for Comment, a pin that opens the editor, the pins found, a pin clicked, and pin mode ended
function previewMark({ side, kind, ...mark }) {
  const view = state.site;
  if (!view.open || !SITE_SIDES.includes(side)) return;
  if (kind === 'selection') view.selections[side] = reportedSelection(view.selections[side], markOf(mark), ++view.marked);
  if (kind === 'pins') {
    view.pins[side] = new Map(mark.pins.map(({ key, found, top }) => [key, { found, top }]));
    showSite();
  }
  if (kind === 'pin' || kind === 'pinModeEnded') {
    view.pinMode = false;
    showSite();
  }
  if (kind === 'pin') siteComment(markOf(mark), side, { pinned: true });
  if (kind === 'pinClicked' && state.review?.comments.some((comment) => comment.key === mark.key)) {
    Object.assign(state, { currentComment: mark.key, commentReveal: null });
    showReview();
    site.revealComment(mark.key);
  }
}

function markOf({ quote, element, rect }) {
  return { quote, element, rect };
}

// the one scroll's Website line names the pages the selection affects while Website preview is on
function showWebsiteLine() {
  const { read } = state.site;
  const text = active('sitePreview') && read?.state === 'read' ? scrollLine(linePages(read), state.words) : null;
  scroll.setWebsite(text === null ? null : { text, onPreview: () => openSite() });
}

// a site that needs its server lists the pages its package.json tells, without a lookup, for what the server can show
function linePages(read) {
  const { root, project, changes, pages } = read;
  if (siteSource({ choice: state.site.choice, root, built: project.built, servers: null }) !== 'server') return pages;
  return isLive(read.shown, newestVersion()) ? routePages(changes, project.folder, project.framework) : [];
}

// whether a popover or dialog is open over the page
function covered() {
  return document.querySelector(':popover-open, dialog[open]') !== null;
}

// a picked page loads on both sides, even the address they were last asked for once they moved on from it
function loadSiteAddress(address) {
  const view = state.site;
  Object.assign(view, { addresses: { before: address, after: address }, current: { before: address, after: address }, title: null });
  view.pick += 1;
  showSite();
}

// each working-tree change reloads the working side, After, at its current address and a new origin, or a server's page when the change is one
// it shows; Before stays as it is
function reloadWorkingSite() {
  const view = state.site;
  if (!view.open || view.shown?.state !== 'shown') return;
  if (view.shown.server !== null) {
    reloadChangedPage(Date.now());
    return;
  }
  if (view.shown.sides.after.hash !== null) return;
  view.generation += 1;
  view.addresses = { ...view.addresses, after: view.current.after ?? view.addresses.after };
  showSite();
}

// reloads a server's page for a change by the reload rule, and looks the server up again a while later
async function reloadChangedPage(changedAt) {
  const view = state.site;
  if (view.page.updatesItself) return;
  const { origin } = view.shown.server;
  let lastActivity;
  try {
    lastActivity = parseActivity(await bridge.request('activity'));
  } catch (error) {
    showNotice(activityFailed(error), { failure: true });
    return;
  }
  if (view.shown?.server?.origin !== origin || !reloadsPage({ ...view.page, changedAt, lastActivity })) return;
  const reloaded = { instance: view.shown.server.instance, due: false };
  view.reloaded = reloaded;
  reloadServerPage();
  setTimeout(() => {
    if (view.reloaded !== reloaded) return;
    reloaded.due = true;
    findServers();
  }, RESTART_MS);
}

// a server whose processes changed since the reload restarted after it, so its page is reloaded once more
function reloadRestarted() {
  const view = state.site;
  const { instance } = view.reloaded;
  view.reloaded = null;
  if (view.shown.server != null && view.shown.server.instance !== instance) reloadServerPage();
}

function reloadServerPage() {
  // marked before the app says so, so another change doesn't reload it meanwhile
  state.site.page = pageAfter(state.site.page, { state: 'loading' }, Date.now());
  sendPreviewCommand('reload');
}

// a side's state shows in its box; a loaded side's address is its current one, with the file served for it and no selection, and After's is the
// last page viewed, among the last ones when it's live
function previewEvent({ side, state: sideState, address, title, message, file, updatesItself }) {
  const view = state.site;
  if (!view.open || !SITE_SIDES.includes(side)) return;
  site.setSideState(side, { state: sideState, message });
  if (side === 'after') view.page = pageAfter(view.page, { state: sideState, updatesItself: updatesItself === true }, Date.now());
  if (side === 'after' && sideState === 'failed' && view.shown?.server != null) findServers();
  if (sideState !== 'loaded' || typeof address !== 'string') return;
  view.current = { ...view.current, [side]: address };
  view.files = { ...view.files, [side]: typeof file === 'string' ? file : null };
  view.selections = { ...view.selections, [side]: null };
  if (side === 'after') view.title = title ?? null;
  showSite();
  if (side !== 'after') return;
  const viewed = view.shown.server == null ? view.viewed : viewedPages(view.viewed, address);
  const moved = JSON.stringify(viewed) !== JSON.stringify(view.viewed);
  if (address === view.lastPage && !moved) return;
  Object.assign(view, { lastPage: address, viewed });
  saveSitePrefs({ window: { sitePage: address, ...(moved && { sitePages: viewed }) } }, 'pageNotSaved');
}

async function sendFrames(params) {
  try {
    await bridge.request('preview', { ...params, pick: state.site.pick });
  } catch (error) {
    showNotice(fill(state.words.site.previewFailed, { error: error.message }), { failure: true });
  }
}

async function sendPreviewCommand(command) {
  try {
    await bridge.request('previewCommand', { command });
  } catch (error) {
    showNotice(fill(state.words.site.commandFailed, { command: state.words.site[command], error: error.message }), { failure: true });
  }
}

// Automatic clears the choice, a folder or a server sets it, and Other Folder… asks the app for a folder
async function chooseSiteFolder(item) {
  let choice = { kind: 'automatic' };
  if (item.kind === 'folder') choice = { kind: 'folder', folder: item.folder };
  if (item.kind === 'server') choice = { kind: 'server', key: item.key };
  if (item.kind === 'other') {
    let folder;
    try {
      ({ path: folder } = await bridge.request('chooseSiteFolder'));
    } catch (error) {
      showNotice(fill(state.words.site.folderFailed, { error: error.message }), { failure: true });
      return;
    }
    if (folder === null) return;
    choice = { kind: 'folder', folder };
  }
  saveSitePrefs({ window: choicePrefs(choice) }, 'folderNotSaved');
  setSiteChoice(choice);
}

async function saveSitePrefs(prefs, failure) {
  try {
    await bridge.request('setPrefs', prefs);
  } catch (error) {
    showNotice(fill(state.words.site[failure], { error: error.message }), { failure: true });
  }
}

async function saveLayout(diffLayout) {
  try {
    await bridge.request('setPrefs', { global: { diffLayout } });
    showNotice('');
  } catch (error) {
    showNotice(fill(state.words.notices.layoutNotSaved, { error: error.message }), { failure: true });
  }
}

async function saveImageLayout(value) {
  try {
    await bridge.request('setPrefs', { global: { imageLayout: value } });
    showNotice('');
  } catch (error) {
    showNotice(fill(state.words.notices.imageLayoutNotSaved, { error: error.message }), { failure: true });
  }
}

async function saveScope() {
  try {
    await bridge.request('setPrefs', { repo: { scope: state.scope } });
    return true;
  } catch (error) {
    showNotice(fill(state.words.notices.scopeNotSaved, { error: error.message }), { failure: true });
    return false;
  }
}

// the window's pane sizes, else the ones this worktree stored before a window's worktrees shared them
function storedSplits(prefs) {
  return prefs.window.splits ?? prefs.repo.splits;
}

async function saveSplits(splits) {
  try {
    await bridge.request('setPrefs', { window: { splits } });
    showNotice('');
  } catch (error) {
    showNotice(`The pane sizes couldn't be saved: ${error.message}`, { failure: true });
  }
}

async function saveColumns(logColumns) {
  try {
    await bridge.request('setPrefs', { global: { logColumns } });
    showNotice('');
  } catch (error) {
    showNotice(`The column widths couldn't be saved: ${error.message}`, { failure: true });
  }
}

function focusSearch() {
  search.focus();
  search.select();
}

// a page shown again takes the pane sizes and column widths another page may have changed, then reloads as on refresh
async function showAgain() {
  try {
    const prefs = await bridge.request('prefs');
    panes.set(storedSplits(prefs));
    log.setColumns(prefs.global.logColumns);
    applySitePrefs(prefs);
  } catch (error) {
    showNotice(`The pane sizes and column widths couldn't be read: ${error.message}`, { failure: true });
  }
  reload();
}

function reload() {
  const full = overview.isOpen() || drafts.isOpen() ? bridge.request('worktrees', { full: true }) : null;
  load(full);
  loadUncommitted();
  loadActivity();
  refreshRange();
  if (full !== null) loadOverview(full);
  if (branches.isOpen() && active('switch')) loadTracks();
}

scopeSelect.addEventListener('change', async () => {
  state.scope = scopeSelect.value;
  load();
  if (await saveScope()) showNotice('');
});

followHead.addEventListener('change', async () => {
  if (followHead.checked && state.byHash.has(state.head)) showCommit(state.head);
  try {
    await bridge.request('setPrefs', { repo: { followHead: followHead.checked } });
    showNotice('');
  } catch (error) {
    showNotice(fill(state.words.notices.followNotSaved, { error: error.message }), { failure: true });
  }
});

// the toggles and the range's close button take no focus, so the log keeps it
for (const button of [uncommittedToggle, rangeButton, rangeClose, agentsToggle, websiteToggle]) {
  button.addEventListener('mousedown', (event) => event.preventDefault());
}
uncommittedToggle.addEventListener('click', toggleMode);
websiteToggle.addEventListener('click', toggleSite);
agentsToggle.addEventListener('click', toggleAgents);
rangeButton.addEventListener('click', toggleRange);
rangeClose.addEventListener('click', () => {
  closeRange();
  load();
});

cleanupOpen.addEventListener('click', openCleanup);
noticeAction.addEventListener('click', runNoticeAction);

search.addEventListener('input', applyFilter);
search.addEventListener('keydown', (event) => {
  if (event.key !== 'Escape') return;
  event.preventDefault();
  clearSearch();
  log.focus();
});

document.addEventListener('keydown', (event) => {
  if (!event.metaKey || event.altKey || event.ctrlKey || event.key.toLowerCase() !== 'f') return;
  event.preventDefault();
  if (active('laneGraph')) focusSearch();
});

// a focused text field keeps ⌘↩ and ⇧⌘↩ from reaching the menu; a key the page handles doesn't reach it either, so each press sends once
// the editor saves on ⌘↩; a key whose tool is off offers it, and before the mode is read does nothing
document.addEventListener('keydown', (event) => {
  if (!event.metaKey || event.altKey || event.ctrlKey || event.key !== 'Enter') return;
  const shift = event.shiftKey;
  if (!shift && event.target.closest?.('.comment-editor')) return;
  const tool = keyTool({ shift });
  if (!active(tool)) {
    event.preventDefault();
    if (state.ready) offer({ arrived: shift ? 'review' : 'selection', tool });
    return;
  }
  if (shift && !event.target.matches?.('textarea, input[type="search"]')) return;
  event.preventDefault();
  if (shift) sendReview();
  else sendToAgent();
});

// Esc ends pin mode, else closes the Website view, unless a field, popover or dialog takes it
document.addEventListener('keydown', (event) => {
  if (event.key !== 'Escape' || event.defaultPrevented || !state.site.open || covered()) return;
  if (event.target.matches?.('input, textarea, select')) return;
  event.preventDefault();
  if (state.site.pinMode) setPinMode(false);
  else closeSite();
});

// a file drag over the page never navigates it: a drop gives a picture to a comment, unless a dialog is open; `dragTarget` is the element the drag
// entered last, which it leaves last when it leaves the page
let dragTarget = null;
for (const type of ['dragenter', 'dragover']) {
  document.addEventListener(type, (event) => {
    if (!holdsFiles(event)) return;
    event.preventDefault();
    if (type === 'dragenter') dragTarget = event.target;
    const takes = document.querySelector('dialog[open]') === null;
    event.dataTransfer.dropEffect = takes ? 'copy' : 'none';
    if (!takes || !active('reviews')) dropOverlay.hide();
    else dropOverlay.show(editorShown() ? state.words.review.dropOnComment : state.words.review.dropToComment);
  });
}
document.addEventListener('dragleave', (event) => {
  if (event.target === dragTarget) dropOverlay.hide();
});
document.addEventListener('drop', (event) => {
  dropOverlay.hide();
  if (!holdsFiles(event)) return;
  event.preventDefault();
  dropPicture([...event.dataTransfer.files]);
});

function holdsFiles(event) {
  return event.dataTransfer?.types.includes('Files') === true;
}

// WebKit's menu stays only in the text fields; the views that show Heres' menus have already prevented it
document.addEventListener('contextmenu', (event) => {
  if (!event.target.matches?.('textarea, input[type="search"]')) event.preventDefault();
});

// a command none of whose tools is active does nothing
bridge.onEvent((event) => {
  if (event.type === 'command' && !(commandTools(event.name)?.some(active) ?? true)) return;
  if (event.type === 'modeChanged') reloadMode();
  if (event.type === 'versionNotes' && state.ready) versionNotesChanged();
  if (event.type === 'keptVersionsChanged' && state.ready) {
    loadKeptVersions();
    load();
  }
  if (event.type === 'refresh' && state.ready) reload();
  if (event.type === 'shown' && state.ready) {
    site.report();
    showAgain();
    findServers();
    rereadPictures();
  }
  if (event.type === 'workingTree' && state.ready) {
    loadUncommitted();
    refreshRange();
    reloadWorkingSite();
    findServers();
  }
  if (event.type === 'serversChanged' && state.ready) findServers();
  if (event.type === 'preview') previewEvent(event);
  if (event.type === 'previewMark') previewMark(event);
  if (event.type === 'command' && event.name === 'toggleWebsite') toggleSite();
  if (event.type === 'command' && event.name === 'toggleUncommitted') toggleMode();
  if (event.type === 'navigate' && state.ready) navigateToPending();
  if (event.type === 'command' && event.name === 'focusSearch') focusSearch();
  if (event.type === 'command' && event.name === 'toggleDiffLayout') (active('whatChanged') ? scroll : diff).toggleLayout();
  if (event.type === 'command' && ['fetch', 'pull', 'getLatest'].includes(event.name)) runAction(event.name);
  if (event.type === 'command' && event.name === 'cleanUp') openCleanup();
  if (event.type === 'command' && event.name === 'switchBranch') openSwitcher();
  if (event.type === 'command' && event.name === 'newBranch') newBranchAtHead();
  if (event.type === 'command' && event.name === 'sendSelection') sendToAgent();
  if (event.type === 'command' && event.name === 'nextNote') stepNote(1);
  if (event.type === 'command' && event.name === 'previousNote') stepNote(-1);
  if (event.type === 'command' && event.name === 'addComment') addComment();
  if (event.type === 'command' && event.name === 'sendReview') sendReview();
  if (event.type === 'command' && event.name === 'copyMessage') copyMessage();
  if (event.type === 'command' && event.name === 'nextComment') stepComment(1);
  if (event.type === 'command' && event.name === 'previousComment') stepComment(-1);
  if (event.type === 'replies') takeReplies();
  if (event.type === 'agentStatus' && state.ready) loadAgentStatus();
});

diff.clear();
start();
