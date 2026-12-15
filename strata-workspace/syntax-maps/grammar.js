/**
 * Real-grammar coverage check.
 *
 * Every rule in the map claims a TextMate scope path. A rule is only live if
 * some grammar can actually produce that path — either as a name it assigns or
 * as a prefix of a name it assigns. This is what separates a syntax map from a
 * colour list: no invented scopes.
 *
 * Grammars live in grammars/ (pulled from the TextMate bundles; see README).
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { paths } from './resolve.js';

const GRAMMAR_DIR = path.join(path.dirname(fileURLToPath(import.meta.url)), 'grammars');

/** Extract every scope name a grammar assigns (patterns, captures, injections). */
export function grammarNames(file) {
  const text = fs.readFileSync(path.join(GRAMMAR_DIR, file), 'utf8');
  const names = new Set();
  for (const match of text.matchAll(/<key>name<\/key>\s*<string>([^<]*)<\/string>/g))
    names.add(match[1].trim());
  return names;
}

/** Every file in grammars/, mapped to its scope-name set. */
export function corpus() {
  const out = new Map();
  for (const file of fs.readdirSync(GRAMMAR_DIR).sort()) {
    const names = grammarNames(file);
    if (names.size > 0) out.set(file, names);
  }
  return out;
}

/** Which grammars can produce a claimed scope path (exact or as a prefix). */
export function reachable(scope, corpus) {
  const hits = [];
  for (const [file, names] of corpus) {
    if (names.has(scope)) { hits.push(file); continue; }
    const prefix = scope + '.';
    for (const name of names) if (name.startsWith(prefix)) { hits.push(file); break; }
  }
  return hits;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const corpusMap = corpus();
  const dead = [];
  console.log('Grammar corpus:');
  for (const [file, names] of corpusMap) console.log(`  ${file}  ${names.size} scope names`);
  console.log('\nRule coverage (scope -> grammars that can produce it):');
  for (const scope of paths()) {
    const hits = reachable(scope, corpusMap);
    if (hits.length === 0) dead.push(scope);
    console.log(`  ${scope.padEnd(46)} ${hits.length ? hits.join(', ') : 'NOT REACHABLE'}`);
  }
  console.log(`\nUnreachable against this corpus: ${dead.length} of ${paths().length}`);
  if (dead.length) console.log(dead.map(s => '  - ' + s).join('\n'));
}
