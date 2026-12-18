/** Slides view: draws a deck's slides as cards with their content and speaker notes, changes marked, folds and the counts line. */

import { proseBlocks } from './prose-view.js';
import { selectedUnitRuns } from './selected-text.js';
import { countsText, foldSlides } from './slides-diff.js';
import { fill } from './words.js';

const CARD_MARKS = { changed: 'slides-card-changed', removed: 'slides-card-removed', added: 'slides-card-added' };

/** Creates the Slides view in `root`; it reports a fold opened or closed by the rows it holds, and a slide's Comment as `{ at, rect }`. */
export function createSlidesView(root, { onToggleFold = () => {}, onCommentUnit = () => {} } = {}) {
  root.classList.add('slides-view');
  let shown = null;

  // a whole deck added or removed shows every slide unmarked; a deck whose slides are all the same folds them into one, but for slides holding cards
  // or the outline
  function draw() {
    const { slides, words, top, cards, current, openRows } = shown;
    const content = element('div', 'slides-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const { items, status } = slides;
    const indices = new Map(items.map((item, at) => [item, at]));
    if (items.length === 0) {
      content.append(element('div', 'slides-message', words.slides.noSlides));
    } else if (status !== 'changed') {
      content.append(...items.map((item, at) => slideCard(item, at, false)));
    } else {
      const line = slides.sameContent ? words.slides.sameContent : countsText(slides.counts, words);
      if (line !== '') content.append(element('div', 'slides-counts', line));
      const kept = [...cards.keys(), ...(current === null ? [] : [current])].flatMap((at) => items[at]?.rows.slice(0, 1) ?? []);
      for (const item of foldSlides(items, [...openRows, ...kept])) {
        content.append(item.kind === 'fold' ? foldButton(item, words) : slideCard(item, indices.get(item), true));
      }
    }
    root.replaceChildren(content);
  }

  // a slide's label, content and speaker notes, each document drawn whole so a slide never folds within itself, then its cards
  function slideCard(item, at, marked) {
    const { words, loadImage, cards, current, commenting } = shown;
    const classes = ['slides-card', marked ? CARD_MARKS[item.kind] : null, at === current ? 'slides-current' : null];
    const card = element('div', classes.filter(Boolean).join(' '));
    card.dataset.unit = String(at);
    if (item.kind === 'removed') card.dataset.unitRemoved = '';
    const label = labelNode(item, words);
    if (commenting) label.append(commentButton(card, at, words));
    card.append(label, documentNode(item.content, words, loadImage));
    if (item.notes.items.length > 0) {
      card.append(element('div', 'slides-notes-label', words.slides.notes), documentNode(item.notes, words, loadImage, 'slides-notes'));
    }
    const under = cards.get(at) ?? [];
    if (under.length > 0) card.append(cardsBlock(under, 'slides-cards'));
    return card;
  }

  // Comment at a label's end, shown while the pointer is on the label; it takes no focus, and gives the slide's visible rectangle without its cards
  function commentButton(card, at, words) {
    const controls = element('span', 'unit-controls');
    const button = element('button', 'prose-change-action', words.review.commentUnit);
    button.title = words.review.commentSlide;
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', () => onCommentUnit({ at, rect: visibleRect(card) }));
    controls.append(button);
    return controls;
  }

  function visibleRect(card) {
    const box = card.getBoundingClientRect();
    const cards = card.querySelector(':scope > .slides-cards');
    const area = root.getBoundingClientRect();
    const [left, top] = [Math.max(box.left, area.left, 0), Math.max(box.top, area.top, 0)];
    const end = cards === null ? box.bottom : cards.getBoundingClientRect().top;
    const [right, bottom] = [Math.min(box.right, area.right, window.innerWidth), Math.min(end, area.bottom, window.innerHeight)];
    return { x: left, y: top, width: Math.max(right - left, 0), height: Math.max(bottom - top, 0) };
  }

  function foldButton(fold, words) {
    const button = element('button', 'slides-fold', fill(words.slides.fold, { count: fold.items.length }));
    button.addEventListener('click', () => onToggleFold(fold.items.flatMap((item) => item.rows)));
    return button;
  }

  return {
    /** Draws a `slidesDiff` result with the top's nodes, cards at slides' ends by index, the outlined slide, opened folds' rows and the pictures' loader. */
    show({ slides, words, top = [], cards = new Map(), current = null, commenting = false, openRows = [], loadImage = null }) {
      shown = { slides, words, top, cards, current, commenting, openRows, loadImage };
      draw();
    },
    /** Outlines slide `at`, or none for null, without drawing again. */
    setCurrent(at) {
      if (shown === null) return;
      shown.current = at;
      for (const node of root.querySelectorAll('.slides-card[data-unit]')) node.classList.toggle('slides-current', Number(node.dataset.unit) === at);
    },
    /** Scrolls slide `at` into view; returns false when it doesn't show. */
    revealUnit(at) {
      const node = root.querySelector(`.slides-card[data-unit="${at}"]`);
      node?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      return node !== null;
    },
    /** The selected text by slide, deleted text marked, with its rectangle in the page's viewport; null for none. */
    selectedRuns() {
      return selectedUnitRuns(root);
    },
    /** Empties the view, for a view whose root leaves the page. */
    dispose() {
      shown = null;
      root.replaceChildren();
    },
  };
}

// "Slide 4, was 3" for a pair whose position changed, a removed slide by its old position, and Hidden inserted or struck through as it changed
function labelNode(item, words) {
  const node = element('div', 'slides-label');
  const [old, updated] = item.kind === 'removed' || item.kind === 'added' ? [item.slide, item.slide] : [item.old, item.new];
  const moved = old.position !== updated.position;
  node.append(fill(words.slides[moved ? 'moved' : 'label'], { number: updated.position, old: old.position }));
  if (old.hidden || updated.hidden) {
    const tag = old.hidden === updated.hidden ? 'span' : updated.hidden ? 'ins' : 'del';
    const mark = element(tag, 'slides-hidden', words.slides.hidden);
    if (tag !== 'span') mark.classList.add(tag === 'ins' ? 'prose-insert' : 'prose-delete');
    node.append(mark);
  }
  return node;
}

function documentNode(prose, words, loadImage, className = 'slides-body') {
  const node = element('div', className);
  const openRows = prose.items.flatMap((item) => item.rows);
  node.append(proseBlocks({ prose, docKind: 'slides', words, loadImage, openRows }));
  return node;
}

function cardsBlock(cards, modifier) {
  const block = element('div', `diff-notes ${modifier}`);
  block.append(...cards);
  return block;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
