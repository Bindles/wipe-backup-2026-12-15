/**
 * Shiki theme generated from the map + palette.
 *
 * Every color is a CSS custom property, so the theme carries no raw colors —
 * they live in the generated sheet (shiki.css), matching the repo's
 * tokens-only styling rule. Variable names are the upstream ones
 * (`--shiki-foreground`, `--shiki-token-*`, `--shiki-ansi-*`) plus the roles
 * the map adds, so anything already styled by the existing sheet keeps working.
 */
import { MAP, ANSI } from './map.js';
import { PALETTE, SURFACE, ROLES } from './palette.js';

const PREFIX = '--shiki-';

/** One tokenColors entry per map rule, in map order. */
export function theme({ palette = 'dark', name = 'strata-syntax-map' } = {}) {
  const tokenColors = [];

  for (const rule of MAP) {
    const settings = {};
    if (rule.role !== undefined) settings.foreground = `var(${PREFIX}${rule.role})`;
    if (rule.style !== undefined) settings.fontStyle = rule.style;
    if (Object.keys(settings).length === 0) continue;
    tokenColors.push({
      scope: rule.scope.length === 1 ? rule.scope[0] : rule.scope.slice(),
      settings,
    });
  }

  const colors = {
    'editor.foreground': `var(${PREFIX}foreground)`,
    'editor.background': `var(${PREFIX}background)`,
  };
  for (const role of ANSI) colors[`terminal.${titleCase(role)}`] = `var(${PREFIX}${role})`;

  return { name, type: palette, tokenColors, colors };
}

/** `ansi-bright-green` -> `ansiBrightGreen`, the name Shiki's `colors` block uses. */
function titleCase(role) {
  return role.split('-').map(part => part[0].toUpperCase() + part.slice(1)).join('');
}

/** Roles the theme declares, for the sheet generator. */
export function declaredRoles() {
  const roles = new Set(['foreground', 'background']);
  for (const rule of MAP) if (rule.role !== undefined) roles.add(rule.role);
  for (const role of ANSI) roles.add(role);
  return [...roles];
}

export { ROLES };
