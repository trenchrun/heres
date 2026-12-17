/** Slides view: draws a deck's slides as cards with their content and speaker notes, changes marked, folds and the counts line. */

import { proseBlocks } from './prose-view.js';
import { countsText, foldSlides } from './slides-diff.js';
import { fill } from './words.js';

const CARD_MARKS = { changed: 'slides-card-changed', removed: 'slides-card-removed', added: 'slides-card-added' };

/** Creates the Slides view in `root`; `onToggleFold(rows)` reports a fold opened or closed by the rows it holds. */
export function createSlidesView(root, { onToggleFold = () => {} } = {}) {
  root.classList.add('slides-view');

  // a whole deck added or removed shows every slide unmarked; a deck whose slides are all the same folds them into one
  function draw({ slides, words, top, openRows, loadImage }) {
    const content = element('div', 'slides-content');
    if (top.length > 0) content.append(cardsBlock(top, 'diff-notes-top'));
    const { items, status } = slides;
    if (items.length === 0) {
      content.append(element('div', 'slides-message', words.slides.noSlides));
    } else if (status !== 'changed') {
      content.append(...items.map((item) => slideCard(item, { words, loadImage, marked: false })));
    } else {
      const line = slides.sameContent ? words.slides.sameContent : countsText(slides.counts, words);
      if (line !== '') content.append(element('div', 'slides-counts', line));
      for (const item of foldSlides(items, openRows)) {
        content.append(item.kind === 'fold' ? foldButton(item, words) : slideCard(item, { words, loadImage, marked: true }));
      }
    }
    root.replaceChildren(content);
  }

  function foldButton(fold, words) {
    const button = element('button', 'slides-fold', fill(words.slides.fold, { count: fold.items.length }));
    button.addEventListener('click', () => onToggleFold(fold.items.flatMap((item) => item.rows)));
    return button;
  }

  return {
    /** Draws a `slidesDiff` result with the top's nodes, the opened folds' rows and the loader of the decks' pictures. */
    show({ slides, words, top = [], openRows = [], loadImage = null }) {
      draw({ slides, words, top, openRows, loadImage });
    },
    /** Empties the view, for a view whose root leaves the page. */
    dispose() {
      root.replaceChildren();
    },
  };
}

// a slide's label, content and speaker notes, each document drawn whole so a slide never folds within itself
function slideCard(item, { words, loadImage, marked }) {
  const card = element('div', ['slides-card', marked ? CARD_MARKS[item.kind] : null].filter(Boolean).join(' '));
  card.append(labelNode(item, words), documentNode(item.content, words, loadImage));
  if (item.notes.items.length > 0) {
    card.append(element('div', 'slides-notes-label', words.slides.notes), documentNode(item.notes, words, loadImage, 'slides-notes'));
  }
  return card;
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
