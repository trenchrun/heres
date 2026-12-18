/** Image compare and SVG compare's view: an added, removed or changed image, side by side or blended, over a checkerboard. */

import { formatSize } from './format.js';

const LAYOUTS = ['sideBySide', 'blend'];
// the size an image without intrinsic dimensions, such as an SVG without a width and height, lays out at
const DEFAULT_SIZE = { width: 300, height: 150 };
const START_BLEND = 50;

/** Draws an image change's state in `root`, in a layout, side by side or blend; reports a change of layout. */
export function createImageView(root, { onLayoutChange = () => {} } = {}) {
  root.classList.add('image-view');
  let layout = 'sideBySide';
  let shown = null;
  // the drawn images' part of the view and what it shows, kept while cards alone change
  let drawn = null;

  function render() {
    const { compare, words, top } = shown;
    if (drawn?.compare !== compare || drawn.words !== words || drawn.layout !== layout) {
      const node = compareNode(compare, {
        layout,
        words,
        onLayoutChange: (value) => {
          layout = value;
          render();
          onLayoutChange(value);
        },
      });
      drawn = { compare, words, layout, node };
    }
    const nodes = top.length > 0 ? [cardsBlock(top), drawn.node] : [drawn.node];
    root.replaceChildren(...nodes);
  }

  return {
    /** Draws an `image-compare.js` state, added, removed or changed, under the file-level cards `top`. */
    show({ compare, words, top = [] }) {
      shown = { compare, words, top };
      render();
    },
    /** Shows changed images in a layout, `sideBySide` or `blend`, without reporting it to `onLayoutChange`. */
    setLayout(value) {
      layout = value;
      if (shown !== null) render();
    },
  };
}

/** An image comparison (`compareState`'s added, removed or changed) in `layout`, its control reporting to `onLayoutChange`; a side's `caption` shows as is. */
export function compareNode(compare, { layout, words, onLayoutChange }) {
  const sides = compare.state === 'changed' ? [compare.old, compare.new] : [compare.side];
  const images = sides.map((side) => {
    const image = element('img', 'image-picture');
    Object.assign(image, { alt: '', draggable: false, src: side.url });
    return image;
  });
  const node = element('div', 'image-compare');
  if (compare.state === 'changed') {
    node.append(layoutControl(layout, words, onLayoutChange), layout === 'blend' ? blend(images, sides, words) : sideBySide(images, sides, words));
  } else {
    node.append(figure(images[0], sides[0], words.images[compare.state]));
  }
  Promise.all(images.map((image) => image.decode())).then(
    () => {
      images.forEach((image, at) => describe(node, at, image, sides[at]));
      if (compare.state === 'changed' && layout === 'blend') fitBlend(node, images);
    },
    () => node.replaceChildren(undecodable(sides, words)),
  );
  return node;
}

function layoutControl(layout, words, onLayoutChange) {
  const control = element('div', 'image-layout');
  control.setAttribute('role', 'group');
  control.setAttribute('aria-label', words.images.layout);
  for (const value of LAYOUTS) {
    const button = element('button', '', words.images[value]);
    button.setAttribute('aria-pressed', String(value === layout));
    button.addEventListener('click', () => {
      if (value !== layout) onLayoutChange(value);
    });
    control.append(button);
  }
  return control;
}

function sideBySide(images, sides, words) {
  const row = element('div', 'image-sides');
  row.append(figure(images[0], sides[0], words.images.before), figure(images[1], sides[1], words.images.after));
  return row;
}

function figure(image, side, label) {
  const node = element('figure', 'image-figure');
  const frame = element('div', 'image-frame checkerboard');
  frame.append(image);
  const caption = element('figcaption', 'image-caption');
  caption.append(element('span', 'image-label', label), element('span', 'image-details', details(side)));
  node.append(frame, caption);
  return node;
}

// both images stacked in the larger one's box, the new one's opacity following the slider
function blend(images, sides, words) {
  const node = element('div', 'image-blend');
  const box = element('div', 'image-blend-box checkerboard');
  images[1].style.opacity = String(START_BLEND / 100);
  box.append(...images);
  const slider = element('input', 'image-slider');
  Object.assign(slider, { type: 'range', min: '0', max: '100', value: String(START_BLEND) });
  slider.setAttribute('aria-label', words.images.slider);
  slider.addEventListener('input', () => {
    images[1].style.opacity = String(Number(slider.value) / 100);
  });
  const controls = element('div', 'image-blend-controls');
  const [before, after] = [words.images.before, words.images.after].map((label) => element('span', 'image-label', label));
  const [beforeSize, afterSize] = sides.map((side) => element('span', 'image-details', details(side)));
  controls.append(before, beforeSize, slider, after, afterSize);
  node.append(controls, box);
  return node;
}

function fitBlend(node, images) {
  const sizes = images.map(naturalSize);
  const width = Math.max(...sizes.map((size) => size.width));
  const height = Math.max(...sizes.map((size) => size.height));
  const box = node.querySelector('.image-blend-box');
  Object.assign(box.style, { width: `min(100%, ${width}px)`, aspectRatio: `${width} / ${height}` });
  images.forEach((image, at) => {
    const size = sizes[at];
    Object.assign(image.style, {
      left: `${((width - size.width) / 2 / width) * 100}%`,
      top: `${((height - size.height) / 2 / height) * 100}%`,
      width: `${(size.width / width) * 100}%`,
      height: `${(size.height / height) * 100}%`,
    });
  });
}

function details(side) {
  return side.caption ?? formatSize(side.size);
}

// a decoded image's dimensions join its size in its caption, or the blend's controls, unless the side has its own caption
function describe(node, at, image, side) {
  const shown = node.querySelectorAll('.image-details')[at];
  if (shown === undefined || image.naturalWidth === 0 || side.caption !== undefined) return;
  shown.textContent = `${image.naturalWidth} × ${image.naturalHeight} · ${formatSize(side.size)}`;
}

function naturalSize(image) {
  return image.naturalWidth === 0 ? DEFAULT_SIZE : { width: image.naturalWidth, height: image.naturalHeight };
}

function undecodable(sides, words) {
  const view = element('div', 'diff-state');
  view.append(element('div', 'diff-state-title', words.images.undecodable));
  view.append(element('div', 'diff-state-detail', sides.map(details).join(' → ')));
  return view;
}

function cardsBlock(cards) {
  const block = element('div', 'diff-notes diff-notes-top');
  block.append(...cards);
  return block;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
