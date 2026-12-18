/** Reads Word documents into the prose model's leaves, and merges two versions' leaves into the Word view's model. */

import { alternateContent, attribute, children, mainPart, OfficeError, openPackage, partXml, relationships } from './ooxml.js';
import { leafDiff } from './prose-diff.js';
import { textOf } from './xml.js';

/** @typedef {import('./ooxml.js').Package} Package */
/** @typedef {import('./markdown-document.js').Leaf} Leaf */
/** @typedef {{ leaves: Leaf[], tracked: boolean, pkg: Package }} WordDocument */

/** The most text a Word document's leaves hold, in UTF-16 code units. */
export const MAX_TEXT = 1024 * 1024;

const MAIN = 'word/document.xml';
const MAX_HEADING = 6;
// Word's outline level of body text; levels 0 to 8 are headings
const BODY_LEVEL = 9;
const OFF = new Set(['0', 'false', 'off']);
const LIST_STYLES = { lowerLetter: 'a', upperLetter: 'A', lowerRoman: 'i', upperRoman: 'I' };
const HEADING_NAME = /^heading ([1-9]\d*)$/i;
const TRACKED = new Set(['ins', 'del', 'moveFrom', 'moveTo', 'rPrChange', 'pPrChange']);
const LINE_BREAK = { text: '\n', break: true };
// a level without a definition, or a definition's missing parts, as OOXML defaults them
const UNDEFINED_LEVEL = { format: 'decimal', start: 0 };

/** Reads a `.docx` file's bytes; rejects with an OfficeError: notWord, tooMuchText, or the zip's or XML's reason with its part and line. */
export async function readDocx(bytes) {
  let pkg;
  try {
    pkg = openPackage(bytes);
  } catch (error) {
    if (error instanceof OfficeError && error.reason === 'notZip') throw new OfficeError('notWord', `readDocx: expected a zip, ${error.message}`);
    throw error;
  }
  const main = await mainPart(pkg, 'officeDocument', MAIN);
  if (!pkg.zip.entries.has(main)) throw new OfficeError('notWord', `readDocx: expected a document part named ${main}`);
  const related = await relationships(pkg, main);
  const root = await partXml(pkg, main);
  const optional = async (type, reader) => {
    const part = [...related.values()].find((relationship) => relationship.type === type && !relationship.external)?.target;
    return part !== undefined && pkg.zip.entries.has(part) ? reader(await partXml(pkg, part)) : reader(null);
  };
  const styles = await optional('styles', stylesOf);
  const numbering = await optional('numbering', numberingOf);
  const reader = documentReader(pkg, related, styles, numbering);
  const body = children(root, 'body')[0];
  if (body !== undefined) reader.blocks(children(body));
  return { leaves: reader.leaves, tracked: reader.tracked(), pkg };
}

/** The Word view's model of two versions, null for a side the file lacks: `leafDiff`'s merge, and whether either side holds tracked changes. */
export function wordDiff(old, updated) {
  return { prose: leafDiff(old?.leaves ?? null, updated?.leaves ?? null), tracked: Boolean(old?.tracked || updated?.tracked) };
}

