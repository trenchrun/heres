/** Reads PowerPoint decks into slides, each with its content's and its speaker notes' leaves in the prose model's shape. */

import { alternateContent, attribute, children, mainPart, OfficeError, openPackage, partXml, relationships } from './ooxml.js';
import { textOf } from './xml.js';

/** @typedef {import('./ooxml.js').Package} Package */
/** @typedef {import('./markdown-document.js').Leaf} Leaf */
/** @typedef {{ position: number, id: string, hidden: boolean, content: Leaf[], notes: Leaf[] }} Slide */
/** @typedef {{ slides: Slide[], pkg: Package }} Deck */

/** The most text a deck's slides and notes hold together, in UTF-16 code units. */
export const MAX_TEXT = 1024 * 1024;

const MAIN = 'ppt/presentation.xml';
const TITLES = new Set(['title', 'ctrTitle']);
const LISTED = new Set(['body', 'obj']);
const ON = new Set(['1', 'true']);
const MAX_LEVEL = 8;
const LINE_BREAK = { text: '\n', break: true };

/** Reads a `.pptx` file's bytes; rejects with an OfficeError: notDeck, tooMuchText, or the zip's or XML's reason with its part and line. */
export async function readPptx(bytes) {
  let pkg;
  try {
    pkg = openPackage(bytes);
  } catch (error) {
    if (error instanceof OfficeError && error.reason === 'notZip') throw new OfficeError('notDeck', `readPptx: expected a zip, ${error.message}`);
    throw error;
  }
  const main = await mainPart(pkg, 'officeDocument', MAIN);
  if (!pkg.zip.entries.has(main)) throw new OfficeError('notDeck', `readPptx: expected a presentation part named ${main}`);
  const related = await relationships(pkg, main);
  const list = child(await partXml(pkg, main), 'sldIdLst');
  const text = { length: 0 };
  const slides = [];
  for (const entry of list === undefined ? [] : children(list, 'sldId')) {
    const relationship = related.get(relationshipId(entry));
    if (relationship === undefined || relationship.external) continue;
    slides.push(await readSlide(pkg, relationship.target, slides.length + 1, entry.attributes.get('id') ?? '', text));
  }
  return { slides, pkg };
}

async function readSlide(pkg, part, position, id, text) {
  const related = await relationships(pkg, part);
  const root = await partXml(pkg, part);
  const content = shapeReader(pkg, related, text);
  content.tree(child(child(root, 'cSld'), 'spTree'));
  const notesPart = [...related.values()].find((relationship) => relationship.type === 'notesSlide' && !relationship.external)?.target;
  let notes = [];
  if (notesPart !== undefined && pkg.zip.entries.has(notesPart)) {
    const reader = shapeReader(pkg, await relationships(pkg, notesPart), text);
    const body = shapes(child(child(await partXml(pkg, notesPart), 'cSld'), 'spTree')).find((shape) => placeholderType(shape) === 'body');
    if (body !== undefined) reader.textBody(child(body, 'txBody'), false);
    notes = reader.leaves;
  }
  const show = attribute(root, 'show');
  return { position, id, hidden: show !== undefined && !ON.has(show), content: content.leaves, notes };
}

