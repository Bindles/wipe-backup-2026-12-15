/** Quick look at what Shiki's grammars can actually name, for re-scoping rules. */
import { corpus } from './corpus.js';

const MARKUP_SCOPES = ['list', 'heading', 'quote', 'bold', 'italic', 'raw', 'link', 'diff', 'emphasis'];
const md = corpus('grammars-shiki/package/dist');

for (const id of ['markdown', 'diff', 'log', 'csv', 'ini', 'dotenv', 'http']) {
  const grammar = md.get(id);
  if (!grammar) { console.log(`${id}: not in corpus`); continue; }
  console.log(`\n${id} (${grammar.names.size} names)`);
  for (const name of [...grammar.names].sort()) {
    if (MARKUP_SCOPES.some(word => name.includes(word))) console.log(`  ${name}`);
  }
}
