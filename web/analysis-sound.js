'use strict';
/* PlugShelf – the sounds of the tab Freq Charts. Singers and acoustic instruments are real recordings (sounds/, sources in sounds/CREDITS.md);
   the electronic ones are calculated here, and so is a stand-in should a recording not load. Always a loop of four bars at 96 bpm,
   all in the same key, so any choice of them plays together. AnPlay sends them through one EQ band that can be moved by hand. */

const AN_RATE = 44100, AN_STEP = 60 / 96 / 4, AN_LEN = Math.round(64 * AN_STEP * AN_RATE);
const AN_CHORDS = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]];      // Am F C G
const anFreq = n => 440 * 2 ** ((n - 69) / 12);

/** The ones that are real recordings. */
const AN_REAL = new Set(['mvox', 'fvox', 'bvox', 'kick', 'snare', 'clap', 'toms', 'hats', 'cym', 'perc', 'bassg', 'agtr', 'egtr', 'piano', 'organ', 'vln', 'vla', 'dbass', 'wood', 'brass', 'timp', 'harp']);

const AnSynth = (function () {
  const R = AN_RATE, N = AN_LEN, TAU = 2 * Math.PI;
  let seed = 1;
  const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 2147483648 - 1; };
  const at = step => Math.round(step * AN_STEP * R);
  /** Adds a note; it runs on into the start of the loop, so the loop has no gap. */
  const put = (out, step, seconds, fn) => { const s = at(step), n = Math.min(N, Math.round(seconds * R)); for (let i = 0; i < n; i++) out[(s + i) % N] += fn(i / R, i); return out; };
  /** One biquad over the whole loop, run twice so that it has settled at the seam. */
  function filt(x, type, f, q = .707, g = 0) {
    const w = TAU * Math.min(f, R * .47) / R, c = Math.cos(w), al = Math.sin(w) / (2 * q), A = 10 ** (g / 40);
    let b0, b1, b2, a0, a1, a2;
    if (type === 'lp') [b0, b1, b2, a0, a1, a2] = [(1 - c) / 2, 1 - c, (1 - c) / 2, 1 + al, -2 * c, 1 - al];
    else if (type === 'hp') [b0, b1, b2, a0, a1, a2] = [(1 + c) / 2, -1 - c, (1 + c) / 2, 1 + al, -2 * c, 1 - al];
    else if (type === 'bp') [b0, b1, b2, a0, a1, a2] = [al, 0, -al, 1 + al, -2 * c, 1 - al];
    else [b0, b1, b2, a0, a1, a2] = [1 + al * A, -2 * c, 1 - al * A, 1 + al / A, -2 * c, 1 - al / A];
    const y = new Float32Array(x.length);
    let z1 = 0, z2 = 0;
    for (let run = 0; run < 2; run++) for (let i = 0; i < x.length; i++) { const v = x[i], o = (b0 * v + z1) / a0; z1 = b1 * v - a1 * o + z2; z2 = b2 * v - a2 * o; y[i] = o; }
    return y;
  }
  const add = (...l) => { const o = new Float32Array(N); for (const [x, g] of l) for (let i = 0; i < N; i++) o[i] += x[i] * g; return o; };
  const drive = (x, g) => x.map(v => Math.tanh(v * g));
  const blank = () => new Float32Array(N);
  const noise = () => blank().map(rnd);
  const each = (steps, fn) => { for (let b = 0; b < 4; b++) for (const s of steps) fn(b * 16 + s, b); };
  const env = (t, a, d) => Math.min(1, t / a) * Math.exp(-t / d);
  /** One period in a table: partials [strength], read at any pitch. */
  const table = parts => { const t = new Float32Array(2049); parts.forEach((a, k) => { if (a) for (let i = 0; i <= 2048; i++) t[i] += a * Math.sin(TAU * (k + 1) * i / 2048); }); return p => { const x = (p - Math.floor(p)) * 2048, i = x | 0; return t[i] + (t[i + 1] - t[i]) * (x - i); }; };
  const sawTable = (f, tilt = 0, top = 15000) => table(Array.from({ length: Math.min(300, Math.max(1, Math.floor(top / f))) }, (_, k) => (k + 1) ** (-1 - tilt / 6)));
  /** A plucked string (Karplus-Strong). */
  const pluck = (out, step, f, seconds, bright, gain) => {
    const len = R / f, n = Math.floor(len), line = new Float32Array(n + 1), frac = len - n;
    let last = 0;
    for (let i = 0; i <= n; i++) { last += (rnd() - last) * bright; line[i] = last; }
    let p = 0, prev = 0;
    const loss = Math.exp(-6.9 / (seconds * f));
    return put(out, step, seconds, t => { const a = line[p], b = line[(p + 1) % (n + 1)], v = a + (b - a) * (1 - frac) , o = (v + prev) / 2 * loss; prev = v; line[p] = o; p = (p + 1) % (n + 1); return v * gain * Math.min(1, t * 900) * Math.min(1, (seconds - t) * 30); });
  };
  /** A decaying sine, turned from sample to sample instead of calculated anew. */
  const ring = (out, step, seconds, f, a, d) => { const c = Math.cos(TAU * f / R) * Math.exp(-1 / (d * R)), s = Math.sin(TAU * f / R) * Math.exp(-1 / (d * R)); let x = 0, y = a; return put(out, step, seconds, t => { const v = x; x = v * c + y * s; y = y * c - v * s; return v * Math.min(1, t / .002) * Math.min(1, (seconds - t) / .06); }); };
  const held = (step, len, notes, make, a = .01, r = .08) => out => { const s = len * AN_STEP; for (const n of notes) { const v = make(anFreq(n)); put(out, step, s + r, t => v(t) * Math.min(1, t / a) * (t > s ? Math.max(0, 1 - (t - s) / r) : 1)); } };
  const vib = (f, depth = .004, rate = 5.4, d = .25) => { let p = 0; return t => { p += f * (1 + depth * Math.min(1, t / d) * Math.sin(TAU * rate * t)) / R; return p; }; };
  const MELODY = [[0, 4, 76], [4, 2, 74], [6, 6, 72], [12, 4, 69], [16, 6, 72], [22, 2, 74], [24, 6, 77], [32, 6, 79], [38, 4, 76], [44, 4, 72], [48, 6, 74], [54, 4, 71], [58, 6, 74]];

  /** Vowels as formants on a buzzing source, consonants as noise – recognisable as a voice, but not a singer. */
  function voice(shift, formant, chord) {
    const src = blank(), out = blank(), vowels = [[730, 1090, 2500], [530, 1840, 2600], [400, 800, 2600], [300, 2200, 2900]], parts = vowels.map(blank);
    MELODY.forEach(([s, l, n], k) => {
      for (const c of chord) { const f = anFreq(n + shift + c), tb = sawTable(f, 2, 12000), ph = vib(f, .007); put(parts[k % 4], s, l * AN_STEP * .94, t => tb(ph(t)) * Math.min(1, t / .05) * Math.min(1, (l * AN_STEP * .94 - t) / .06)); }
    });
    vowels.forEach((v, k) => v.forEach((f, i) => { const y = filt(parts[k], 'bp', f * formant, [7, 9, 10][i]); for (let j = 0; j < N; j++) out[j] += y[j] * [2.4, 1.5, 1.6][i]; }));
    parts.forEach(p => { for (let j = 0; j < N; j++) src[j] += p[j]; });
    const ess = blank(), breath = blank();
    MELODY.forEach(([s, l], k) => { if (k % 2) put(ess, s - .55 + 64, .1, t => rnd() * Math.sin(Math.PI * t / .1)); put(breath, s, l * AN_STEP, () => rnd() * .05); });
    return add([out, 1], [filt(src, 'lp', 900), .16], [filt(filt(ess, 'hp', 5200 * formant), 'lp', 10500), 1.1], [filt(breath, 'hp', 3500), .5]);
  }
  const strings = (oct, lo, hi, tilt, voices) => { const o = blank(); AN_CHORDS.forEach((c, b) => c.forEach(n => { for (let v = 0; v < voices; v++) held(b * 16, 15.5, [n + oct], f => { const g = f * (1 + (v - (voices - 1) / 2) * .0035), tb = sawTable(g, tilt), ph = vib(g, .005, 5 + v * .45); return t => tb(ph(t)); }, .16, .25)(o); })); return filt(filt(o, 'hp', lo), 'lp', hi); };
  const ROOT = [33, 29, 36, 31];      // A1 F1 C2 G1

  const make = {
    kick: () => { const o = blank(); each([0, 7, 8], s => put(o, s, .42, t => { const ph = 52 * t + (170 - 52) * .028 * (1 - Math.exp(-t / .028)); return Math.sin(TAU * ph) * env(t, .001, .13) + rnd() * .22 * Math.exp(-t / .003); })); return filt(o, 'eq', 3200, 1, 4); },
    snare: () => { const o = blank(), n = blank(); each([4, 12], s => { put(o, s, .25, t => (Math.sin(TAU * 196 * t) + .5 * Math.sin(TAU * 331 * t)) * env(t, .001, .055)); put(n, s, .3, t => rnd() * env(t, .001, .07)); }); return add([o, 1], [filt(filt(n, 'hp', 1300), 'eq', 3500, .8, 5), .55]); },
    clap: () => { const o = blank(); each([4, 12], s => { for (const d of [0, .011, .022]) put(o, s + d / AN_STEP, .02, t => rnd() * Math.exp(-t / .004)); put(o, s + .03 / AN_STEP, .22, t => rnd() * .8 * Math.exp(-t / .05)); }); return filt(filt(o, 'bp', 1250, 1.1), 'hp', 500); },
    toms: () => { const o = blank(); [[28, 170], [30, 135], [56, 185], [58, 150], [60, 118], [62, 88]].forEach(([s, f]) => put(o, s, .5, t => Math.sin(TAU * (f * t + f * .25 * .03 * (1 - Math.exp(-t / .03)))) * env(t, .001, .16) + rnd() * .16 * Math.exp(-t / .006))); return o; },
    hats: () => { const o = blank(); each([0, 2, 4, 6, 8, 10, 12, 14, 15], s => put(o, s, s % 16 === 14 ? .22 : .07, t => rnd() * Math.exp(-t / (s % 16 === 14 ? .07 : .018)) * (s % 4 ? .7 : 1))); return filt(filt(o, 'hp', 6500), 'eq', 9500, 1, 5); },
    cym: () => { const o = blank(); put(o, 0, 3.2, t => rnd() * env(t, .002, .9)); each([2, 6, 10, 14], s => put(o, s, .5, t => (rnd() * .3 + .1 * Math.sin(TAU * 3170 * t) + .08 * Math.sin(TAU * 4730 * t)) * env(t, .001, .13))); return filt(filt(o, 'hp', 2800), 'eq', 9000, .7, 5); },
    perc: () => { const o = blank(), n = blank(); each([3, 6, 11, 14], (s, b) => put(o, s, .3, t => Math.sin(TAU * ((s % 4 === 2 ? 285 : 214) * t + 1.2 * (1 - Math.exp(-t / .01)))) * env(t, .001, .07) + rnd() * .25 * Math.exp(-t / .003))); each([1, 3, 5, 7, 9, 11, 13, 15], s => put(n, s, .08, t => rnd() * Math.sin(Math.PI * Math.min(1, t / .06)))); return add([o, 1], [filt(filt(n, 'hp', 5000), 'lp', 12000), .22]); },
    bassg: () => { const o = blank(); each([0, 3, 6, 8, 11, 14], (s, b) => pluck(o, s, anFreq(ROOT[b] + (s % 16 === 11 ? 12 : 0)), .5, .35, 1)); return add([filt(o, 'lp', 900), 1.3], [filt(o, 'bp', 1800, .8), .25]); },
    synb: () => { const o = blank(); each([0, 2, 4, 6, 8, 10, 12, 14], (s, b) => { const f = anFreq(ROOT[b]), tb = sawTable(f, 0, 5000), su = sawTable(f, 14, 300); put(o, s, .26, t => { const m = Math.exp(-t / .06); return (tb(f * t) * m * .5 + su(f * t)) * Math.min(1, t / .004) * Math.min(1, (.26 - t) / .03); }); }); return filt(o, 'lp', 2200); },
    808: () => { const o = blank(); each([0, 10], (s, b) => { const f = anFreq(ROOT[b] - (ROOT[b] > 33 ? 12 : 0)); put(o, s, .95, t => Math.tanh(1.7 * Math.sin(TAU * (f * t + f * .5 * .02 * (1 - Math.exp(-t / .02))))) * env(t, .002, .5) * Math.min(1, (.95 - t) / .05)); }); return o; },
    agtr: () => { const o = blank(); each([0, 3, 6, 8, 11, 14], (s, b) => [...AN_CHORDS[b], AN_CHORDS[b][0] + 12].forEach((n, k) => pluck(o, s + k * .06, anFreq(n), .7, .8, .5))); return filt(filt(o, 'hp', 110), 'eq', 3500, .8, 4); },
    egtr: () => { const o = blank(); each([0, 6, 8, 14], (s, b) => [AN_CHORDS[b][0] - 12, AN_CHORDS[b][0] - 5, AN_CHORDS[b][0]].forEach(n => pluck(o, s, anFreq(n), .85, .6, .6))); return filt(filt(filt(drive(filt(o, 'hp', 160), 9), 'hp', 110), 'lp', 4200, .9), 'eq', 1900, .9, 3); },
    piano: () => { const o = blank(); each([0, 6, 10], (s, b) => [AN_CHORDS[b][0] - 12, ...AN_CHORDS[b]].forEach(n => { const f = anFreq(n); for (let k = 1; k < 12 && f * k < 9000; k++) { ring(o, s, .95, f * k * Math.sqrt(1 + .0004 * k * k), k ** -1.35, .9 / (1 + k * .35)); } put(o, s, .03, t => rnd() * .1 * Math.exp(-t / .006)); })); return o; },
    organ: () => { const o = blank(), tb = table([.7, 1, .5, .8, 0, .3, 0, .4, 0, .12, 0, .1]); AN_CHORDS.forEach((c, b) => held(b * 16, 15.6, c.map(n => n - 12), f => t => tb(f * t + .012 * Math.sin(TAU * 6.3 * t)), .008, .04)(o)); return o; },
    lead: () => { const o = blank(); MELODY.forEach(([s, l, n]) => held(s, l * .9, [n], f => { const tb = sawTable(f), p = vib(f, .003); return t => { const x = p(t); return tb(x) + tb(x * 1.006) + tb(x * .994); }; }, .005, .06)(o)); return filt(filt(o, 'lp', 5200, 1.4), 'hp', 200); },
    pads: () => { const o = blank(); AN_CHORDS.forEach((c, b) => held(b * 16, 15, c, f => { const tb = sawTable(f, 0, 9000); return t => tb(f * 1.004 * t) + tb(f * .996 * t + .3) + tb(f * .5 * t); }, .5, .5)(o)); return add([filt(filt(o, 'lp', 1100), 'hp', 150), 1], [filt(o, 'hp', 4000), .5]); },
    space: () => { const o = blank(); each([4, 12], s => put(o, s, 1.9, t => rnd() * env(t, .03, .45))); MELODY.forEach(([s, , n]) => { const f = anFreq(n); put(o, s, 1.4, t => (Math.sin(TAU * f * t) + .5 * Math.sin(TAU * 2 * f * t)) * .5 * env(t, .09, .4)); }); return filt(filt(o, 'hp', 420), 'lp', 7000); },
    mvox: () => voice(-19, 1, [0]), fvox: () => voice(-7, 1.17, [0]), bvox: () => filt(filt(voice(-7, 1.15, [-5, 4]), 'hp', 300), 'eq', 3500, .7, -5),
    vln: () => strings(24, 190, 11000, 0, 3), vla: () => strings(2, 70, 5000, 3, 3),
    dbass: () => { const o = blank(); each([0, 8], (s, b) => { const f = anFreq(ROOT[b]), tb = sawTable(f, 4, 3000), p = vib(f, .003, 4.5); put(o, s, 1.24, t => tb(p(t)) * Math.min(1, t / .09) * Math.min(1, (1.24 - t) / .15)); }); return o; },
    wood: () => { const o = blank(), tb = table([1, .08, .6, .12, .34, .1, .2, .07, .1, .04, .05]); MELODY.forEach(([s, l, n], k) => held(s, l * .92, [n - (k % 3 ? 0 : 12)], f => { const p = vib(f, .004); return t => tb(p(t)); }, .05, .08)(o)); each([0, 8], (s, b) => held(s, 6.5, [AN_CHORDS[b][0] - 12], f => { const p = vib(f, .003); return t => tb(p(t)) * .7; }, .06, .1)(o)); return add([o, 1], [filt(o.map(v => v * rnd()), 'hp', 2500), .05]); },
    brass: () => { const o = blank(), hi = blank(); each([0, 6, 8], (s, b) => [AN_CHORDS[b][0] - 12, ...AN_CHORDS[b].slice(1)].forEach(n => { const f = anFreq(n), a = sawTable(f, 4), c = sawTable(f, 0), len = s % 16 === 6 ? .28 : .85; put(o, s, len, t => a(f * t) * Math.min(1, t / .04) * Math.min(1, (len - t) / .06)); put(hi, s, len, t => c(f * t) * Math.min(1, t / .07) ** 2 * Math.min(1, (len - t) / .09)); })); return add([filt(o, 'lp', 2500), 1], [filt(filt(hi, 'eq', 1300, 1, 5), 'lp', 7000), .5]); },
    timp: () => { const o = blank(); [[0, 45], [24, 45], [32, 48], [56, 43], [58, 43], [60, 43], [62, 43]].forEach(([s, n]) => { const f = anFreq(n); put(o, s, 1.3, t => [1, .6, .4, .22].reduce((v, a, k) => v + a * Math.sin(TAU * f * [1, 1.5, 1.98, 2.44][k] * t) * Math.exp(-t * (2.4 + k * 2)), 0) * Math.min(1, t / .002) * Math.min(1, (1.3 - t) / .1) + rnd() * .1 * Math.exp(-t / .008)); }); return o; },
    harp: () => { const o = blank(); each([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11], (s, b) => { const k = s % 16, up = k < 6 ? k : 11 - k; pluck(o, s, anFreq(AN_CHORDS[b][up % 3] - 12 + 12 * Math.floor(up / 3)), 1.3, .45, .8); }); return o; },
  };
  /** Brings the sound close to its example curve, octave by octave, so that what is drawn is what is heard. */
  function match(x, curve) {
    const want = anSpline(curve), mid = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 14000];
    for (let round = 0; round < 2; round++) {
      const got = mid.map(f => { const y = filt(x, 'bp', f, 1.41); let e = 0; for (let i = 0; i < N; i += 3) e += y[i] * y[i]; return 10 * Math.log10(e + 1e-12); }), top = Math.max(...got);
      const off = mid.map((f, i) => want(f) - got[i]), use = mid.map((f, i) => want(f) > -34 && got[i] > top - 62), base = off.filter((_, i) => use[i]).sort((a, b) => a - b), m = base[base.length >> 1];
      mid.forEach((f, i) => { const g = use[i] ? Math.max(-12, Math.min(15, off[i] - m)) * .75 : 0; if (Math.abs(g) > 1) x = filt(x, 'eq', f, 1.2, g); });
    }
    return x;
  }
  /** One loop, as loud as its example curve says it stands in a mix. */
  return function (id) {
    seed = 12345 + id.length * 7919 + id.charCodeAt(0) * 104729;
    const x = match(make[id](), anInst(id).curve);
    let mean = 0, e = 0, p = 0;
    for (const v of x) mean += v; mean /= N;
    for (let i = 0; i < N; i++) { x[i] -= mean; e += x[i] * x[i]; }
    const g = Math.sqrt(anPower(anInst(id).curve)) * .13 / Math.sqrt(e / N || 1);
    for (let i = 0; i < N; i++) { x[i] *= g; p = Math.max(p, Math.abs(x[i])); }
    if (p > .8) for (let i = 0; i < N; i++) x[i] = Math.tanh(x[i] / .8) * .8;
    return x;
  };
})();