// reads a body's blocks into leaves, keeping the lists, the fields and the text count across them
function documentReader(pkg, related, styles, numbering) {
  const leaves = [];
  let tracked = false;
  let paragraphs = 0;
  let textLength = 0;
  // each open field's state: false in its code, true in its result
  const fields = [];
  // the open lists, outermost first
  const lists = [];
  const counts = new Map();

  function blocks(elements) {
    for (const element of elements) {
      switch (element.name) {
        case 'p':
          paragraph(element);
          break;
        case 'tbl':
          lists.length = 0;
          table(element);
          break;
        case 'sdt':
          blocks(contentOf(element));
          break;
        case 'customXml':
          blocks(children(element));
          break;
        case 'AlternateContent':
          blocks(alternateContent(element));
          break;
        default:
          break;
      }
    }
  }

  function paragraph(element) {
    const number = ++paragraphs;
    const properties = child(element, 'pPr');
    noteTracked(properties);
    noteTracked(child(properties, 'rPr'));
    const runs = inline(children(element));
    if (!runs.some((run) => run.image !== undefined || run.placeholder !== undefined || run.text.trim() !== '')) return;
    const chain = styleChain(styles, styleOf(properties, styles));
    const level = headingLevel(properties, chain);
    if (level !== null) {
      lists.length = 0;
      add({ type: 'heading', level, runs, containers: [], paragraph: number });
      return;
    }
    const containers = listContainers(properties, chain);
    if (containers === null) lists.length = 0;
    add({ type: 'paragraph', runs, containers: containers ?? [], paragraph: number });
  }

  function table(element) {
    const container = { type: 'table', align: [] };
    let columns = 0;
    rowsOf(element).forEach((row, index) => {
      const number = paragraphs + 1;
      const rowProperties = child(row, 'trPr');
      const cells = cellsOf(row).map((cell) => {
        const runs = cellRuns(cell);
        const merge = child(child(cell, 'tcPr'), 'vMerge');
        return merge !== undefined && attribute(merge, 'val') !== 'restart' ? [] : runs;
      });
      columns = Math.max(columns, cells.length);
      const header = index === 0 && isOn(child(rowProperties, 'tblHeader'));
      add({ type: 'row', header, cells, containers: [container], paragraph: number });
    });
    container.align = new Array(columns).fill(null);
  }

  // a cell's paragraphs, those of tables nested in it included, joined by line breaks
  function cellRuns(cell) {
    const runs = [];
    const visit = (elements) => {
      for (const element of elements) {
        if (element.name === 'p') {
          paragraphs++;
          const content = inline(children(element));
          if (content.length === 0) continue;
          if (runs.length > 0) runs.push({ ...LINE_BREAK });
          runs.push(...content);
        } else if (element.name === 'tbl') {
          for (const row of rowsOf(element)) for (const nested of cellsOf(row)) visit(children(nested));
        } else if (element.name === 'sdt') {
          visit(contentOf(element));
        } else if (element.name === 'customXml') {
          visit(children(element));
        } else if (element.name === 'AlternateContent') {
          visit(alternateContent(element));
        }
      }
    };
    visit(children(cell));
    return runs;
  }

  // a paragraph's list containers, outermost first, or null when it isn't a list item
  function listContainers(properties, chain) {
    const own = numberingProperties(properties);
    const numId = own.numId ?? chain.find((style) => style.numId !== undefined)?.numId;
    if (numId === undefined || numId === '0' || !numbering.has(numId)) return null;
    const level = levelNumber(own.level ?? chain.find((style) => style.level !== undefined)?.level);
    const definition = numbering.get(numId);
    const { format, start } = definition.levels.get(level) ?? UNDEFINED_LEVEL;
    const counted = counts.get(numId) ?? [];
    counts.set(numId, counted);
    counted[level] = counted[level] === undefined ? start : counted[level] + 1;
    counted.length = level + 1;

    while (lists.length > 0 && lists.at(-1).level > level) lists.pop();
    const item = { type: 'item', task: null };
    const top = lists.at(-1);
    if (top !== undefined && top.level === level && top.numId === numId && top.format === format) {
      top.item = item;
    } else {
      const ordered = format !== 'bullet';
      const list = { type: 'list', ordered, start: ordered ? counted[level] : 1 };
      if (Object.hasOwn(LIST_STYLES, format)) list.style = LIST_STYLES[format];
      const entry = { level, numId, format, list, item };
      if (top !== undefined && top.level === level) lists[lists.length - 1] = entry;
      else lists.push(entry);
    }
    return lists.flatMap((entry) => [entry.list, entry.item]);
  }

  // a paragraph's or cell's inline content as runs, adjacent text runs of the same formatting merged
  function inline(elements, link = null, runs = []) {
    for (const element of elements) {
      switch (element.name) {
        case 'r':
          run(element, link, runs);
          break;
        case 'hyperlink':
          inline(children(element), linkOf(element) ?? link, runs);
          break;
        case 'ins':
        case 'moveTo':
          tracked = true;
          inline(children(element), link, runs);
          break;
        case 'del':
        case 'moveFrom':
          tracked = true;
          break;
        case 'sdt':
          inline(contentOf(element), link, runs);
          break;
        case 'smartTag':
        case 'customXml':
        case 'fldSimple':
        case 'dir':
        case 'bdo':
          inline(children(element), link, runs);
          break;
        case 'AlternateContent':
          inline(alternateContent(element), link, runs);
          break;
        case 'oMath':
        case 'oMathPara':
          if (!inFieldCode()) append(runs, { text: mathText(element) }, link);
          break;
        default:
          break;
      }
    }
    return runs;
  }

  function run(element, link, runs) {
    const properties = child(element, 'rPr');
    noteTracked(properties);
    const format = formatOf(properties);
    const content = (elements) => {
      for (const node of elements) {
        if (node.name === 'fldChar') {
          field(attribute(node, 'fldCharType'));
          continue;
        }
        if (node.name === 'AlternateContent') {
          content(alternateContent(node));
          continue;
        }
        if (inFieldCode()) continue;
        switch (node.name) {
          case 't':
            append(runs, { text: textOf(node), ...format }, link);
            break;
          case 'tab':
          case 'ptab':
            append(runs, { text: ' ', ...format }, link);
            break;
          case 'noBreakHyphen':
            append(runs, { text: '-', ...format }, link);
            break;
          case 'br':
            if (attribute(node, 'type') !== 'page' && attribute(node, 'type') !== 'column') runs.push({ ...LINE_BREAK });
            break;
          case 'cr':
            runs.push({ ...LINE_BREAK });
            break;
          case 'drawing':
            runs.push(drawingRun(node));
            break;
          case 'pict':
          case 'object':
            runs.push(vmlRun(node));
            break;
          default:
            break;
        }
      }
    };
    content(children(element));
  }

  function field(type) {
    if (type === 'begin') fields.push(false);
    else if (type === 'separate' && fields.length > 0) fields[fields.length - 1] = true;
    else if (type === 'end') fields.pop();
  }

  function inFieldCode() {
    return fields.includes(false);
  }

  function linkOf(element) {
    const relationship = related.get(attribute(element, 'id'));
    if (relationship?.external) return relationship.target;
    const anchor = attribute(element, 'anchor');
    return anchor === undefined ? null : `#${anchor}`;
  }

  function drawingRun(element) {
    const blip = find(element, (node) => node.name === 'blip' && attribute(node, 'embed') !== undefined);
    if (blip !== undefined) {
      const description = find(element, (node) => node.name === 'docPr');
      return pictureRun(attribute(blip, 'embed'), description === undefined ? '' : attribute(description, 'descr') ?? '');
    }
    const graphic = find(element, (node) => node.name === 'graphicData');
    const uri = graphic === undefined ? '' : attribute(graphic, 'uri') ?? '';
    if (uri.endsWith('/chart')) return { text: '', placeholder: 'chart' };
    if (uri.endsWith('/diagram')) return { text: '', placeholder: 'diagram' };
    const textBox = find(element, (node) => node.name === 'wsp' && children(node, 'txbx').length > 0);
    return { text: '', placeholder: textBox === undefined ? 'shape' : 'textBox' };
  }

  function vmlRun(element) {
    const image = find(element, (node) => node.name === 'imagedata' && attribute(node, 'id') !== undefined);
    if (image !== undefined) return pictureRun(attribute(image, 'id'), attribute(image, 'title') ?? '');
    if (find(element, (node) => node.name === 'textbox') !== undefined) return { text: '', placeholder: 'textBox' };
    return { text: '', placeholder: element.name === 'object' ? 'object' : 'shape' };
  }

  function pictureRun(id, description) {
    const relationship = related.get(id);
    const part = relationship === undefined || relationship.external ? '' : relationship.target;
    const image = { src: part, title: null };
    const entry = pkg.zip.entries.get(part);
    if (entry !== undefined) image.crc = entry.crc;
    return { text: description === '' ? part.slice(part.lastIndexOf('/') + 1) : description, image };
  }

  function noteTracked(properties) {
    if (properties !== undefined && children(properties).some((element) => TRACKED.has(element.name))) tracked = true;
  }

  function add(leaf) {
    for (const runs of leaf.cells ?? [leaf.runs]) for (const { text } of runs) textLength += text.length;
    if (textLength > MAX_TEXT) throw new OfficeError('tooMuchText', `readDocx: expected at most ${MAX_TEXT} characters of text`);
    const line = leaves.length + 1;
    leaves.push({ ...leaf, lines: [line, line] });
  }

  return { leaves, blocks, tracked: () => tracked };
}

