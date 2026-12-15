/** WCAG 2.1 relative luminance and contrast ratio, from hex. */

export function hexToRgb(hex) {
  const h = hex.replace('#', '');
  return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16));
}

export function luminance(hex) {
  const lin = hexToRgb(hex).map(c => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2];
}

export function contrast(foreground, background) {
  const a = luminance(foreground);
  const b = luminance(background);
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

/** CIE Lab (D65) from hex — the perceptual space used to test role separation.
 *  Memoized: the tuner evaluates hundreds of thousands of candidates, and the same
 *  hex keeps coming back. */
const labCache = new Map();

export function lab(hex) {
  const hit = labCache.get(hex);
  if (hit) return hit;
  const [R, G, B] = hexToRgb(hex).map(v => {
    const s = v / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  const x = (0.4124 * R + 0.3576 * G + 0.1805 * B) / 0.95047;
  const y = (0.2126 * R + 0.7152 * G + 0.0722 * B);
  const z = (0.0193 * R + 0.1192 * G + 0.9505 * B) / 1.08883;
  const f = t => t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116;
  const values = [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
  labCache.set(hex, values);
  return values;
}

/** CIE76 distance between two colors. Within one hue family a pair should clear
 *  6, across families 10 — or be 5 L* apart in lightness, which is how shades of
 *  one family read as different roles. See separation.js for the full rule.
 *  Accepts hex strings or Lab triples. */
export function deltaE(first, second) {
  const [L1, a1, b1] = typeof first === 'string' ? lab(first) : first;
  const [L2, a2, b2] = typeof second === 'string' ? lab(second) : second;
  return Math.hypot(L1 - L2, a1 - a2, b1 - b2);
}

/** CIE LCh chroma and hue angle, used to check a color still sits on its family hue.
 *  These also accept a Lab triple. */
export function chroma(color) {
  const [, a, b] = typeof color === 'string' ? lab(color) : color;
  return Math.hypot(a, b);
}

export function hue(color) {
  const [, a, b] = typeof color === 'string' ? lab(color) : color;
  const h = Math.atan2(b, a) * 180 / Math.PI;
  return (h + 360) % 360;
}
