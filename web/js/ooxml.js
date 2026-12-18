/** What every Office file's reader needs: its parts within an inflated budget, relationships, part names, elements by local name and pictures. */

import { entryBytes, entryText, readZip, ZipError } from './zip.js';
import { parseXml, XmlError } from './xml.js';
import { imageType } from './file-kinds.js';

/** @typedef {import('./zip.js').Zip} Zip */
/** @typedef {{ zip: Zip, budget: { left: number } }} Package */
/** @typedef {{ type: string, target: string, external: boolean }} Relationship   type: its Type's last segment; target: a part, or an external address */

/** The most bytes an Office file's parts inflate to, together. */
export const MAX_INFLATED = 100 * 1024 * 1024;

const MAX_PICTURE = 10 * 1024 * 1024;
const BASE64_CHUNK = 0x8000;

/** An error reading an Office file: `reason` is a ZipError's or an XmlError's, or a reader's own; `part` and `line` where known. */
export class OfficeError extends Error {
  constructor(reason, message, { part = null, line = null } = {}) {
    super(message);
    this.name = 'OfficeError';
    this.reason = reason;
    this.part = part;
    this.line = line;
  }
}

/** Opens an Office file's zip; throws an OfficeError with the ZipError's reason for one Heres doesn't read. */
export function openPackage(bytes) {
  try {
    return { zip: readZip(bytes), budget: { left: MAX_INFLATED } };
  } catch (error) {
    throw officeError(error, null);
  }
}

/** A part's XML root, drawing its size from the budget; rejects with an OfficeError naming the part, with the line for malformed XML. */
export async function partXml(pkg, part) {
  const text = await partText(pkg, part);
  try {
    return parseXml(text);
  } catch (error) {
    throw officeError(error, part);
  }
}

/** A part's text, drawing its size from the budget; rejects with an OfficeError naming the part. */
export async function partText(pkg, part) {
  try {
    const text = await entryText(pkg.zip, part, pkg.budget.left);
    pkg.budget.left -= pkg.zip.entries.get(part).size;
    return text;
  } catch (error) {
    throw officeError(error, part);
  }
}

/** A part's bytes within `limit`, without drawing on the budget; rejects with an OfficeError naming the part. */
export async function partBytes(pkg, part, limit) {
  try {
    return await entryBytes(pkg.zip, part, limit);
  } catch (error) {
    throw officeError(error, part);
  }
}

/** A part's relationships by id, from its folder's `_rels/<name>.rels`, targets resolved against that folder; empty when it has none. */
export async function relationships(pkg, part) {
  const slash = part.lastIndexOf('/');
  const folder = part.slice(0, slash + 1);
  const relsPart = `${folder}_rels/${part.slice(slash + 1)}.rels`;
  const found = new Map();
  if (!pkg.zip.entries.has(relsPart)) return found;
  for (const relationship of descendants(await partXml(pkg, relsPart), 'Relationship')) {
    const type = attribute(relationship, 'Type') ?? '';
    const target = attribute(relationship, 'Target') ?? '';
    const external = attribute(relationship, 'TargetMode') === 'External';
    found.set(attribute(relationship, 'Id'), { type: type.slice(type.lastIndexOf('/') + 1), target: external ? target : partName(folder, target), external });
  }
  return found;
}

/** The part `_rels/.rels` names for a relationship type, such as officeDocument, else `fallback`. */
export async function mainPart(pkg, type, fallback) {
  for (const relationship of (await relationships(pkg, '')).values()) {
    if (relationship.type === type && !relationship.external) return relationship.target;
  }
  return fallback;
}

/** An element's child elements, those of a local name when given. */
export function children(element, name) {
  return element.children.filter((child) => typeof child !== 'string' && (name === undefined || child.name === name));
}

/** An element's descendant elements of a local name, in document order. */
export function descendants(element, name) {
  const found = [];
  const visit = (parent) => {
    for (const child of parent.children) {
      if (typeof child === 'string') continue;
      if (child.name === name) found.push(child);
      visit(child);
    }
  };
  visit(element);
  return found;
}

/** An attribute's value by its local name, whatever its prefix, or undefined. */
export function attribute(element, name) {
  const plain = element.attributes.get(name);
  if (plain !== undefined) return plain;
  const suffix = `:${name}`;
  for (const [qualified, value] of element.attributes) if (qualified.endsWith(suffix)) return value;
  return undefined;
}

/** The elements an `mc:AlternateContent` stands for: its `mc:Fallback`'s children when it has one, else its first `mc:Choice`'s. */
export function alternateContent(element) {
  const chosen = children(element, 'Fallback')[0] ?? children(element, 'Choice')[0];
  return chosen === undefined ? [] : children(chosen);
}

/** A picture part as `{ url }`, a `data:` URL, or an image loader's placeholder: `{ reason: 'format', format }`, `tooLarge` or `notFound`. */
export async function pictureUrl(pkg, part) {
  const type = imageType(part);
  if (type === null) {
    const name = part.slice(part.lastIndexOf('/') + 1);
    return { reason: 'format', format: name.includes('.') ? name.slice(name.lastIndexOf('.') + 1).toUpperCase() : '' };
  }
  try {
    return { url: `data:${type};base64,${base64(await partBytes(pkg, part, MAX_PICTURE))}` };
  } catch (error) {
    if (error instanceof OfficeError && error.reason === 'tooLarge') return { reason: 'tooLarge' };
    if (error instanceof OfficeError && error.reason === 'missing') return { reason: 'notFound', path: part };
    throw error;
  }
}

// a relationship's target as a part name: from the package root when it starts with /, else from the source part's folder
function partName(folder, target) {
  const segments = target.startsWith('/') ? [] : folder.split('/').filter((segment) => segment !== '');
  for (const segment of target.split('/')) {
    if (segment === '..') segments.pop();
    else if (segment !== '' && segment !== '.') segments.push(segment);
  }
  return segments.join('/');
}

function officeError(error, part) {
  if (error instanceof ZipError) return new OfficeError(error.reason, error.message, { part: error.entry ?? part });
  if (error instanceof XmlError) return new OfficeError(error.reason, `${part}: ${error.message}`, { part, line: error.line });
  return error;
}

function base64(bytes) {
  let binary = '';
  for (let at = 0; at < bytes.length; at += BASE64_CHUNK) binary += String.fromCharCode(...bytes.subarray(at, at + BASE64_CHUNK));
  return btoa(binary);
}