// appends text to the runs, merged into the last run when its formatting and link are the same
function append(runs, run, link) {
  if (link !== null) run.link = link;
  const last = runs.at(-1);
  if (last !== undefined && sameFormat(last, run)) last.text += run.text;
  else runs.push(run);
}

function sameFormat(a, b) {
  if (a.break || a.image !== undefined || a.placeholder !== undefined) return false;
  return a.strong === b.strong && a.em === b.em && a.underline === b.underline && a.strike === b.strike && a.link === b.link;
}

function formatOf(properties) {
  const format = {};
  if (properties === undefined) return format;
  const toggle = (name) => isOn(child(properties, name));
  if (toggle('b')) format.strong = true;
  if (toggle('i')) format.em = true;
  const underline = child(properties, 'u');
  if (underline !== undefined && attribute(underline, 'val') !== 'none') format.underline = true;
  if (toggle('strike') || toggle('dstrike')) format.strike = true;
  return format;
}

function isOn(element) {
  return element !== undefined && !OFF.has(attribute(element, 'val'));
}

function mathText(element) {
  let text = '';
  const visit = (node) => {
    for (const child of node.children) {
      if (typeof child === 'string') continue;
      if (child.name === 't') text += textOf(child);
      else visit(child);
    }
  };
  visit(element);
  return text;
}

function child(element, name) {
  return element === undefined ? undefined : children(element, name)[0];
}

// the `val` of an element's first child of a name
function childValue(element, name) {
  const found = child(element, name);
  return found === undefined ? undefined : attribute(found, 'val');
}

