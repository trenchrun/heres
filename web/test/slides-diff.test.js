import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readPptx } from '../js/pptx.js';
import { countsText, foldSlides, slidesDiff } from '../js/slides-diff.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recordedContent } from './helpers.js';

const office = loadFixtures('office');

const leaves = (texts) => texts.map((text, index) => ({ type: 'paragraph', runs: [{ text }], containers: [], lines: [index + 1, index + 1],
  paragraph: index + 1 }));
const slide = (texts, { notes = [], hidden = false } = {}) => ({ hidden, content: leaves(Array.isArray(texts) ? texts : [texts]), notes: leaves(notes) });
const deck = (slides) => ({ slides: slides.map((entry, index) => ({ position: index + 1, id: `${256 + index}`, ...entry })), pkg: null });
const titleOf = (entry) => entry.content[0]?.runs[0].text ?? '';
const label = (item) => {
  if (item.kind === 'fold') return `fold ${item.items.map(label).join(', ')}`;
  return `${item.kind} ${titleOf(item.slide ?? item.new)}`;
};
const merged = (oldSlides, newSlides) => slidesDiff(deck(oldSlides), deck(newSlides));
const labels = (oldSlides, newSlides) => merged(oldSlides, newSlides).items.map(label);
const runText = (runs) => runs.map((run) => run.text).join('');
const kinds = (model) => model.items.map((item) => item.kind);

test('slides with equal content, notes and hidden state are unchanged, whatever their positions and ids', () => {
  const before = deck([slide('Cover'), slide('Plans', { notes: ['Premium is new.'] })]);
  const after = { slides: before.slides.map((entry, index) => ({ ...entry, position: index + 3, id: `${900 + index}` })), pkg: null };

  assert.deepEqual(slidesDiff(before, after).items.map(label), ['unchanged Cover', 'unchanged Plans']);
});

test('between kept slides, removed and added slides pair when their texts are alike', () => {
  const result = labels(
    [slide('Cover'), slide(['Why switch', 'Claims paid in five days']), slide('Roadmap'), slide('End')],
    [slide('Cover'), slide(['Why switch', 'Claims paid in three days']), slide('Quantum fields vary'), slide('End')],
  );

  assert.deepEqual(result, ['unchanged Cover', 'changed Why switch', 'removed Roadmap', 'added Quantum fields vary', 'unchanged End']);
});

test('slides without text pair with each other', () => {
  const picture = (crc) => ({ ...slide([]), content: [{ type: 'paragraph', runs: [{ text: '', image: { src: 'p.png', title: null, crc } }],
    containers: [], lines: [1, 1], paragraph: 1 }] });

  const result = merged([slide('Cover'), picture(1), slide('End')], [slide('Cover'), picture(2), slide('End')]);

  assert.deepEqual(result.items.map((item) => item.kind), ['unchanged', 'changed', 'unchanged']);
});

test('slides whose text is over 20,000 characters don\'t pair', () => {
  const long = 'word '.repeat(4_000);

  assert.deepEqual(labels([slide([`${long}one`])], [slide([`${long}two`])]).map((text) => text.split(' ')[0]), ['removed', 'added']);
});

test('a slide that is only hidden or shown is a changed pair, its content unchanged', () => {
  const result = merged([slide('Results')], [slide('Results', { hidden: true })]);
  const [item] = result.items;

  assert.deepEqual([item.kind, item.old.hidden, item.new.hidden, kinds(item.content)], ['changed', false, true, ['unchanged']]);
});

test('decks whose slides are equal have the same content, and foldSlides folds all of them, keeping a kept row open', () => {
  const slides = [slide('One'), slide('Two'), slide('Three')];
  const result = merged(slides, slides);

  assert.equal(result.sameContent, true);
  assert.deepEqual(foldSlides(result.items).map(label), ['fold unchanged One, unchanged Two, unchanged Three']);
  assert.deepEqual(foldSlides(result.items, [1]).map(label), ['fold unchanged One', 'unchanged Two', 'fold unchanged Three']);
  assert.equal(merged([slide('One')], [slide('Uno')]).sameContent, false);
});

test('a moved slide the edit script doesn\'t keep is removed in its old place and added in its new one', () => {
  const result = labels([slide('A'), slide('Roadmap'), slide('Partners'), slide('Z')], [slide('A'), slide('Partners'), slide('Roadmap'), slide('Z')]);

  assert.deepEqual(result, ['unchanged A', 'removed Roadmap', 'unchanged Partners', 'added Roadmap', 'unchanged Z']);
});