/** Smooth line through [Hz, dB] points without overshoot (Fritsch–Carlson), over octaves. Beyond the ends it falls on. */
function anSpline(points) {
  const x = points.map(p => Math.log2(p[0])), y = points.map(p => p[1]), n = x.length, d = [], m = [];
  for (let i = 0; i < n - 1; i++) d.push((y[i + 1] - y[i]) / (x[i + 1] - x[i]));
  m[0] = d[0]; m[n - 1] = d[n - 2];
  for (let i = 1; i < n - 1; i++) m[i] = d[i - 1] * d[i] <= 0 ? 0 : 2 * d[i - 1] * d[i] / (d[i - 1] + d[i]);
  return f => {
    const v = Math.log2(f);
    if (v <= x[0]) return y[0] - (x[0] - v) * Math.max(24, d[0]);
    if (v >= x[n - 1]) return y[n - 1] - (v - x[n - 1]) * Math.max(24, -d[n - 2]);
    let i = 0; while (v > x[i + 1]) i++;
    const h = x[i + 1] - x[i], t = (v - x[i]) / h, u = 1 - t;
    return y[i] * (1 + 2 * t) * u * u + m[i] * h * t * u * u + y[i + 1] * t * t * (3 - 2 * t) - m[i + 1] * h * t * t * u;
  };
}
/** Power of a curve given against pink noise: every octave counts the same. */
function anPower(curve) { const c = anSpline(curve); let p = 0; for (let k = 0; k < 60; k++) p += 10 ** (c(20 * 2 ** ((k + .5) / 6)) / 10) / 6; return p; }
/** Gain of the EQ band at a frequency, in dB – the same bell the browser's filter uses. */
function anBell(f, eq, rate = 44100) {
  if (!eq.gain) return 0;
  const w0 = 2 * Math.PI * eq.hz / rate, w = 2 * Math.PI * f / rate, A = 10 ** (eq.gain / 40), al = Math.sin(w0) / (2 * eq.q), c = Math.cos(w0);
  const mag = (b0, b1, b2) => { const s = Math.sin(w / 2) ** 2; return (b0 + b1 + b2) ** 2 - 4 * (b0 * b1 + 4 * b0 * b2 + b1 * b2) * s + 16 * b0 * b2 * s * s; };
  return 10 * Math.log10(mag(1 + al * A, -2 * c, 1 - al * A) / mag(1 + al / A, -2 * c, 1 - al / A));
}