function contentOf(sdt) {
  const content = child(sdt, 'sdtContent');
  return content === undefined ? [] : children(content);
}

function rowsOf(table) {
  const rows = [];
  const visit = (elements) => {
    for (const element of elements) {
      if (element.name === 'tr') rows.push(element);
      else if (element.name === 'sdt') visit(contentOf(element));
      else if (element.name === 'customXml') visit(children(element));
    }
  };
  visit(children(table));
  return rows;
}

function cellsOf(row) {
  const cells = [];
  const visit = (elements) => {
    for (const element of elements) {
      if (element.name === 'tc') cells.push(element);
      else if (element.name === 'sdt') visit(contentOf(element));
      else if (element.name === 'customXml') visit(children(element));
    }
  };
  visit(children(row));
  return cells;
}

// the first element under `element` in document order for which `test` holds
function find(element, test) {
  for (const child of element.children) {
    if (typeof child === 'string') continue;
    if (test(child)) return child;
    const found = find(child, test);
    if (found !== undefined) return found;
  }
  return undefined;
}

// each paragraph style's name in lower case, base style, outline level and numbering, by id, with the default's id under null
function stylesOf(root) {
  const styles = new Map();
  if (root === null) return styles;
  for (const style of children(root, 'style')) {
    const type = attribute(style, 'type');
    if (type !== undefined && type !== 'paragraph') continue;
    const id = attribute(style, 'styleId');
    const properties = child(style, 'pPr');
    const numbered = numberingProperties(properties);
    styles.set(id, {
      name: childValue(style, 'name')?.toLowerCase() ?? '',
      basedOn: childValue(style, 'basedOn'),
      outline: childValue(properties, 'outlineLvl'),
      numId: numbered.numId,
      level: numbered.level,
    });
    const isDefault = attribute(style, 'default');
    if (isDefault !== undefined && !OFF.has(isDefault)) styles.set(null, id);
  }
  return styles;
}

function styleOf(properties, styles) {
  return childValue(properties, 'pStyle') ?? styles.get(null);
}

// a style and the styles it's based on, nearest first, without repeats
function styleChain(styles, id) {
  const chain = [];
  const seen = new Set();
  for (let at = id; at !== undefined && !seen.has(at) && styles.has(at); at = styles.get(at).basedOn) {
    seen.add(at);
    chain.push(styles.get(at));
  }
  return chain;
}

function headingLevel(properties, chain) {
  const outline = childValue(properties, 'outlineLvl') ?? chain.find((style) => style.outline !== undefined)?.outline;
  const level = Number(outline);
  if (outline !== undefined && Number.isInteger(level) && level >= 0 && level < BODY_LEVEL) return Math.min(level + 1, MAX_HEADING);
  const name = chain[0]?.name ?? '';
  if (name === 'title') return 1;
  const match = HEADING_NAME.exec(name);
  return match === null ? null : Math.min(Number(match[1]), MAX_HEADING);
}

function numberingProperties(properties) {
  const numbered = child(properties, 'numPr');
  return { numId: childValue(numbered, 'numId'), level: childValue(numbered, 'ilvl') };
}

function levelNumber(value) {
  const level = Number(value ?? 0);
  return Number.isInteger(level) && level >= 0 && level <= 8 ? level : 0;
}

// each defined numId's levels, each with its format and start, its overrides applied
function numberingOf(root) {
  const numbering = new Map();
  if (root === null) return numbering;
  const levelsOf = (element) => {
    const levels = new Map();
    for (const level of children(element, 'lvl')) levels.set(levelNumber(attribute(level, 'ilvl')), levelOf(level));
    return levels;
  };
  const abstracts = new Map(children(root, 'abstractNum').map((abstract) => [attribute(abstract, 'abstractNumId'), levelsOf(abstract)]));
  for (const num of children(root, 'num')) {
    const levels = new Map(abstracts.get(childValue(num, 'abstractNumId')) ?? []);
    for (const override of children(num, 'lvlOverride')) {
      const level = levelNumber(attribute(override, 'ilvl'));
      const replaced = child(override, 'lvl');
      const definition = replaced === undefined ? { ...(levels.get(level) ?? UNDEFINED_LEVEL) } : levelOf(replaced);
      const startOverride = childValue(override, 'startOverride');
      if (startOverride !== undefined) definition.start = whole(startOverride);
      levels.set(level, definition);
    }
    numbering.set(attribute(num, 'numId'), { levels });
  }
  return numbering;
}

function levelOf(level) {
  const start = childValue(level, 'start');
  return { format: childValue(level, 'numFmt') ?? UNDEFINED_LEVEL.format, start: start === undefined ? UNDEFINED_LEVEL.start : whole(start) };
}

function whole(value) {
  const number = Number(value);
  return Number.isInteger(number) && number >= 0 ? number : 0;
}
