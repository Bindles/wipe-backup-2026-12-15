// Probe: what does the sync core highlighter expose?
import { createHighlighterCoreSync } from '@shikijs/core';
import { createJavaScriptRegexEngine, defaultJavaScriptRegexConstructor } from '@shikijs/engine-javascript';
import langRuby from '@shikijs/langs/ruby';

const engine = createJavaScriptRegexEngine({
  forgiving: true,
  regexConstructor: p => defaultJavaScriptRegexConstructor(p, { lazyCompileLength: Number.POSITIVE_INFINITY }),
});

const hl = createHighlighterCoreSync({ themes: [], langs: [langRuby], engine });
console.log('methods:', Object.keys(hl));

const out = hl.codeToTokens('def greet\n  puts "hi"\nend', { lang: 'ruby', theme: 'x' });
console.log(JSON.stringify(out.tokens[0], null, 1));
