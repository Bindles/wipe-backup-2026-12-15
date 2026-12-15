/** Measure the hue each family actually sits on, from the INTENT palette. */
import { lab, hue, chroma } from './contrast.js';
import { INTENT, ROLES } from './palette.js';

const byFamily = {};
for (const paletteName of ['light', 'dark']) {
  for (const [role, hex] of Object.entries(INTENT[paletteName])) {
    const family = ROLES[role].family;
    if (family === 'neutral') continue;
    (byFamily[family] ??= []).push({ role, paletteName, hex, h: hue(hex), c: chroma(hex), l: lab(hex)[0] });
  }
}

for (const [family, entries] of Object.entries(byFamily)) {
  const avg = entries.reduce((s, e) => s + Math.cos((e.h * Math.PI) / 180), 0) / entries.length;
  const avgSin = entries.reduce((s, e) => s + Math.sin((e.h * Math.PI) / 180), 0) / entries.length;
  const meanHue = ((Math.atan2(avgSin, avg) * 180 / Math.PI) + 360) % 360;
  console.log(`${family}: mean hue ${meanHue.toFixed(0)}  (from ${entries.length} intent colors)`);
  for (const e of entries) console.log(`  ${e.paletteName} ${e.role.padEnd(22)} ${e.hex} hue ${e.h.toFixed(0)} chroma ${e.c.toFixed(1)} L* ${e.l.toFixed(0)}`);
}

const neutral = ['light', 'dark'].flatMap(p => Object.entries(INTENT[p]).filter(([role]) => ROLES[role].family === 'neutral').map(([role, hex]) => ({ p, role, hex, l: lab(hex)[0], c: chroma(hex) })));
console.log('\nneutral roles:');
for (const n of neutral) console.log(`  ${n.p} ${n.role.padEnd(22)} ${n.hex} L* ${n.l.toFixed(0)} chroma ${n.c.toFixed(1)} hue ${hue(n.hex).toFixed(0)}`);