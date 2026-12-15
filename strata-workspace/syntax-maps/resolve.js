/**
 * Scope resolution — mirrors what Shiki + vscode-textmate actually do.
 *
 * A token carries a stack of TextMate scope names (each name may itself be
 * dotted, e.g. `comment.line.numberless`). Two things decide a token's color:
 *
 *  1. Prefix matching, not equality. A theme selector `comment` matches the
 *     token name `comment.line.numberless` because the name *starts with* the
 *     selector followed by a dot — `matchesOne` in Shiki's core. The theme trie
 *     descends the token name's dot-parts and stops at the deepest selector path
 *     it can reach, so `variable.other.constant` beats `variable.other` for a
 *     token named `variable.other.constant.ts`.
 *  2. Deepest-first walk with parent selectors. Shiki checks the deepest name
 *     first, then walks outward, and a multi-segment selector such as
 *     `markup.fenced_code meta.embedded.block` also requires its parent segments
 *     to appear among the ancestors (in order, skipping allowed).
 *
 * Ties inside one depth are broken by the selector's dot-depth, exactly as
 * `_cmpBySpecificity` compares `scopeDepth` first, then declaration order.
 *
 * Color and font style resolve independently: a fontStyle-only rule (the
 * upstream `emphasis` / `strong` rules) contributes style while the color comes
 * from the deepest rule that actually sets one, falling back to foreground.
 *
 * verify.js proves the agreement: it tokenizes real fixtures with Shiki's own
 * grammars and compares this resolver against Shiki's own theme resolution.
 */
import { MAP } from './map.js';

/** The dot-depth of a selector's final part — vscode-textmate's `scopeDepth`. */
function dotDepth(part) {
  return part.split('.').length;
}

/** scope path -> role, and scope path -> font style, in declaration order. */
const colorRules = [];
const styleRules = [];

for (const rule of MAP) {
  for (const scope of rule.scope) {
    const parts = scope.split(' ');
    const entry = {
      selector: parts,
      depth: dotDepth(parts[parts.length - 1]),
      role: rule.role,
      style: rule.style,
      path: scope,
    };
    if (rule.role !== undefined) colorRules.push(entry);
    if (rule.style !== undefined) styleRules.push(entry);
  }
}

/** Shiki's `matchesOne`: a selector matches a name, or a prefix of it. */
function matchesOne(selector, name) {
  return selector === name || (name.startsWith(selector) && name[selector.length] === '.');
}

/** Shiki's `matches`: last segment on the token name, parents among ancestors. */
function matchesSelector(selector, name, ancestors) {
  if (!matchesOne(selector[selector.length - 1], name)) return false;
  let selectorIndex = selector.length - 2;
  let ancestorIndex = ancestors.length - 1;
  while (selectorIndex >= 0 && ancestorIndex >= 0) {
    if (matchesOne(selector[selectorIndex], ancestors[ancestorIndex])) selectorIndex -= 1;
    ancestorIndex -= 1;
  }
  return selectorIndex < 0;
}

/** Deepest selector path first; declaration order breaks remaining ties (stable sort). */
function pickBest(candidates) {
  return candidates.slice().sort((a, b) => b.depth - a.depth)[0];
}

/** Deepest-first walk over a scope stack, with parent-selector support. */
function deepest(stack, rules) {
  for (let depth = stack.length; depth > 0; depth -= 1) {
    const name = stack[depth - 1];
    const ancestors = stack.slice(0, depth - 1);
    const hit = rules.filter(rule => matchesSelector(rule.selector, name, ancestors));
    if (hit.length > 0) return pickBest(hit);
  }
  return undefined;
}

/**
 * Resolve one token.
 * @param {string[]} stack - the token's TextMate scope stack (shallowest first).
 * @returns {{role: string, style: string|null, via: string|null, styleVia: string|null}}
 */
export function resolve(stack) {
  const color = deepest(stack, colorRules);
  const style = deepest(stack, styleRules);
  return {
    role: color ? color.role : 'foreground',
    style: style ? style.style : null,
    via: color ? color.path : null,
    styleVia: style ? style.path : null,
  };
}

/** Every scope path the map declares (for uniqueness + grammar coverage checks). */
export function paths() {
  return [...new Set(MAP.flatMap(rule => rule.scope))];
}
