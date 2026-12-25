'use strict';
/* PlugShelf – the moving pictures of the song analysis: the spectrum in bands (loudness dark green, peaks light green) and, beside it, the
   stage: every sound at its place between left and right, high sounds up, low sounds down, the last seconds running away to the back.
   While it plays the data comes 24 times a second; afterwards the timeline shows any second of the song again. */

const LV = { queue: [], n: 0, run: -1, on: false, cur: null, avg: null, hold: null, holdAt: null, slow: null, past: [], at: null, pin: null, m: -70, p: -120, ref: -20, waterfall: false };
const LV_B = 60, LV_S = 30, LV_P = 13, LV_DEPTH = 8, lvHz = (b, per = 6) => 20 * 2 ** ((b + .5) / per);      // the spectrum: 6 bands per octave, the stage: 3
/** How BS.1770 weighs a frequency: less below 60 Hz, up to 4 dB more above 2 kHz. */
const lvWeigh = (n, per) => Array.from({ length: n }, (_, b) => { const f = lvHz(b, per); return 10 ** ((20 * Math.log10(f * f / (f * f + 38.1 * 38.1)) + 4 / (1 + (1650 / f) ** 2.6) - .69) / 10); });
const LV_K = lvWeigh(LV_B, 6), LV_KS = lvWeigh(LV_S, 3);
/** The text of the server back into powers, row by row from the lowest band. */
const lvField = s => { const o = new Float32Array(LV_B * LV_P); for (let i = 0; i < o.length; i++) { const v = s.charCodeAt(i) - 48; o[i] = v > 0 ? 10 ** ((v - 72) / 10) : 0; } return o; };
const lvBands = f => Array.from({ length: LV_B }, (_, b) => { let p = 0; for (let i = 0; i < LV_P; i++) p += f[b * LV_P + i]; return p * LV_K[b]; });
/** Two bands of the spectrum are one of the stage. */
const lvFold = f => { const o = new Float32Array(LV_S * LV_P); for (let i = 0; i < f.length; i++) o[Math.floor(i / LV_P / 2) * LV_P + i % LV_P] += f[i]; return o; };
const lvTop = b => { let t = 0; for (let i = 0; i < b.length; i += 2) t = Math.max(t, b[i] + b[i + 1]); return lvDb(t); };
const lvDb = p => (p > 0 ? 10 * Math.log10(p) : -90);

/* ---------- time ---------- */

