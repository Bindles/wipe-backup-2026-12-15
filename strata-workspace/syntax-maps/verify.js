/**
 * Verification — four checks, all against Shiki itself rather than against
 * anything I assumed.
 *
 *  1. Resolver agreement: for every real token Shiki produces from the fixture
 *     set, compare my resolver's role with the color Shiki assigns to my own
 *     theme. The two must agree token for token.
 *  2. Contrast: every role against the real code-block surface, per WCAG tier.
 *  3. Separation: roles in the same hue family must be at least ΔE 6 apart and
 *     roles in different families at least ΔE 12 apart, so no two roles read as
 *     the same color. Terminal roles are compared with terminal roles only.
 *  4. Coverage: which map rules actually fire on real tokens, which are
 *     reachable but not exercised, and which are unreachable in Shiki's
 *     grammars and therefore have nothing to prove.
 *
 * Run: node verify.js            (add --json for machine-readable output)
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { createHighlighterCoreSync, createCssVariablesTheme } from '@shikijs/core';
import { createJavaScriptRegexEngine, defaultJavaScriptRegexConstructor } from '@shikijs/engine-javascript';

import { MAP } from './map.js';
import { PALETTE, SURFACE, ROLES, TARGETS, SEPARATION } from './palette.js';
import { resolve, paths } from './resolve.js';
import { contrast, deltaE } from './contrast.js';
import { theme } from './theme.js';
import { FIXTURES } from './fixtures.js';
import { corpus } from './corpus.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const ENGINE = createJavaScriptRegexEngine({
  forgiving: true,
  regexConstructor: pattern => defaultJavaScriptRegexConstructor(pattern, { lazyCompileLength: Number.POSITIVE_INFINITY }),
});

/** Shiki's font-style bits, as vscode-textmate encodes them. */
const STYLE_BITS = { italic: 1, bold: 2, underline: 4, strikethrough: 8 };

/** `var(--shiki-token-keyword)` -> `token-keyword` */
function varToRole(color) {
  return color.startsWith('var(') ? color.slice(4, -1).replace(/^--shiki-/, '') : null;
}

/** Scope names for one token, from Shiki's explanation (real grammar output). */
function scopesOf(token) {
  return (token.explanation?.[0]?.scopes ?? []).map(entry => entry.scopeName);
}

async function loadLanguages(ids) {
  const langs = [];
  for (const id of ids) {
    const mod = await import(`@shikijs/langs/${id}`);
    langs.push(mod.default);
  }
  return langs;
}

