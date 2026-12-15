/**
 * Palette tuner — solves the separation rule defined in separation.js.
 *
 * Each role keeps its hue family, its contrast tier and its lightness band, and
 * the tuner only moves a role along its own family hue: lightness steps plus a
 * little chroma. That keeps the result looking like the design intent instead of
 * a solver's mush, and it makes the search small enough to run in seconds.
 *
 * Plain hill-climbing gets stuck on the neutral family — several roles that all
 * want to be the same gray — so the search runs a handful of seeded starts inside
 * each family and keeps the best solution found.
 *
 * Run: node tune.js            (add --dry to print without writing)
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { INTENT, SURFACE, ROLES, NEUTRAL_CHROMA_MAX } from './palette.js';
import { lab, contrast, deltaE } from './contrast.js';
import { pairDeficit, roleOk, rolesByContext, L_RANGE, violations, intentHue } from './separation.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const DRIFT_WEIGHT = 0.10;

/* ---- Lab <-> hex ---- */
function invf(t) { return t > 0.206897 ? t ** 3 : (t - 16 / 116) / 7.787; }

function labToHex([L, a, b]) {
  const x = invf((L + 16) / 116 + a / 500) * 0.95047;
  const y = invf((L + 16) / 116);
  const z = invf((L + 16) / 116 - b / 200) * 1.08883;
  const rgb = [
    3.2406 * x - 1.5372 * y - 0.4986 * z,
    -0.9689 * x + 1.8758 * y + 0.0415 * z,
    0.0557 * x - 0.2040 * y + 1.0570 * z,
  ].map(c => {
    /* Out-of-gamut values clamp to the sRGB edge, which is why a candidate is
       checked as the hex it actually produces, not as the Lab values asked for. */
    const s = Math.min(1, Math.max(0, c <= 0.0031308 ? c * 12.92 : 1.055 * (c ** (1 / 2.4)) - 0.055));
    return Math.round(s * 255);
  });
  return '#' + rgb.map(v => v.toString(16).padStart(2, '0')).join('');
}

/** A role moves along its own measured intent hue, varying lightness and chroma. */
function candidateValues(role, paletteName) {
  const [lo, hi] = L_RANGE[paletteName];
  const family = ROLES[role].family;
  const rad = intentHue(role, paletteName) * Math.PI / 180;
  const intentValues = lab(INTENT[paletteName][role]);
  const intentChroma = Math.hypot(intentValues[1], intentValues[2]);
  const cMin = family === 'neutral' ? 0 : Math.max(0, intentChroma - 12);
  const cMax = family === 'neutral' ? NEUTRAL_CHROMA_MAX : Math.min(48, intentChroma + 12);
  const out = [];
  for (let L = lo; L <= hi; L += 2) {
    for (let c = cMin; c <= cMax; c += 4) {
      const values = [L, c * Math.cos(rad), c * Math.sin(rad)];
      const hex = labToHex(values);
      /* The hex round trip can clip at the sRGB edge, so check what the color
         actually reads as, not just what we asked for. */
      if (roleOk(role, hex, paletteName, lab(hex))) out.push({ hex, values: lab(hex) });
    }
  }
  return out;
}

/** Score a full palette: separation deficit plus a penalty for drifting off intent. */
function score(valuesByRole, paletteName, grouped) {
  let total = 0;
  for (const roles of Object.values(grouped)) {
    for (let i = 0; i < roles.length; i += 1) {
      for (let j = i + 1; j < roles.length; j += 1) {
        total += pairDeficit(roles[i], roles[j], valuesByRole[roles[i]], valuesByRole[roles[j]]);
      }
    }
  }
  for (const [role, values] of Object.entries(valuesByRole)) {
    const intent = lab(INTENT[paletteName][role]);
    total += DRIFT_WEIGHT * Math.hypot(values[0] - intent[0], values[1] - intent[1], values[2] - intent[2]);
  }
  return total;
}

function hillClimb(start, paletteName) {
  const grouped = rolesByContext(INTENT[paletteName]);
  const values = Object.fromEntries(Object.entries(start).map(([role, hex]) => [role, lab(hex)]));
  let total = score(values, paletteName, grouped);

  for (let pass = 0; pass < 60; pass += 1) {
    let improved = false;
    for (const [context, roles] of Object.entries(grouped)) {
      for (const role of roles) {
        const intent = lab(INTENT[paletteName][role]);
        const others = roles.filter(other => other !== role);
        let bestHex = null, bestDelta = 0;
        for (const candidate of candidateValues(role, paletteName, values[role])) {
          let delta = DRIFT_WEIGHT * (Math.hypot(candidate.values[0] - intent[0], candidate.values[1] - intent[1], candidate.values[2] - intent[2])
            - Math.hypot(values[role][0] - intent[0], values[role][1] - intent[1], values[role][2] - intent[2]));
          for (const other of others) {
            delta += pairDeficit(role, other, candidate.values, values[other]) - pairDeficit(role, other, values[role], values[other]);
          }
          if (delta < bestDelta - 0.001) { bestDelta = delta; bestHex = candidate.hex; }
        }
        if (bestHex) { values[role] = lab(bestHex); total += bestDelta; improved = true; }
      }
    }
    if (!improved) break;
  }
  return { values, total };
}

