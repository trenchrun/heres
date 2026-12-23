/** The user's pictures in the page: a thumbnail with its mark, the marker that draws one, and the overlay of a file drag. */

import { markBox, markFromDrag } from './pictures.js';

/** A picture's thumbnail at most `maxHeight` CSS px high, sized from its pixels before it loads, with its mark drawn over it. */
export function pictureThumbnail(picture, { url, alt, maxHeight }) {
  const { width, height, rect } = picture;
  const box = element('div', 'picture-box picture-thumbnail');
  box.style.width = `min(100%, ${Math.min(width, (maxHeight * width) / height)}px)`;
  box.style.aspectRatio = `${width} / ${height}`;
  if (url === null) {
    box.classList.add('missing');
    box.append(element('span', 'picture-missing', alt));
    return box;
  }
  const image = element('img');
  Object.assign(image, { src: url, alt, draggable: false });
  box.append(image);
  if (rect !== null) box.append(pictureMark(markBox(rect, picture)));
  return box;
}

/** The text that stands for a picture the user added, with or without a mark. */
export function pictureAlt(picture, words) {
  return picture.rect === null ? words.review.pictureAlt : words.review.markedPictureAlt;
}

/** A mark's outline at a `markBox`, for a positioned box that is exactly its picture's size. */
export function pictureMark(box) {
  const mark = element('div', 'picture-mark');
  placeMark(mark, box);
  return mark;
}

/** The marker: a dialog over the page in which a drag marks an area of a picture. */
export function createPictureMarker(root) {
  const dialog = element('dialog', 'picture-marker');
  const hint = element('div', 'picture-marker-hint');
  const stage = element('div', 'picture-marker-stage');
  const box = element('div', 'picture-box picture-marker-box');
  const image = element('img');
  image.draggable = false;
  const mark = element('div', 'picture-mark');
  const clear = element('button', 'picture-marker-clear');
  const cancel = element('button', 'picture-marker-cancel');
  const done = element('button', 'picture-marker-done');
  const buttons = element('div', 'picture-marker-buttons');
  box.append(image, mark);
  stage.append(box);
  buttons.append(clear, cancel, done);
  dialog.append(hint, stage, buttons);
  root.append(dialog);
  let shown = null;
  let rect = null;
  let dragStart = null;
  let pressedOutside = false;

  function draw(drawn) {
    mark.hidden = drawn === null;
    if (drawn !== null) placeMark(mark, markBox(drawn, shown.picture));
    clear.disabled = rect === null;
  }

  function point(event) {
    const { left, top } = box.getBoundingClientRect();
    return { x: event.clientX - left, y: event.clientY - top };
  }

  const dragged = (event) => markFromDrag(dragStart, point(event), box.getBoundingClientRect(), shown.picture);

  function endDrag() {
    dragStart = null;
    if (shown !== null) draw(rect);
  }

  function close() {
    if (dialog.open) dialog.close();
  }

  // closing first gives the focus back to the editor's text before the editor is drawn again
  function finish() {
    const { onDone } = shown;
    const drawn = rect;
    close();
    onDone(drawn);
  }

  box.addEventListener('pointerdown', (event) => {
    if (event.button !== 0) return;
    event.preventDefault();
    box.setPointerCapture(event.pointerId);
    dragStart = point(event);
  });
  box.addEventListener('pointermove', (event) => {
    if (dragStart !== null) draw(dragged(event) ?? rect);
  });
  box.addEventListener('pointerup', (event) => {
    if (dragStart === null) return;
    rect = dragged(event) ?? rect;
    endDrag();
  });
  for (const type of ['pointercancel', 'lostpointercapture']) box.addEventListener(type, endDrag);

  // a drag that starts on the picture can end outside it, which isn't a click there
  const isOutside = ({ target }) => target === dialog || target === stage;
  dialog.addEventListener('pointerdown', (event) => {
    pressedOutside = isOutside(event);
  });
  dialog.addEventListener('click', (event) => {
    if (pressedOutside && isOutside(event)) close();
  });
  // the page's shortcuts wait while it's open; Esc still cancels it
  dialog.addEventListener('keydown', (event) => {
    event.stopPropagation();
    if (event.key !== 'Enter' || event.target === clear || event.target === cancel) return;
    event.preventDefault();
    finish();
  });
  dialog.addEventListener('close', () => {
    // it may be open again when this event comes
    if (dialog.open) return;
    image.removeAttribute('src');
    shown = null;
    dragStart = null;
  });
  // Done keeps the focus, so Return works after a click on Clear
  clear.addEventListener('mousedown', (event) => event.preventDefault());
  clear.addEventListener('click', () => {
    rect = null;
    draw(rect);
    done.focus();
  });
  cancel.addEventListener('click', close);
  done.addEventListener('click', finish);

  return {
    /** Shows a picture at its data `url` with its mark, in the window's words; Done calls `onDone` with the mark, or null without one. */
    open({ url, picture, alt, words, onDone }) {
      close();
      shown = { picture, onDone };
      ({ rect } = picture);
      image.src = url;
      image.alt = alt;
      box.style.setProperty('--picture-width', `${picture.width}px`);
      box.style.setProperty('--picture-ratio', String(picture.width / picture.height));
      hint.textContent = words.review.markHint;
      dialog.setAttribute('aria-label', words.review.markHint);
      clear.textContent = words.review.markClear;
      cancel.textContent = words.review.markCancel;
      done.textContent = words.review.markDone;
      draw(rect);
      dialog.showModal();
      done.focus();
    },
    /** Closes the marker as Cancel does, leaving the mark as it was. */
    close,
  };
}

/** The overlay that says what dropping files on the page does. */
export function createDropOverlay(root) {
  const overlay = element('div', 'drop-overlay');
  const label = element('div', 'drop-overlay-text');
  overlay.append(label);
  overlay.hidden = true;
  root.append(overlay);

  return {
    /** Covers the page with `text`, letting pointer events through. */
    show(text) {
      if (label.textContent !== text) label.textContent = text;
      overlay.hidden = false;
    },
    /** Uncovers the page. */
    hide() {
      overlay.hidden = true;
    },
  };
}

function placeMark(mark, box) {
  for (const side of ['left', 'top', 'width', 'height']) mark.style[side] = `${box[side]}%`;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