function shapeReader(pkg, related, text) {
  const leaves = [];
  let paragraphs = 0;
  const lists = [];

  function tree(spTree) {
    if (spTree === undefined) return;
    const all = shapes(spTree);
    const title = all.find((shape) => shape.name === 'sp' && TITLES.has(placeholderType(shape)));
    if (title !== undefined) heading(title);
    for (const shape of all) if (shape !== title) read(shape);
  }

  function heading(shape) {
    const number = paragraphs + 1;
    const runs = joinedParagraphs(child(shape, 'txBody'));
    if (hasText(runs)) add({ type: 'heading', level: 2, runs, containers: [], paragraph: number });
  }

  function joinedParagraphs(body) {
    const runs = [];
    for (const paragraph of paragraphsOf(body)) {
      paragraphs++;
      const content = inline(paragraph);
      if (!hasText(content)) continue;
      if (runs.length > 0) runs.push({ ...LINE_BREAK });
      runs.push(...content);
    }
    return runs;
  }

  function read(shape) {
    lists.length = 0;
    switch (shape.name) {
      case 'sp': {
        const type = placeholderType(shape);
        textBody(child(shape, 'txBody'), type === null || LISTED.has(type));
        break;
      }
      case 'graphicFrame':
        graphicFrame(shape);
        break;
      case 'pic':
        picture(shape);
        break;
      default:
        break;
    }
  }

  function textBody(body, listed) {
    for (const paragraph of paragraphsOf(body)) {
      const number = ++paragraphs;
      const runs = inline(paragraph);
      if (!hasText(runs)) continue;
      const containers = listContainers(child(paragraph, 'pPr'), listed);
      if (containers === null) lists.length = 0;
      add({ type: 'paragraph', runs, containers: containers ?? [], paragraph: number });
    }
  }

  // a paragraph's list containers, outermost first, or null when it isn't a list item
  function listContainers(properties, listed) {
    const has = (name) => child(properties, name) !== undefined;
    if (has('buNone') || (!has('buChar') && !has('buAutoNum') && !listed)) return null;
    const level = Math.min(Math.max(Number.parseInt(valueOf(properties, 'lvl') ?? '0', 10) || 0, 0), MAX_LEVEL);
    const ordered = has('buAutoNum');
    while (lists.length > 0 && lists.at(-1).level > level) lists.pop();
    const item = { type: 'item', task: null };
    const top = lists.at(-1);
    if (top !== undefined && top.level === level && top.list.ordered === ordered) {
      top.item = item;
    } else {
      const entry = { level, list: { type: 'list', ordered, start: 1 }, item };
      if (top !== undefined && top.level === level) lists[lists.length - 1] = entry;
      else lists.push(entry);
    }
    return lists.flatMap((entry) => [entry.list, entry.item]);
  }

  function graphicFrame(frame) {
    const table = find(frame, (node) => node.name === 'tbl');
    if (table !== undefined) {
      tableRows(table);
      return;
    }
    const uri = valueOf(find(frame, (node) => node.name === 'graphicData'), 'uri') ?? '';
    placeholder(uri.endsWith('/chart') ? 'chart' : uri.endsWith('/diagram') ? 'diagram' : 'object');
  }

  function tableRows(table) {
    const container = { type: 'table', align: [] };
    const firstRow = ON.has(valueOf(child(table, 'tblPr'), 'firstRow'));
    let columns = 0;
    children(table, 'tr').forEach((row, index) => {
      const number = paragraphs + 1;
      const cells = children(row, 'tc').map((cell) => joinedParagraphs(child(cell, 'txBody')));
      columns = Math.max(columns, cells.length);
      add({ type: 'row', header: index === 0 && firstRow, cells, containers: [container], paragraph: number });
    });
    container.align = new Array(columns).fill(null);
  }

  function picture(pic) {
    const names = child(pic, 'nvPicPr');
    const properties = child(names, 'nvPr');
    const media = (name) => properties !== undefined && find(properties, (node) => node.name === name) !== undefined;
    const blip = find(pic, (node) => node.name === 'blip' && attribute(node, 'embed') !== undefined);
    if (media('videoFile')) {
      placeholder('video');
    } else if (media('audioFile')) {
      placeholder('sound');
    } else if (blip !== undefined) {
      const relationship = related.get(attribute(blip, 'embed'));
      const part = relationship === undefined || relationship.external ? '' : relationship.target;
      const image = { src: part, title: null };
      const entry = pkg.zip.entries.get(part);
      if (entry !== undefined) image.crc = entry.crc;
      const description = valueOf(child(names, 'cNvPr'), 'descr') ?? '';
      const run = { text: description === '' ? part.slice(part.lastIndexOf('/') + 1) : description, image };
      add({ type: 'paragraph', runs: [run], containers: [], paragraph: ++paragraphs });
    }
  }

  function placeholder(kind) {
    add({ type: 'paragraph', runs: [{ text: '', placeholder: kind }], containers: [], paragraph: ++paragraphs });
  }

  function inline(paragraph) {
    const runs = [];
    for (const node of children(paragraph)) {
      switch (node.name) {
        case 'r':
        case 'fld': {
          const properties = child(node, 'rPr');
          const t = child(node, 't');
          if (t !== undefined) append(runs, { text: textOf(t), ...formatOf(properties) }, linkOf(properties));
          break;
        }
        case 'br':
          runs.push({ ...LINE_BREAK });
          break;
        default:
          break;
      }
    }
    return runs;
  }

  function linkOf(properties) {
    const click = child(properties, 'hlinkClick');
    const relationship = click === undefined ? undefined : related.get(attribute(click, 'id'));
    return relationship?.external ? relationship.target : null;
  }

  function add(leaf) {
    for (const runs of leaf.cells ?? [leaf.runs]) for (const run of runs) text.length += run.text.length;
    if (text.length > MAX_TEXT) throw new OfficeError('tooMuchText', `readPptx: expected at most ${MAX_TEXT} characters of text`);
    const line = leaves.length + 1;
    leaves.push({ ...leaf, lines: [line, line] });
  }

  return { leaves, tree, textBody };
}

function shapes(spTree) {
  const found = [];
  const visit = (elements) => {
    for (const element of elements) {
      if (element.name === 'grpSp') visit(children(element));
      else if (element.name === 'AlternateContent') visit(alternateContent(element));
      else if (element.name === 'sp' || element.name === 'graphicFrame' || element.name === 'pic') found.push(element);
    }
  };
  if (spTree !== undefined) visit(children(spTree));
  return found;
}

function paragraphsOf(body) {
  return body === undefined ? [] : children(body, 'p');
}

// a relationship id attribute, `r:id` whatever its prefix, as distinct from an unprefixed `id`
function relationshipId(element) {
  for (const [qualified, value] of element.attributes) if (qualified.endsWith(':id')) return value;
  return undefined;
}

function valueOf(element, name) {
  return element === undefined ? undefined : attribute(element, name);
}

// a shape's placeholder type: undefined when it isn't a placeholder, null for an untyped one
function placeholderType(shape) {
  const placeholder = child(child(child(shape, 'nvSpPr'), 'nvPr'), 'ph');
  return placeholder === undefined ? undefined : attribute(placeholder, 'type') ?? null;
}

function hasText(runs) {
  return runs.some((run) => run.text.trim() !== '');
}

function append(runs, run, link) {
  if (link !== null) run.link = link;
  const last = runs.at(-1);
  if (last !== undefined && !last.break && last.strong === run.strong && last.em === run.em && last.underline === run.underline
    && last.strike === run.strike && last.link === run.link) last.text += run.text;
  else runs.push(run);
}

function formatOf(properties) {
  const format = {};
  if (properties === undefined) return format;
  const value = (name) => attribute(properties, name);
  if (ON.has(value('b'))) format.strong = true;
  if (ON.has(value('i'))) format.em = true;
  if (value('u') !== undefined && value('u') !== 'none') format.underline = true;
  if (value('strike') !== undefined && value('strike') !== 'noStrike') format.strike = true;
  return format;
}

function child(element, name) {
  return element === undefined ? undefined : children(element, name)[0];
}

function find(element, test) {
  for (const node of element.children) {
    if (typeof node === 'string') continue;
    if (test(node)) return node;
    const found = find(node, test);
    if (found !== undefined) return found;
  }
  return undefined;
}