/** Seeded start: roles sit on their family hue at spread-out lightnesses. */
function seededStart(paletteName, seed) {
  let state = seed;
  const next = () => { state = (state * 1103515245 + 12345) % 2147483648; return state / 2147483648; };
  const [lo, hi] = L_RANGE[paletteName];
  const out = {};
  for (const [role, hex] of Object.entries(INTENT[paletteName])) {
    const family = ROLES[role].family;
    const rad = intentHue(role, paletteName) * Math.PI / 180;
    const intentChroma = Math.hypot(lab(hex)[1], lab(hex)[2]);
    const c = family === 'neutral' ? next() * NEUTRAL_CHROMA_MAX : Math.max(0, intentChroma - 12) + next() * 24;
    const candidate = labToHex([lo + next() * (hi - lo), c * Math.cos(rad), c * Math.sin(rad)]);
    /* Start from a feasible point: if the seeded color cannot satisfy the rule,
       take the first candidate on that role's family hue that can. */
    if (roleOk(role, candidate, paletteName, lab(candidate))) out[role] = candidate;
    else {
      const first = candidateValues(role, paletteName)[0];
      out[role] = first ? first.hex : INTENT[paletteName][role];
    }
  }
  return out;
}

const solved = {};
for (const paletteName of ['light', 'dark']) {
  const grouped = rolesByContext(INTENT[paletteName]);
  let best = null, bestScore = Infinity;
  for (const start of [INTENT[paletteName], ...Array.from({ length: 6 }, (_, i) => seededStart(paletteName, 29 + i * 101))]) {
    const result = hillClimb(start, paletteName);
    if (result.total < bestScore) { bestScore = result.total; best = Object.fromEntries(Object.entries(result.values).map(([role, v]) => [role, labToHex(v)])); }
  }
  solved[paletteName] = best;

  const before = violations(INTENT[paletteName], paletteName);
  const after = violations(best, paletteName);
  console.log(`${paletteName}: ${before.length} failing checks -> ${after.length} (score ${bestScore.toFixed(2)})`);
  for (const [role, hex] of Object.entries(best)) {
    if (hex !== INTENT[paletteName][role]) {
      console.log(`  ${role.padEnd(23)} ${INTENT[paletteName][role]} -> ${hex}  moved ΔE ${deltaE(INTENT[paletteName][role], hex).toFixed(1)}  contrast ${contrast(hex, SURFACE[paletteName].background).toFixed(2)}  L* ${lab(hex)[0].toFixed(0)}`);
    }
  }
  for (const v of after) {
    const required = Array.isArray(v.required) ? `${v.required[0]}–${v.required[1]}` : v.required.toFixed(2);
    console.log(`  still failing: ${v.kind} ${v.role}${v.other ? ' vs ' + v.other : ''}  actual ${v.actual.toFixed(2)}  required ${required}`);
  }
}

if (!process.argv.includes('--dry')) {
  const source = fs.readFileSync(path.join(ROOT, 'palette.js'), 'utf8');
  const blockStart = source.indexOf('export const PALETTE = {');
  const blockEnd = source.indexOf('\n};', blockStart);
  if (blockStart === -1 || blockEnd === -1) { console.error('could not locate the PALETTE block'); process.exit(2); }
  const body = ['light', 'dark'].map(paletteName => {
    const lines = Object.entries(solved[paletteName]).map(([role, hex]) => `    '${role}': '${hex}',`).join('\n');
    return `  ${paletteName}: {\n${lines}\n  }`;
  }).join(',\n');
  const moved = ['light', 'dark'].map(p => Object.entries(solved[p]).filter(([role, hex]) => hex !== INTENT[p][role]).length);
  const block = `export const PALETTE = {\n${body}\n};`;
  fs.writeFileSync(path.join(ROOT, 'palette.js'), source.slice(0, blockStart) + block + source.slice(blockEnd + 3));
  console.log(`wrote PALETTE block (${moved[0]} light + ${moved[1]} dark roles moved from intent)`);
}