test('each item carries its content and notes merged: unchanged against itself, a pair old against new, a removed or added slide alone', () => {
  const result = merged(
    [slide('Same', { notes: ['Note'] }), slide(['Edited', 'Five days'], { notes: ['Old note'] }), slide('Gone', { notes: ['Bye'] })],
    [slide('Same', { notes: ['Note'] }), slide(['Edited', 'Three days'], { notes: ['New note'] }), slide('Different words here')],
  );
  const [same, edited, gone, fresh] = result.items;
  const segments = (item) => item.segments.map((segment) => [segment.op, runText(segment.runs)]);

  assert.deepEqual([kinds(same.content), kinds(same.notes)], [['unchanged'], ['unchanged']]);
  assert.deepEqual([kinds(edited.content), segments(edited.content.items[1])], [['unchanged', 'changed'], [['delete', 'Five'], ['insert', 'Three'],
    ['equal', ' days']]]);
  assert.deepEqual(kinds(edited.notes), ['changed']);
  assert.deepEqual([gone.kind, gone.content.status, kinds(gone.notes)], ['removed', 'removed', ['removed']]);
  assert.deepEqual([fresh.kind, fresh.content.status, kinds(fresh.notes)], ['added', 'added', []]);
});

test('within a stretch, pairs come first, then removed, then added slides, and each item\'s rows are its index', () => {
  const result = merged(
    [slide('Start'), slide('Old only'), slide(['Plans', 'Basic plan']), slide('End')],
    [slide('Start'), slide('Brand new'), slide(['Plans', 'Basic plans']), slide('End')],
  );

  assert.deepEqual(result.items.map(label), ['unchanged Start', 'changed Plans', 'removed Old only', 'added Brand new', 'unchanged End']);
  assert.deepEqual(result.items.map((item) => item.rows), [[0], [1], [2], [3], [4]]);
});

const run = (count, changed) => Array.from({ length: count }, (_, index) => slide(changed.includes(index) ? `Slide ${index} edited` : `Slide ${index}`));
const folded = (count, changed, keep) => foldSlides(merged(run(count, []), run(count, changed)).items, keep)
  .map((item) => (item.kind === 'fold' ? `fold ${item.items.length}` : item.kind));

const two = ['unchanged', 'unchanged'];

test('foldSlides folds unchanged runs, keeping two slides at each end, at the start, middle and end', () => {
  assert.deepEqual(folded(20, [9]), [...two, 'fold 5', ...two, 'changed', ...two, 'fold 6', ...two]);
  assert.deepEqual(folded(12, [0, 11]), ['changed', ...two, 'fold 6', ...two, 'changed']);
});

test('foldSlides folds a run of exactly four, not three, and keeps open a slide showing a kept row', () => {
  assert.deepEqual(folded(9, [8]), [...two, 'fold 4', ...two, 'changed']);
  assert.deepEqual(folded(8, [7]), [...two, 'unchanged', 'unchanged', 'unchanged', ...two, 'changed']);
  assert.deepEqual(folded(24, [13], [6]), [...two, 'fold 4', 'unchanged', 'fold 4', ...two, 'changed', ...two, 'fold 6', ...two]);
});

test('an added deck\'s slides are added and a deleted deck\'s removed, none folded', () => {
  const slides = deck([slide('One'), slide('Two'), slide('Three'), slide('Four'), slide('Five')]);
  const added = slidesDiff(null, slides);
  const removed = slidesDiff(slides, null);

  assert.deepEqual([added.status, added.sameContent, foldSlides(added.items).map((item) => item.kind)], ['added', false, Array(5).fill('added')]);
  assert.deepEqual([removed.status, removed.items.map((item) => item.kind), removed.counts.slidesRemoved], ['removed', Array(5).fill('removed'), 5]);
});

test('counts count changed, added and removed slides, and countsText names slides once in both vocabularies', () => {
  const { counts } = merged([slide('A'), slide('B b'), slide('C'), slide('Gone away')], [slide('A'), slide('B c'), slide('C'), slide('New one')]);

  assert.deepEqual(counts, { slidesChanged: 1, slidesAdded: 1, slidesRemoved: 1 });
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(countsText({ slidesChanged: 2, slidesAdded: 1, slidesRemoved: 1 }, words), '2 slides changed, 1 added, 1 removed');
    assert.equal(countsText({ slidesChanged: 1, slidesAdded: 0, slidesRemoved: 3 }, words), '1 slide changed, 3 removed');
    assert.equal(countsText({ slidesChanged: 0, slidesAdded: 1, slidesRemoved: 2 }, words), '1 slide added, 2 removed');
    assert.equal(countsText({ slidesChanged: 0, slidesAdded: 0, slidesRemoved: 0 }, words), '');
  }
});

