/** Round-trip check: does labToHex keep a color on the hue it was built from? */
import { lab, hue, chroma } from './contrast.js';
import { FAMILY_HUE } from './palette.js';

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
    const s = c <= 0.0031308 ? c * 12.92 : 1.055 * (c ** (1 / 2.4)) - 0.055;
    return Math.round(Math.min(1, Math.max(0, s)) * 255);
  });
  return '#' + rgb.map(v => v.toString(16).padStart(2, '0')).join('');
}

console.log('white:', labToHex([100, 0, 0]), lab(labToHex([100, 0, 0])));
for (const [family, angle] of Object.entries(FAMILY_HUE)) {
  if (angle === null) continue;
  const rad = angle * Math.PI / 180;
  for (const c of [4, 12, 20]) {
    const values = [70, c * Math.cos(rad), c * Math.sin(rad)];
    const hex = labToHex(values);
    console.log(`${family} L70 C${c} -> ${hex}  reads as hue ${hue(hex).toFixed(0)} chroma ${chroma(hex).toFixed(1)}`);
  }
}
