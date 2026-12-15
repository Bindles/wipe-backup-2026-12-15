/**
 * Grammar corpus — the grammars Strata actually loads.
 *
 * Two sources are supported because they matter differently:
 *   grammars-shiki/package/dist  — the grammars the Strata client renders
 *                                  (@shikijs/langs 1.29.2, fetched from npm).
 *   grammars/                    — the classic TextMate bundles, kept as a
 *                                  cross-check: a rule reachable there is
 *                                  reachable in the wider ecosystem too.
 *
 * A rule is live only if a grammar can actually assign that scope path — as a
 * name it emits, or as a prefix of a name it emits. Shiki's own scope matching
 * is prefix-based, so this is the same test Shiki performs.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.dirname(fileURLToPath(import.meta.url));

/** Every `name` value a grammar can assign (patterns, captures, injections). */
function namesFromObject(node, out) {
  if (node === null || typeof node !== 'object') return;
  if (Array.isArray(node)) { for (const item of node) namesFromObject(item, out); return; }
  if (typeof node.name === 'string') out.add(node.name);
  for (const value of Object.values(node)) namesFromObject(value, out);
}

function namesFromXml(text, out) {
  for (const match of text.matchAll(/<key>name<\/key>\s*<string>([^<]*)<\/string>/g))
    out.add(match[1].trim());
}

/** lang id -> Set of scope names, from one grammar module. */
function parseModule(file) {
  const text = fs.readFileSync(file, 'utf8');
  const raw = text.match(/JSON\.parse\("((?:[^"\\]|\\.)*)"\)/);
  if (!raw) return null;
  const json = JSON.parse(JSON.parse('"' + raw[1] + '"'));
  const names = new Set();
  namesFromObject(json, names);
  return { id: json.name ?? path.basename(file, '.mjs'), names, embedded: json.embeddedLangs ?? [] };
}

function parseXml(file) {
  const names = new Set();
  namesFromXml(fs.readFileSync(file, 'utf8'), names);
  return { id: path.basename(file).replace(/\.(plist|tmLanguage)$/, '').toLowerCase(), names, embedded: [] };
}

/** lang id -> { names, embedded } for every grammar in a directory. */
export function corpus(dirName) {
  const dir = path.join(ROOT, dirName);
  if (!fs.existsSync(dir)) return new Map();
  const out = new Map();
  for (const file of fs.readdirSync(dir).sort()) {
    if (file.endsWith('.mjs')) { const g = parseModule(path.join(dir, file)); if (g) out.set(g.id, g); }
    else if (file.endsWith('.plist') || file.endsWith('.tmLanguage')) { const g = parseXml(path.join(dir, file)); if (g) out.set(g.id, g); }
  }
  return out;
}

/** Which languages can produce `scope` (exact assignment or as a prefix). */
export function reachableBy(scope, corpusMap) {
  const hits = [];
  for (const [id, grammar] of corpusMap) {
    for (const name of grammar.names) {
      if (name === scope || name.startsWith(scope + '.')) { hits.push(id); break; }
    }
  }
  return hits.sort();
}