const pitch = (subject) => readPptx(recordedContent(office, subject, 'sales/pitch.pptx'));
const refreshed = async () => slidesDiff(await pitch('Start the office files'), await pitch('Refresh the pitch'));
const changed = (item) => item.content.items.filter((entry) => entry.kind !== 'unchanged');
const segmentsOf = (entry) => entry.segments.map((segment) => [segment.op, runText(segment.runs)]);
const position = (item) => (item.kind === 'removed' || item.kind === 'added' ? `${item.kind} ${item.slide.position}`
  : `${item.kind} ${item.old.position} → ${item.new.position}`);

test('Refresh the pitch: slide 1\'s changed title and replaced picture', async () => {
  const [cover] = (await refreshed()).items;
  const [title, picture] = changed(cover);

  assert.deepEqual(segmentsOf(title), [['equal', 'Paws & Claws'], ['insert', ' Pet Insurance']]);
  assert.deepEqual(segmentsOf(picture), [['delete', 'Paws & Claws logo'], ['insert', 'Paws & Claws logo in the new brand green']]);
});

test('Refresh the pitch: slide 2\'s edited and added bullets, and slide 3\'s cell', async () => {
  const [, why, plans] = (await refreshed()).items;
  const [edited, added] = changed(why);
  const [row] = changed(plans);

  assert.deepEqual(segmentsOf(edited), [['delete', 'Claims'], ['insert', 'Most'], ['equal', ' '], ['insert', 'claims '], ['equal', 'paid in '],
    ['delete', 'five'], ['insert', 'three'], ['equal', ' days']]);
  assert.deepEqual([added.kind, runText(added.block.runs), added.block.containers.length], ['added', 'Older pets up to age 12', 4]);
  assert.deepEqual(row.cells.map((cell) => cell.map((segment) => [segment.op, runText(segment.runs)])), [
    [['equal', 'Plus']], [['equal', '£'], ['delete', '15'], ['insert', '16']], [['equal', '£4,000']],
  ]);
});

test('Refresh the pitch: the slides in order, the moved slide removed and added, slide 14\'s notes, 15 removed, 16 hidden, the new last slide', async () => {
  const { items } = await refreshed();
  const nextSteps = items.find((item) => item.kind === 'changed' && item.new.id === '269');

  assert.deepEqual(items.slice(3).map(position), [
    'unchanged 4 → 4', 'unchanged 5 → 5', 'unchanged 6 → 6', 'unchanged 7 → 7', 'unchanged 8 → 8', 'unchanged 9 → 9', 'unchanged 10 → 10',
    'unchanged 11 → 11', 'removed 12', 'unchanged 13 → 12', 'changed 14 → 14', 'changed 16 → 15', 'removed 15', 'added 13', 'added 16',
  ]);
  assert.deepEqual([kinds(nextSteps.content), nextSteps.notes.items.map((item) => item.kind)], [['unchanged', 'unchanged', 'unchanged'], ['changed']]);
  assert.deepEqual(segmentsOf(nextSteps.notes.items[0]), [['equal', 'Mention the Edinburgh '], ['delete', 'pilot'], ['insert', 'and Glasgow pilots'],
    ['equal', '.']]);
  assert.deepEqual(items.filter((item) => item.kind === 'removed' || item.kind === 'added').map((item) => titleOf(item.slide)),
    ['Roadmap', 'Appendix: survey', 'Roadmap', 'Thank you']);
  assert.deepEqual(items.filter((item) => item.kind === 'changed' && item.new.hidden).map((item) => [titleOf(item.new), kinds(item.content)]),
    [['Results', ['unchanged', 'unchanged']]]);
});

test('Refresh the pitch: slides 6 to 9 fold, and the counts', async () => {
  const result = await refreshed();
  const folds = foldSlides(result.items).filter((item) => item.kind === 'fold');

  assert.deepEqual(folds.map((fold) => fold.items.map((item) => item.new.position)), [[6, 7, 8, 9]]);
  assert.deepEqual(result.counts, { slidesChanged: 5, slidesAdded: 2, slidesRemoved: 2 });
});
