import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseSettingsReply, savingLevel, settingRows } from '../js/settings-model.js';
import { loadFixtures, recorded } from './helpers.js';

const defaults = recorded(loadFixtures('settings'), 'settings');

function withSettings(settings) {
  return { ...structuredClone(defaults), settings: { ...defaults.settings, ...settings } };
}

function savings(rows) {
  return Object.fromEntries(rows.map((row) => [row.id, row.saving.id]));
}

test('parseSettingsReply accepts the recorded reply', () => {
  assert.deepEqual(parseSettingsReply(defaults), defaults);
});

test('parseSettingsReply accepts a skills failure message', () => {
  const data = { ...structuredClone(defaults), skillsFailure: 'Heres couldn’t write its skills.' };

  assert.equal(parseSettingsReply(data).skillsFailure, 'Heres couldn’t write its skills.');
});

test('parseSettingsReply rejects a reply without costs, naming costs', () => {
  const { costs, ...data } = structuredClone(defaults);

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected costs /);
});

test('parseSettingsReply rejects a non-boolean links, naming settings.links', () => {
  assert.throws(() => parseSettingsReply(withSettings({ links: 'no' })), /parseSettingsReply: expected settings\.links /);
});

test('parseSettingsReply rejects a sizeLimit absent from sizeLimits, naming settings.sizeLimit', () => {
  assert.throws(() => parseSettingsReply(withSettings({ sizeLimit: 7000 })), /parseSettingsReply: expected settings\.sizeLimit /);
});

test('parseSettingsReply rejects size limits that are not largest first, naming costs.sizeLimits', () => {
  const data = structuredClone(defaults);
  data.costs.sizeLimits = [6000, 12000, 25000];

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected costs\.sizeLimits /);
});

test('parseSettingsReply rejects a skills failure that is neither a string nor null, naming skillsFailure', () => {
  assert.throws(() => parseSettingsReply({ ...structuredClone(defaults), skillsFailure: false }), /parseSettingsReply: expected skillsFailure /);
});

test('savingLevel ranks a saving by its share of the default size limit: under a fifth, two fifths and seven tenths, then above', () => {
  assert.deepEqual(
    [4999, 5000, 9999, 10000, 17499, 17500, 25000].map((characters) => savingLevel(characters, defaults.costs).id),
    ['low', 'medium', 'medium', 'high', 'high', 'xhigh', 'xhigh'],
  );
});

test('settingRows gives the four settings in order, with their kinds and values', () => {
  const rows = settingRows(withSettings({ promptHook: false, sizeLimit: 12000 }));

  assert.deepEqual(
    rows.map(({ id, kind, value }) => ({ id, kind, value })),
    [
      { id: 'links', kind: 'toggle', value: true },
      { id: 'promptHook', kind: 'toggle', value: false },
      { id: 'sizeLimit', kind: 'choice', value: 12000 },
      { id: 'quotedLines', kind: 'toggle', value: true },
    ],
  );
});

test('each row ranks the most it saves under the default settings', () => {
  assert.deepEqual(savings(settingRows(defaults)), { links: 'low', promptHook: 'medium', sizeLimit: 'xhigh', quotedLines: 'xhigh' });
});

test('quoted lines save less under a lower size limit', () => {
  assert.deepEqual(
    [25000, 12000, 6000].map((sizeLimit) => savings(settingRows(withSettings({ sizeLimit }))).quotedLines),
    ['xhigh', 'high', 'medium'],
  );
});

test('the size limit offers each limit by size, the smaller ones with their savings', () => {
  const size = settingRows(defaults).find((row) => row.id === 'sizeLimit');

  assert.deepEqual(size.options, [
    { value: 25000, label: 'Largest' },
    { value: 12000, label: 'Smaller, high savings' },
    { value: 6000, label: 'Smallest, extra high savings' },
  ]);
});

test('no row shows a number', () => {
  const texts = settingRows(defaults).flatMap((row) => [
    row.label,
    row.description,
    row.cost,
    row.offText,
    ...(row.options ?? []).map((option) => option.label),
  ]);

  assert.deepEqual(
    texts.filter((text) => /\d/.test(text)),
    [],
  );
});