/** The player: chosen instruments, noise or a file → one EQ band → volume → loudspeaker. */
const AnPlay = {
  ctx: null, on: false, src: [], want: [], busy: new Set(), failed: new Set(), changed: null, buffers: {}, file: null, vol: .5, what: '',
  wake() {
    if (this.ctx) return;
    const c = this.ctx = new (window.AudioContext || window.webkitAudioContext)();
    this.bus = c.createGain(); this.eq = c.createBiquadFilter(); this.eq.type = 'peaking'; this.eq.gain.value = 0;
    this.hp = c.createBiquadFilter(); this.hp.type = 'highpass'; this.hp.frequency.value = 10; this.lp = c.createBiquadFilter(); this.lp.type = 'lowpass'; this.lp.frequency.value = 20000;
    this.level = c.createGain(); this.safe = c.createDynamicsCompressor(); this.safe.threshold.value = -3; this.safe.knee.value = 0; this.safe.ratio.value = 20; this.safe.attack.value = .001; this.safe.release.value = .08;
    this.out = c.createGain(); this.out.gain.value = 0; this.meter = c.createAnalyser(); this.meter.fftSize = 8192; this.meter.smoothingTimeConstant = .82; this.meter.minDecibels = -120;
    [this.bus, this.eq, this.hp, this.lp, this.level, this.meter].reduce((a, b) => (a.connect(b), b));
    this.level.connect(this.safe); this.safe.connect(this.out); this.out.connect(c.destination);
  },
  buffer(id) {
    if (this.buffers[id]) return this.buffers[id];
    const c = this.ctx;
    if (id === 'pink' || id === 'white') {
      const n = AN_RATE * 6, b = c.createBuffer(2, n, AN_RATE);
      for (let ch = 0; ch < 2; ch++) { const d = b.getChannelData(ch); let a = [0, 0, 0, 0, 0, 0], last = 0; for (let i = -20000; i < n; i++) { const w = Math.random() * 2 - 1; let v = w * .11;
        if (id === 'pink') { a[0] = .99886 * a[0] + w * .0555179; a[1] = .99332 * a[1] + w * .0750759; a[2] = .969 * a[2] + w * .153852; a[3] = .8665 * a[3] + w * .3104856; a[4] = .55 * a[4] + w * .5329522; a[5] = -.7616 * a[5] - w * .016898; v = (a[0] + a[1] + a[2] + a[3] + a[4] + a[5] + last + w * .5362) * .055; last = w * .115926; }
        if (i >= 0) d[i] = v; } }
      return this.buffers[id] = b;
    }
    this.order(id);
    return null;
  },
  /** Instruments are calculated in the background, once each; they join in when they are ready. */
  order(id) {
    if (this.busy.has(id)) return;
    this.busy.add(id);
    if (AN_REAL.has(id) && !this.failed.has(id)) { this.record(id); return; }
    if (!this.worker) {
      this.worker = new Worker('analysis-worker.js');
      this.worker.onmessage = ({ data }) => {
        this.busy.delete(data.id);
        if (data.x) { const b = this.ctx.createBuffer(1, AN_LEN, AN_RATE); b.copyToChannel(data.x, 0); this.buffers[data.id] = b; }
        if (this.on && this.want.includes(data.id) && data.x) this.play(this.want);
        this.changed?.();
      };
      this.worker.onerror = () => { this.busy.clear(); this.worker = null; this.changed?.(); };
    }
    this.worker.postMessage(id);
  },
  /** A recording. The file starts with a click, because decoders add a different bit of silence each; the loop lies at a fixed distance behind it. */
  async record(id) {
    try {
      const r = await fetch(`sounds/${id}.m4a`);
      if (!r.ok) throw new Error('missing');
      const x = (await this.ctx.decodeAudioData(await r.arrayBuffer())), k = x.sampleRate / AN_RATE, d = x.getChannelData(0), n = Math.round(AN_LEN * k);
      let c = 0;
      for (let i = 0; i < 6000 * k; i++) if (Math.abs(d[i]) > Math.abs(d[c])) c = i;
      const from = c + Math.round(11288 * k);
      if (Math.abs(d[c]) < .3 || from + n > d.length) throw new Error('cut off');
      const b = this.ctx.createBuffer(1, n, x.sampleRate);
      b.copyToChannel(d.subarray(from, from + n), 0);
      this.buffers[id] = b; this.busy.delete(id);
      if (this.on && this.want.includes(id)) this.play(this.want);
      this.changed?.();
    } catch { this.busy.delete(id); this.failed.add(id); this.order(id); }
  },
  /** ids: instruments, 'pink', 'white' or 'file'. Running parts keep their place in the bar. */
  async play(ids) {
    this.want = ids; this.wake();
    if (this.ctx.state !== 'running') await this.ctx.resume();
    const c = this.ctx, t = c.currentTime;
    if (!this.on) { this.start = t + .06; this.on = true; }
    for (const s of this.src.filter(s => !ids.includes(s.id))) this.end(s);
    this.src = this.src.filter(s => ids.includes(s.id));
    ids.forEach((id, i) => {
      if (this.src.some(s => s.id === id) || (id === 'file' && !this.file)) return;
      const b = id === 'file' ? this.file.buffer : this.buffer(id);
      if (!b) return;
      const n = c.createBufferSource(), g = c.createGain(), p = c.createStereoPanner();
      n.buffer = b; n.loop = true;
      const seat = { hats: .25, agtr: -.45, egtr: .4, piano: -.25, organ: .3, perc: .4, cym: -.2, vln: -.45, vla: .3, wood: -.15, brass: .3, harp: -.5, bvox: .25, clap: -.1, toms: .15 };
      p.pan.value = seat[id] || 0;
      n.connect(g); g.connect(p); p.connect(this.bus);
      const now = Math.max(c.currentTime + .03, this.start), into = id === 'file' ? (this.file.from || 0) : (now - this.start) % b.duration;
      g.gain.setValueAtTime(0, now); g.gain.linearRampToValueAtTime(id === 'file' ? this.file.gain : 1, now + .03);
      n.start(now, into);
      this.src.push({ id, n, g });
    });
    this.ramp(this.out.gain, this.vol ** 2 * 1.6);
  },
  end(s) { const t = this.ctx.currentTime; try { s.g.gain.cancelScheduledValues(t); s.g.gain.setTargetAtTime(0, t, .012); s.n.stop(t + .1); } catch { /* already over */ } },
  stop() { if (!this.ctx || !this.on) return; this.on = false; this.src.forEach(s => this.end(s)); this.src = []; setTimeout(() => { if (!this.on) this.ctx.suspend(); }, 250); },
  ramp(p, v, d = .02) { const t = this.ctx.currentTime; p.cancelScheduledValues(t); p.setTargetAtTime(v, t, d); },
  volume(v) { this.vol = v; if (this.ctx && this.on) this.ramp(this.out.gain, v ** 2 * 1.6); },
  /** eq: { hz, gain, q }, only: [from, to] plays just that part, match: how much to turn the result down (dB), so louder does not win. */
  shape(eq, only, match = 0) {
    if (!this.ctx) return;
    this.ramp(this.eq.frequency, eq.hz); this.ramp(this.eq.gain, eq.gain); this.ramp(this.eq.Q, eq.q);
    this.ramp(this.hp.frequency, only ? Math.max(10, only[0]) : 10); this.ramp(this.lp.frequency, only ? Math.min(20000, only[1]) : 20000);
    this.ramp(this.level.gain, 10 ** (-match / 20));
  },
  async open(file) {
    this.wake();
    const b = await this.ctx.decodeAudioData(await file.arrayBuffer());
    let e = 0, n = 0;
    const d = b.getChannelData(0); for (let i = 0; i < d.length; i += 7) { e += d[i] * d[i]; n++; }
    this.src.filter(s => s.id === 'file').forEach(s => this.end(s)); this.src = this.src.filter(s => s.id !== 'file');
    this.file = { name: file.name.replace(/\.[^.]+$/, ''), buffer: b, from: 0, gain: Math.min(4, .13 / Math.max(.005, Math.sqrt(e / Math.max(1, n)))) };
    return this.file;
  },
};
if (typeof module !== 'undefined') module.exports = { AN_REAL, AnSynth, anSpline, anPower, anBell, AN_RATE, AN_LEN };