async function lvPoll() {
  if (lvPoll.on) return;
  lvPoll.on = true;
  while (SONG.st.state === 'running' && S.view === 'analysis') {
    try {
      const r = await api.get(`/api/listen/now?after=${LV.n}&run=${LV.run}`);
      if (r.run !== LV.run) { lvReset(); LV.run = r.run; }
      if (r.state !== 'running') break;
      for (const f of r.frames || []) if (f.n > LV.n) { LV.n = f.n; LV.queue.push(f); }
      if (LV.queue.length > 30) LV.queue.splice(0, LV.queue.length - 8);          // the page was away
    } catch { break; }
    lvLoop();
    await new Promise(r => setTimeout(r, 80));
  }
  lvPoll.on = false;
}
function lvReset() { Object.assign(LV, { queue: [], n: 0, cur: null, avg: null, hold: null, holdAt: null, show: null, c: null, sh: null, slow: null, past: [], at: null, pin: null, m: -70, p: -120, ref: -20, clock: null }); }
function lvLoop() {
  if (LV.on) return;
  LV.on = true;
  let last = performance.now();
  const step = now => {
    if (S.view !== 'analysis' || SONG.st.state !== 'running') { LV.on = false; lvDraw(); return; }
    const dt = Math.min(.1, (now - last) / 1000); last = now;
    // frames are shown at the pace they were made, a little faster when some have piled up
    LV.clock = LV.clock === null || LV.clock === undefined ? (LV.queue[0]?.t ?? null) : LV.clock + dt * (LV.queue.length > 8 ? 1.4 : 1);
    if (LV.queue[0] && LV.queue[0].t - LV.clock > 1) LV.clock = LV.queue[0].t;
    while (LV.queue.length && LV.queue[0].t <= LV.clock) lvTake(LV.queue.shift());
    lvDraw(dt); requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}
function lvTake(f) {
  const raw = lvField(f.f), b = lvBands(raw), x = LV.cur = lvFold(raw); LV.c = f.c;
  LV.m = f.m; LV.p = Math.max(f.p, LV.p - .6);
  // loudness over about 400 ms, peaks that hang for a moment and then fall
  LV.avg ||= b.slice(); LV.hold ||= b.map(lvDb); LV.holdAt ||= b.map(() => 0); LV.slow ||= x.slice(); LV.show ||= x.slice();
  for (let i = 0; i < LV_B; i++) { LV.avg[i] += (b[i] - LV.avg[i]) * .16; const v = lvDb(b[i]) + 3; if (v >= LV.hold[i]) { LV.hold[i] = v; LV.holdAt[i] = 0; } else if (++LV.holdAt[i] > 14) LV.hold[i] -= .7; }
  for (let i = 0; i < x.length; i++) { LV.slow[i] += (x[i] - LV.slow[i]) * .05; LV.show[i] += (x[i] - LV.show[i]) * (x[i] > LV.show[i] ? .75 : .22); }
  const top = lvTop(b); LV.ref += (top - LV.ref) * (top > LV.ref ? .3 : .01);
  if (f.n % 6 === 0) { LV.past.unshift({ t: f.t, bands: LV.avg.slice(), e: lvElements(LV.show, LV.slow, LV.ref), row: lvRow(LV.show, LV.ref) }); if (LV.past.length > LV_DEPTH * 4 + 1) LV.past.pop(); }
}
/** A second of the finished song; without one the whole song. */
function lvAt(sec) {
  const d = SONG.d, l = d?.fields;
  if (!d?.done) return;
  const s = sec === null ? null : Math.floor(sec);
  if (!l?.length || (s !== null && !l[s])) {
    // The FFT needs a full window. The timeline can have one more second than the stage.
    const pin = LV.pin;
    lvReset();
    LV.at = s;
    LV.pin = pin;
    LV.m = s === null ? d.integrated : d.shorts[s];
    LV.p = s === null ? d.truePeak : d.peaks[s];
    LV.c = s === null ? d.correlation : d.correlations?.[s];
    lvDraw();
    return;
  }
  if (LV.fields !== l) { LV.fields = l; const raw = l.map(lvField), b = raw.map(lvBands); LV.sec = raw.map(lvFold); LV.mean = b[0].map((_, i) => b.reduce((a, x) => a + x[i], 0) / b.length); LV.most = b[0].map((_, i) => Math.max(...b.map(x => lvDb(x[i])))); LV.bands = b; LV.all = LV.sec[0].map((_, i) => LV.sec.reduce((a, x) => a + x[i], 0) / l.length); LV.top = Math.max(...b.map(lvTop)); }
  const show = s ?? d.shorts.reduce((a, v, i) => (i < l.length && v > d.shorts[a] ? i : a), 0);
  LV.at = s; LV.avg = s === null ? LV.mean : LV.bands[s]; LV.hold = s === null ? LV.most : LV.bands[s].map(lvDb); LV.m = s === null ? d.integrated : d.shorts[s]; LV.p = s === null ? d.truePeak : d.peaks[s]; LV.c = s === null ? d.correlation : d.correlations?.[s]; LV.ref = LV.top; LV.show = LV.sec[show];
  LV.past = []; for (let k = 0; k <= LV_DEPTH && show - k >= 0; k++) LV.past.push({ t: show - k, bands: LV.bands[show - k], e: lvElements(LV.sec[show - k], LV.all, LV.ref), row: lvRow(LV.sec[show - k], LV.ref) });
  LV.sh = show; lvDraw();
}

/* ---------- what stands where ---------- */

const LV_RANGE = 34, lvLevel = (p, ref) => Math.max(0, Math.min(1, 1 + (lvDb(p) - ref) / LV_RANGE));
const lvRow = (x, ref) => Array.from({ length: LV_P }, (_, p) => { let s = 0; for (let b = 0; b < LV_S; b++) s += x[b * LV_P + p] * LV_KS[b]; return lvLevel(s / 2, ref); });
/** Sounds next to each other: first the places between left and right that are loud on their own, then their ranges from low to high.
    `slow` is the sound of the last moments; it decides where the borders are, so that nothing jumps. */
function lvElements(x, slow, ref) {
  // a range can sit somewhere else than the one above it, so every third of the spectrum looks for its own places
  const out = [];
  for (const [lo, hi] of [[0, 7], [7, 14], [14, 21], [21, LV_S]]) {
    const e = new Array(LV_P).fill(0); let top = 0;
    for (let b = lo; b < hi; b++) for (let p = 0; p < LV_P; p++) e[p] += slow[b * LV_P + p] * LV_KS[b];
    top = Math.max(...e);
    if (top <= 0 || lvDb(top) < ref - LV_RANGE) continue;
    const peaks = e.map((v, p) => p).filter(p => e[p] > top * .06 && e[p] >= (e[p - 1] ?? 0) && e[p] > (e[p + 1] ?? 0)).sort((a, b) => e[b] - e[a]).slice(0, 3).sort((a, b) => a - b);
    peaks.forEach((c, k) => {
      const from = k ? Math.ceil((peaks[k - 1] + c) / 2 + .01) : 0, to = k < peaks.length - 1 ? Math.floor((c + peaks[k + 1]) / 2) : LV_P - 1, prof = []; let w = 0, at = 0, spread = 0, f = 0, g = 0;
      for (let b = lo; b < hi; b++) { let s = 0; for (let p = from; p <= to; p++) { const v = x[b * LV_P + p] * LV_KS[b]; s += v; w += v; at += v * p; spread += v * (p - c) ** 2; } const l = lvLevel(s, ref); prof.push(l); f += l * l * (b + .5); g += l * l; }
      const l = Math.max(...prof); if (l < .06) return;
      out.push({ x: w ? (at / w - 6) / 6 : (c - 6) / 6, lo, hi, prof, l, wide: w ? Math.sqrt(spread / w) / 6 : 0, b: g ? f / g : lo });
    });
  }
  return out;
}
const LV_COLOR = b => { const f = 20 * 2 ** (b / 3); return f < 90 ? [255, 90, 90] : f < 260 ? [255, 154, 60] : f < 900 ? [255, 214, 74] : f < 3500 ? [69, 224, 138] : f < 8500 ? [74, 208, 255] : [180, 139, 255]; };

/* ---------- drawing ---------- */

function lvCanvas(id, h) { const c = $(id); if (!c || !c.clientWidth) return null; const k = devicePixelRatio || 1, w = c.clientWidth; if (c.width !== Math.round(w * k) || c.height !== Math.round(h * k)) { c.width = Math.round(w * k); c.height = Math.round(h * k); c.style.height = h + 'px'; } const g = c.getContext('2d'); g.setTransform(k, 0, 0, k, 0, 0); g.clearRect(0, 0, w, h); g.font = '10px ui-monospace, Menlo, monospace'; return [g, w, h]; }
function lvDraw() {
  const box = $('#sgLive');
  if (!box || box.hidden) return;
  const h = Math.max(docked() ? 180 : 260, Math.min(360, box.clientWidth * .27));
  lvSpectrum(h);
  if (LV.waterfall) lvWaterfall(h);
  else lvStage(h);
  songNeedle(LV.c);
}
function lvSpectrum(h) {
  const c = lvCanvas('#lvSpec', h); if (!c) return;
  const [g, w] = c, L = 34, R = 122, top = 10, bot = h - 22, pw = w - L - R, y = v => top + (bot - top) * Math.max(0, Math.min(1, -v / 66)), x = f => L + pw * Math.log2(f / 20) / 10;
  g.lineWidth = 1; g.textAlign = 'right';
  for (let v = 0; v >= -66; v -= 6) { g.fillStyle = v % 12 ? 'rgba(255,255,255,.045)' : 'rgba(255,255,255,.12)'; g.fillRect(L, Math.round(y(v)), pw, 1); if (!(v % 12)) { g.fillStyle = '#b8b8b8'; g.fillText(v ? '−' + -v : '0', L - 6, y(v) + 3); } }
  g.textAlign = 'center';
  for (const f of [20, 30, 40, 50, 60, 70, 80, 90, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000, 20000]) { const big = /^[125]0*$/.test(f); g.fillStyle = big ? 'rgba(255,255,255,.12)' : 'rgba(255,255,255,.045)'; g.fillRect(Math.round(x(f)), top, 1, bot - top); if (big) { g.fillStyle = '#b8b8b8'; g.fillText(anShort(f), x(f), bot + 14); } }
  const bw = pw / LV_B, gap = bw > 9 ? 2.5 : 1.5;
  if (LV.avg) for (let b = 0; b < LV_B; b++) {
    const a = y(lvDb(LV.avg[b])), p = y(Math.max(LV.hold[b], lvDb(LV.avg[b]))), l = L + b * bw + gap / 2;
    g.fillStyle = 'rgba(125,255,176,.32)'; g.fillRect(l, p, bw - gap, Math.max(0, a - p));
    g.fillStyle = '#7dffb0'; if (p < bot - 1) g.fillRect(l, p, bw - gap, 2);
    g.fillStyle = '#17804a'; g.fillRect(l, a, bw - gap, bot - a);
  }
  // the balance of finished records, moved to the level of this song
  if (LV.avg && SONG.d) { const t = songTarget(SONG.d.what), l = LV.avg.map((v, b) => [lvDb(v), t(lvHz(b)) + lvDb(LV_K[b])]).filter(([v, k], b) => v > -60 && k > -18 && lvHz(b) > 60 && lvHz(b) < 10000), up = l.length ? l.reduce((a, [v, k]) => a + v - k, 0) / l.length : null;
    const ref = refNow(SONG.d.what);
    if (up !== null && ref) { g.fillStyle = g.strokeStyle = refColor(ref); g.beginPath(); g.moveTo(x(lvHz(0)), bot); for (let b = 0; b < LV_B; b++) { const f = lvHz(b); g.lineTo(x(f), y(t(f) + lvDb(LV_K[b]) + up)); } g.lineTo(x(lvHz(LV_B - 1)), bot); g.globalAlpha = .2; g.fill(); g.globalAlpha = 1; }
    if (up !== null) { g.strokeStyle = ref ? refColor(ref) : 'rgba(255,255,255,.55)'; g.setLineDash([5, 5]); g.beginPath(); for (let b = 0; b < LV_B; b++) { const f = lvHz(b); g.lineTo(x(f), y(t(f) + lvDb(LV_K[b]) + up)); } g.stroke(); g.setLineDash([]); } }
  const lit = { presence: [2000, 6000], low: [20, 120] }[SONG.focus];
  if (lit) { g.fillStyle = 'rgba(27,27,27,.72)'; g.fillRect(L, top, x(lit[0]) - L, bot - top); g.fillRect(x(lit[1]), top, L + pw - x(lit[1]), bot - top); g.strokeStyle = '#ffc583'; g.lineWidth = 1.5; g.strokeRect(x(lit[0]), top, x(lit[1]) - x(lit[0]), bot - top); g.lineWidth = 1; }
  // the two levels of the whole signal
  const mx = w - R + 34, col = (X, v, c1, name, over) => { g.fillStyle = '#111'; g.fillRect(X, top, 30, bot - top); g.fillStyle = over ? '#ff6b6b' : c1; g.fillRect(X, y(v), 30, bot - y(v)); g.textAlign = 'center'; g.fillStyle = '#b8b8b8'; g.fillText(name, X + 15, bot + 14); g.fillStyle = '#eceef1'; g.font = '700 11px ui-monospace, Menlo, monospace'; g.fillText(v <= -66 ? '–' : v.toFixed(1).replace('-', '−'), X + 15, Math.max(top + 10, y(v) - 5) + (y(v) < top + 14 ? 14 : 0)); g.font = '10px ui-monospace, Menlo, monospace'; };
  const dim = on => { g.globalAlpha = !SONG.focus || on ? 1 : .3; }, F = SONG.focus;
  dim(F === 'loudness' || F === 'now'); col(mx, LV.m ?? -70, '#17804a', 'LUFS'); dim(F === 'true'); col(mx + 44, LV.p ?? -120, '#7dffb0', 'TP', LV.p > goalPeak() + .05); g.globalAlpha = 1;
  // the lines of where the song is going
  const goal = songGoal(); g.textAlign = 'left';
  if (goal.lufs !== null) { g.fillStyle = '#6aa8ff'; g.fillRect(mx - 3, y(goal.lufs), 36, 2); g.textAlign = 'right'; g.fillText(String(goal.lufs).replace('-', '−'), mx - 5, y(goal.lufs) + 4); }
  if (isFinite(goalPeak())) { g.fillStyle = '#ff6b6b'; g.fillRect(mx + 41, y(goalPeak()), 36, 2); }
}
/** Same weighted band power as lvSpectrum. The front ridge is the selected second or the current live average. */
function lvWaterfall(h) {
  const canvas = lvCanvas('#lvStage', h);
  if (!canvas) return;
  const [g, w] = canvas, live = SONG.st.state === 'running';
  const front = h - 26, rise = h * .38, shift = w * .17;
  const left = 34, width = w - left - shift - 42, height = front - rise - 18;
  const x = (fraction, z) => left + width * fraction + z * shift;
  const y = (db, z) => front - z * rise - height * Math.max(0, Math.min(1, 1 + db / 66));
  const line = (x0, y0, x1, y1, color) => {
    g.strokeStyle = color;
    g.beginPath(); g.moveTo(x0, y0); g.lineTo(x1, y1); g.stroke();
  };
  const time = live ? LV.clock : LV.sh;
  const current = live ? LV.avg : LV.past[0]?.bands;
  g.fillStyle = '#bbc2cd';
  if (!current) {
    g.textAlign = 'center';
    g.fillText(live ? 'Waiting for spectrum…' : 'No complete spectrum for this second', w / 2, h / 2);
    return;
  }
  g.textAlign = 'right';
  g.fillText('dB', left - 6, y(0, 0) - 13);
  for (let db = 0; db >= -60; db -= 12) {
    g.fillText(String(db), left - 6, y(db, 0) + 3);
    line(left, y(db, 0), x(0, 1), y(db, 1), '#ffffff24');
    line(x(0, 1), y(db, 1), x(1, 1), y(db, 1), '#ffffff14');
  }
  g.textAlign = 'center';
  for (const f of [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]) {
    const u = Math.log2(f / 20) / 10;
    line(x(u, 0), front, x(u, 1), y(-66, 1), '#ffffff2b');
    g.fillText(anShort(f), x(u, 0), front + 15);
  }
  g.textAlign = 'left';
  for (let sec = 0; sec <= LV_DEPTH; sec += 2) {
    const z = sec / LV_DEPTH, floor = y(-66, z);
    line(x(0, z), floor, x(1, z), floor, '#ffffff33');
    g.fillText(sec ? '−' + sec + ' s' : live ? 'Now' : songTime(time), x(1, z) + 7, floor + 3);
  }
  const ridge = (bands, z) => {
    const path = new Path2D();
    bands.forEach((v, i) => path.lineTo(x((i + .5) / LV_B, z), y(lvDb(v), z)));
    const area = new Path2D(path);
    area.lineTo(x(1 - .5 / LV_B, z), y(-66, z));
    area.lineTo(x(.5 / LV_B, z), y(-66, z));
    const fill = g.createLinearGradient(0, y(0, z), 0, y(-66, z));
    fill.addColorStop(0, z ? '#377894aa' : '#52eaaab0');
    fill.addColorStop(1, '#10172035');
    g.globalAlpha = 1 - z * .55;
    g.fillStyle = fill; g.fill(area);
    g.strokeStyle = z ? '#79c8f2' : '#7dffb0';
    g.lineWidth = z ? 1 : 2;
    g.stroke(path);
  };
  for (let i = LV.past.length - 1; i >= 0; i--) {
    const row = LV.past[i], z = (time - row.t) / LV_DEPTH;
    if (z > 0 && z <= 1) ridge(row.bands, z);
  }
  ridge(current, 0);
  g.globalAlpha = 1; g.lineWidth = 1;
}
function lvStage(h) {
  const c = lvCanvas('#lvStage', h); if (!c) return;
  const [g, w] = c, cx = w / 2, half = Math.min(w * .42, h * 1.15), front = h - 30, horizon = h * .3, tall = front - 26, s = z => 1 / (1 + 1.7 * z), X = (x, z) => cx + x * half * s(z), Y = (v, z) => horizon + (front - horizon) * s(z) - v * tall * s(z);
  // the floor: left to right, and the seconds to the back
  g.lineWidth = 1;
  const row = LV.past, live = SONG.st.state === 'running', per = live ? .25 : 1, age = i => (live ? (row[0] ? (row[0].t - row[i].t) : i * per) : i * per) / LV_DEPTH;
  for (let i = row.length - 1; i >= 0; i--) { const z0 = Math.min(1, age(i)), z1 = Math.min(1, z0 + per / LV_DEPTH); if (z1 <= z0) continue;
    row[i].row.forEach((v, p) => { if (v < .05) return; const a = (p - 6.5) / 6.5, b = (p - 5.5) / 6.5; g.fillStyle = `rgba(255,174,84,${(v * v * .5 * (1 - z0 * .75)).toFixed(3)})`; g.beginPath(); g.moveTo(X(a, z0), Y(0, z0)); g.lineTo(X(b, z0), Y(0, z0)); g.lineTo(X(b, z1), Y(0, z1)); g.lineTo(X(a, z1), Y(0, z1)); g.fill(); }); }
  const line = (x0, z0, x1, z1, a) => { g.strokeStyle = `rgba(255,255,255,${a})`; g.beginPath(); g.moveTo(X(x0, z0), Y(0, z0)); g.lineTo(X(x1, z1), Y(0, z1)); g.stroke(); };
  for (const x of [-1, -.5, 0, .5, 1]) line(x, 0, x, 1, x ? .13 : .3);
  g.textAlign = 'left';
  for (let t = 0; t <= LV_DEPTH; t++) { const z = t / LV_DEPTH; line(-1, z, 1, z, t % 2 ? .06 : .13); if (t && t % 2 === 0) { g.fillStyle = `rgba(170,176,185,${1 - z * .4})`; g.fillText(`−${t} s`, X(1, z) + 6, Y(0, z) + 3); } }
  // height is pitch
  g.textAlign = 'right';
  for (const f of [50, 200, 1000, 5000, 15000]) { const v = Math.log2(f / 20) / 10; g.fillStyle = 'rgba(255,255,255,.06)'; g.fillRect(X(-1, 0), Y(v, 0), half * 2, 1); g.fillStyle = '#6f7680'; g.fillText(anShort(f), X(-1, 0) - 5, Y(v, 0) + 3); }
  // the sounds: what was before stands behind, what is now in front
  const now = live && LV.show && LV.slow ? lvElements(LV.show, LV.slow, LV.ref) : row[0]?.e || [], ghosts = [];
  for (let i = live ? 4 : 1; i < row.length; i += live ? 4 : 1) ghosts.push([row[i].e, Math.min(1, age(i))]);
  const low = SONG.focus === 'low', see = el => (low && el.lo > 0 ? .15 : 1);
  for (const [e, z] of ghosts.reverse()) if (z > 0) for (const el of e) lvShape(g, el, z, X, Y, half * s(z), (1 - z * .8) * .24 * el.l * see(el), false);
  [...now].sort((a, b) => a.l - b.l).forEach(el => lvShape(g, el, 0, X, Y, half, (.35 + .6 * el.l) * see(el), true));
  if (low || /stereo|corr/.test(SONG.focus)) { g.strokeStyle = '#ffc583'; g.lineWidth = 2; g.beginPath(); g.moveTo(cx, Y(0, 0)); g.lineTo(cx, Y(low ? .28 : 1, 0)); g.stroke(); if (!low) { g.beginPath(); g.moveTo(X(-1, 0), Y(0, 0)); g.lineTo(X(1, 0), Y(0, 0)); g.stroke(); } g.lineWidth = 1; }
  g.textAlign = 'center'; g.fillStyle = '#b8b8b8'; g.fillText('Left', X(-1, 0), h - 12); g.fillText('Middle', cx, h - 12); g.fillText('Right', X(1, 0), h - 12);
}
/** One sound: mirrored around its place, as wide as it is loud, running out into a point at both ends. */
function lvShape(g, el, z, X, Y, half, alpha, glow) {
  const [r, gr, b] = LV_COLOR(el.b), n = el.prof.length, cx = X(Math.max(-.94, Math.min(.94, el.x)), z), W = half * .3 * (1 + Math.min(.6, el.wide)), pts = [[el.lo - 1.4, 0]];
  el.prof.forEach((v, i) => pts.push([el.lo + i + .5, v ** 1.35 * W])); pts.push([el.lo + n + 1.8, 0]);
  const P = pts.map(([q, v]) => [v, Y(Math.max(0, Math.min(1, q / LV_S)), z)]), wide = Math.max(1, ...P.map(p => p[0]));
  const side = (sg, l) => { for (let i = 1; i < l.length; i++) { const [a, ya] = l[i - 1], [q, yb] = l[i], my = (ya + yb) / 2; g.bezierCurveTo(cx + sg * a, my, cx + sg * q, my, cx + sg * q, yb); } };
  g.beginPath(); g.moveTo(cx, P[0][1]); side(1, P); side(-1, [...P].reverse()); g.closePath();
  if (glow) { const f = g.createLinearGradient(cx - wide, 0, cx + wide, 0), c = a => `rgba(${r},${gr},${b},${a})`; f.addColorStop(0, c(alpha * .35)); f.addColorStop(.5, c(alpha)); f.addColorStop(1, c(alpha * .35)); g.fillStyle = f; } else g.fillStyle = `rgba(${r},${gr},${b},${alpha.toFixed(3)})`;
  g.fill();
}