async function main() {
  const ids = [...new Set(FIXTURES.map(f => f.lang))];
  const langs = await loadLanguages(ids);

  const upstream = createCssVariablesTheme({ name: 'css-variables', variablePrefix: '--shiki-', fontStyle: true });
  const mine = theme({ palette: 'dark', name: 'strata-map' });
  const hl = createHighlighterCoreSync({ themes: [mine, upstream], langs, engine: ENGINE });

  /* ---------- 1. resolver agreement + 4. coverage ---------- */
  const fired = new Map();          // map path -> languages it fired in
  const tokensByRole = new Map();   // role -> token count
  const mismatches = [];
  const improvements = new Map();   // upstream role -> my role, counts
  let totalTokens = 0;

  for (const fixture of FIXTURES) {
    const result = hl.codeToTokens(fixture.code, {
      lang: fixture.lang, theme: mine.name, includeExplanation: 'scopeName',
    });
    const base = hl.codeToTokens(fixture.code, {
      lang: fixture.lang, theme: 'css-variables', includeExplanation: 'scopeName',
    });

    // Token counts differ between themes (Shiki merges neighbouring tokens when
    // they resolve to the same colour), so align by offset, never by index.
    const baseColors = new Map();
    for (const lineTokens of base.tokens) for (const token of lineTokens) baseColors.set(token.offset, varToRole(token.color));

    for (let line = 0; line < result.tokens.length; line += 1) {
      for (const token of result.tokens[line]) {
        const stack = scopesOf(token);
        if (stack.length === 0) continue;
        totalTokens += 1;
        const mineRole = resolve(stack);
        const shikiRole = varToRole(token.color);
        if (mineRole.role !== shikiRole) {
          mismatches.push({ lang: fixture.lang, stack: stack.join(' '), mine: mineRole.role, shiki: shikiRole });
        }
        const shikiStyle = token.fontStyle ?? 0;
        if ((mineRole.style ? STYLE_BITS[mineRole.style] : 0) !== shikiStyle) {
          mismatches.push({ lang: fixture.lang, stack: stack.join(' '), mine: `style:${mineRole.style}`, shiki: `bits:${shikiStyle}` });
        }
        if (mineRole.via) fired.set(mineRole.via, new Set([...(fired.get(mineRole.via) ?? []), fixture.lang]));
        if (mineRole.styleVia) fired.set(mineRole.styleVia, new Set([...(fired.get(mineRole.styleVia) ?? []), fixture.lang]));
        tokensByRole.set(mineRole.role, (tokensByRole.get(mineRole.role) ?? 0) + 1);

        const upstreamRole = baseColors.get(token.offset);
        if (upstreamRole && upstreamRole !== mineRole.role) {
          improvements.set(`${upstreamRole} -> ${mineRole.role}`, (improvements.get(`${upstreamRole} -> ${mineRole.role}`) ?? 0) + 1);
        }
      }
    }
  }

  /* ---------- 2 + 3. contrast and separation, from the shared rule ---------- */
  const failures = [];
  for (const paletteName of ['light', 'dark']) failures.push(...violations(PALETTE[paletteName], paletteName).map(v => ({ palette: paletteName, ...v })));
  const contrastFail = failures.filter(v => v.kind === 'contrast');
  const collapsed = failures.filter(v => v.kind === 'separation');
  const outOfBand = failures.filter(v => v.kind === 'lightness');

  /* ---------- 4b. static reachability in Shiki's own grammars ---------- */
  const shikiCorpus = corpus('grammars-shiki/package/dist');
  const fixtureIds = new Set(ids);
  const neverFired = [];
  for (const p of paths()) {
    if (fired.has(p)) continue;
    const reachable = [...shikiCorpus.values()].filter(grammar =>
      [...grammar.names].some(name => name === p || name.startsWith(p + '.')));
    neverFired.push({
      path: p,
      languagesInCorpus: reachable.length,
      languagesInFixtures: reachable.filter(g => fixtureIds.has(g.id)).map(g => g.id),
    });
  }

  /* ---------- report ---------- */
  const report = {
    tokens: totalTokens,
    languages: ids.length,
    roles: Object.keys(PALETTE.dark).length,
    resolverMismatches: mismatches,
    contrastFailures: contrastFail,
    collapsedRoles: collapsed,
    lightnessBand: outOfBand,
    firedRules: fired.size,
    declaredRules: paths().length,
    neverFired,
    roleCounts: [...tokensByRole.entries()].sort((a, b) => b[1] - a[1]),
    improvements: [...improvements.entries()].sort((a, b) => b[1] - a[1]),
  };

  console.log(`tokens checked: ${report.tokens} across ${report.languages} grammars`);
  console.log(`resolver agreement: ${mismatches.length === 0 ? 'exact (0 mismatches)' : `${mismatches.length} mismatches`}`);
  for (const m of report.resolverMismatches.slice(0, 12)) console.log(`  ${m.lang} | ${m.stack} | mine=${m.mine} shiki=${m.shiki}`);

  console.log(`\ncontrast: ${contrastFail.length === 0 ? 'all roles pass their tier' : `${contrastFail.length} failures`}`);
  for (const f of report.contrastFailures) console.log(`  ${f.palette} ${f.role} ${f.hex} ${f.ratio} < ${f.target}`);

  console.log(`\nseparation (CIE76, style and brightness can carry the difference): ${collapsed.length === 0 ? 'every pair in a context is separable' : `${collapsed.length} pairs not separable`}`);
  for (const c of report.collapsedRoles.slice(0, 20)) console.log(`  ${c.palette} ${c.context} ${c.role} vs ${c.other} — ΔE ${c.distance} < ${c.needed}`);
  if (outOfBand.length > 0) {
    console.log(`  lightness band: ${outOfBand.length} roles outside their intended L* band`);
    for (const v of outOfBand.slice(0, 10)) console.log(`  ${v.palette} ${v.role} ${v.hex} L* ${v.l} outside ${v.band}`);
  }

  console.log(`\ncoverage: ${report.firedRules} of ${report.declaredRules} rules fired on real tokens`);
  const unreachable = report.neverFired.filter(r => r.languagesInCorpus === 0);
  console.log(`  never fired but reachable in Shiki's grammars: ${report.neverFired.length - unreachable.length}`);
  console.log(`  not reachable in any of ${shikiCorpus.size} Shiki grammars (invented): ${unreachable.length}`);
  for (const r of report.neverFired) {
    const inFixtures = r.languagesInFixtures.length > 0 ? ` (in fixtures: ${r.languagesInFixtures.join(',')})` : '';
    console.log(`  ${r.languagesInCorpus === 0 ? 'UNREACHABLE ' : 'reachable  '} ${r.path} [${r.languagesInCorpus}]${inFixtures}`);
  }

  console.log('\nroles hit, by token count:');
  for (const [role, count] of report.roleCounts) console.log(`  ${count.toString().padStart(4)} ${role}`);

  console.log('\nwhere the map is finer than the upstream buckets:');
  for (const [pair, count] of report.improvements.slice(0, 25)) console.log(`  ${count.toString().padStart(4)} ${pair}`);

  if (process.argv.includes('--json')) {
    fs.writeFileSync(path.join(ROOT, 'report.json'), JSON.stringify(report, null, 2));
    console.log('\nreport.json written');
  }

  hl.dispose();
  const failed = report.resolverMismatches.length + report.contrastFailures.length + report.collapsedRoles.length + unreachable.length;
  process.exit(failed > 0 ? 1 : 0);
}

main().catch(error => { console.error(error); process.exit(2); });

if (import.meta.url !== pathToFileURL(process.argv[1] ?? '').href) { /* imported, not run */ }
