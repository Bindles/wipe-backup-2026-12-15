/**
 * The separation rule, defined once so the tuner and the verifier agree on it.
 *
 * A pair of roles counts as distinguishable when any of these holds:
 *   1. CIE76 distance at or above the family threshold, or
 *   2. same family and at least SEPARATION.neutralLightness apart in lightness
 *      (the grey families cannot reach the threshold by hue, so brightness carries it), or
 *   3. different font styles and some perceptible distance (style carries the difference).
 *
 * Each role keeps the hue its design intent measured at, within HUE_TOLERANCE
 * degrees, and neutral roles stay desaturated. Roles are only compared inside
 * the same rendering context: code colors against code colors, terminal colors
 * against terminal colors. The tuner optimizes this rule through pairDeficit.
 */

import { ROLES, TARGETS, SEPARATION, SURFACE, HUE_TOLERANCE, NEUTRAL_CHROMA_MAX, INTENT, FAMILY_HUE } from './palette.js';
import { lab, contrast, deltaE, chroma, hue } from './contrast.js';
import { MAP } from './map.js';

export const CONTEXTS = { code: ['text', 'decorative'], terminal: ['ansi'] };

export const L_RANGE = { light: [14, 50], dark: [54, 94] };

/** Font style each role carries, read from the fontStyle rules in map.js. */
function collectRoleStyles() {
  const styles = {};
  for (const entry of Object.values(MAP)) {
    if (entry.fontStyle) {
      for (const part of entry.scopes) if (ROLES[part]) styles[part] = entry.fontStyle;
    }
  }
  for (const [role, style] of Object.entries(ROLES)) if (style) styles[role] = style;
  return styles;
}

export const ROLE_STYLES = collectRoleStyles();

/** The hue a role's design intent actually sits on. */
export function intentHue(role, paletteName) { return hue(INTENT[paletteName][role]); }

export function threshold(familyA, familyB) {
  return familyA === familyB ? SEPARATION.sameFamily : SEPARATION.differentFamily;
}

/** 0 when a pair is distinguishable; otherwise how far short it falls. */
export function pairDeficit(roleA, roleB, valuesA, valuesB) {
  const familyA = ROLES[roleA].family;
  const familyB = ROLES[roleB].family;
  const need = threshold(familyA, familyB);
  const de = deltaE(valuesA, valuesB);
  if (de >= need) return 0;
  if (ROLE_STYLES[roleA] !== ROLE_STYLES[roleB] && de >= 3) return 0;
  const sameFamily = familyA === familyB || (familyA === 'neutral' && familyB === 'neutral');
  if (sameFamily && Math.abs(valuesA[0] - valuesB[0]) >= SEPARATION.neutralLightness) return 0;
  return need - de;
}

/** A role keeps its own measured hue (grays keep their slight tint) and its tier. */
export function intentOk(role, values, paletteName) {
  const family = ROLES[role].family;
  if (family === 'neutral') return chroma(values) <= NEUTRAL_CHROMA_MAX;
  const drift = Math.abs(hue(values) - intentHue(role, paletteName));
  return Math.min(drift, 360 - drift) <= HUE_TOLERANCE;
}

export function roleOk(role, hex, paletteName, values = lab(hex)) {
  const tier = ROLES[role].tier;
  if (contrast(hex, SURFACE[paletteName].background) < TARGETS[tier]) return false;
  if (!intentOk(role, values, paletteName)) return false;
  const [lo, hi] = L_RANGE[paletteName];
  return values[0] >= lo && values[0] <= hi;
}

export function rolesByContext(palette) {
  const out = {};
  for (const [context, tiers] of Object.entries(CONTEXTS)) {
    out[context] = Object.keys(palette).filter(role => tiers.includes(ROLES[role].tier));
  }
  return out;
}

/** Every failing check against a palette: contrast, separation, lightness band, intent. */
export function violations(palette, paletteName) {
  const out = [];
  const values = Object.fromEntries(Object.entries(palette).map(([role, hex]) => [role, lab(hex)]));
  const grouped = rolesByContext(palette);

  for (const [role, hex] of Object.entries(palette)) {
    const tier = ROLES[role].tier;
    const ratio = contrast(hex, SURFACE[paletteName].background);
    if (ratio < TARGETS[tier]) out.push({ kind: 'contrast', role, hex, tier, actual: ratio, required: TARGETS[tier] });
    if (!intentOk(role, values[role], paletteName)) out.push({ kind: 'intent', role, hex, actual: hue(values[role]), required: intentHue(role, paletteName), family: ROLES[role].family });
    const [lo, hi] = L_RANGE[paletteName];
    if (values[role][0] < lo || values[role][0] > hi) out.push({ kind: 'lightness', role, hex, actual: values[role][0], required: [lo, hi] });
  }

  for (const [context, roles] of Object.entries(grouped)) {
    for (let i = 0; i < roles.length; i += 1) {
      for (let j = i + 1; j < roles.length; j += 1) {
        const deficit = pairDeficit(roles[i], roles[j], values[roles[i]], values[roles[j]]);
        if (deficit > 0) out.push({ kind: 'separation', context, role: roles[i], other: roles[j], hex: palette[roles[i]], otherHex: palette[roles[j]], actual: deltaE(values[roles[i]], values[roles[j]]), required: threshold(ROLES[roles[i]].family, ROLES[roles[j]].family) });
      }
    }
  }
  return out;
}

/** Total separation deficit for the objective function. */
export function separationDeficit(palette, paletteName) {
  const values = Object.fromEntries(Object.entries(palette).map(([role, hex]) => [role, lab(hex)]));
  let total = 0;
  for (const roles of Object.values(rolesByContext(palette))) {
    for (let i = 0; i < roles.length; i += 1) {
      for (let j = i + 1; j < roles.length; j += 1) total += pairDeficit(roles[i], roles[j], values[roles[i]], values[roles[j]]);
    }
  }
  return total;
}