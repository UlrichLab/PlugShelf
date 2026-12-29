'use strict';
/* PlugShelf – a measured sound laid over Freq Charts, everything else stays as it is: how it is now, and what a suggested EQ would make of it.
   Sent by a program next to PlugShelf (POST /api/freq): { name, now: 120 levels, moves: [{ kind, hz, gain, q }], lo, hi, note }. */

/** What one EQ band does at `f`, in dB. */
function adviceGain(f, m) {
  const r = (f / m.hz) ** 2, cut = x => 10 * Math.log10(x ** (m.steep || 2) / (1 + x ** (m.steep || 2)));
  if (m.kind === 'highshelf') return m.gain * r / (1 + r);
  if (m.kind === 'lowshelf') return m.gain / (1 + r);
  if (m.kind === 'lowcut') return Math.max(-60, cut(r));
  if (m.kind === 'highcut') return Math.max(-60, cut(1 / r));
  return anBell(f, { hz: m.hz, gain: m.gain, q: m.q || .7 });
}
function freqAdvice(o) {
  if (!Array.isArray(o?.now) || o.now.length !== 120) return;
  const moves = (o.moves || []).filter(m => m.hz >= 20 && m.hz <= 20000), what = anInst(o.what) ? o.what : 'mix';
  // laid over the usual balance by its middle, as in Song Analysis
  const c = songCurve(o.now.map(x => (Number.isFinite(x) ? x : -160)), songTarget(what)), lift = Math.min(0, 11 - Math.max(...AN_FS.map(f => songAt(c, f)))), now = f => songAt(c, f) + lift;      // what would stand out of the picture moves down as a whole
  if (AN.quiz) anQuizEnd();
  AN.advice = { name: String(o.name || 'This sound'), note: String(o.note || ''), moves, now, lift, then: f => now(f) + moves.reduce((s, m) => s + adviceGain(f, m), 0), lo: +o.lo || 0, hi: +o.hi || 0 };
  // the range it is about is marked once, after that every click counts as always
  const big = moves.filter(m => m.gain).sort((x, y) => Math.abs(y.gain) - Math.abs(x.gain))[0], far = z => Math.abs(Math.log2(z.ex / (big?.hz || 1)));
  if (big) AN.zone = AN_ZONES.reduce((x, y) => (far(y) < far(x) ? y : x)).id;
  // there is no room for it over Live's browser: it waits in the window
  if (docked()) toast('The suggestion is in Freq Charts, in the normal window', ''); else show('freq');
}
/** Where the bands of the suggestion work: at least half of their gain, and only where there is something to hear. */
function adviceRanges(a) {
  if (a.lo && a.hi) return [[a.lo, a.hi]];
  return a.moves.filter(m => m.gain && !/cut$/.test(m.kind)).map(m => { const l = AN_FS.filter(f => Math.abs(adviceGain(f, m)) >= Math.abs(m.gain) / 2 && a.now(f) > -34); return l.length > 1 ? [l[0], Math.min(20000, l.at(-1))] : null; }).filter(Boolean);
}
function adviceCurves(s, a) {
  const base = s.m.t + s.ph, now = anPath(s, a.now), then = anPath(s, a.then), back = then.slice(1).split('L').reverse().join('L');
  let o = '<g class="advice">';
  for (const r of adviceRanges(a)) o += `<rect x="${s.x(r[0]).toFixed(1)}" y="${s.m.t}" width="${(s.x(r[1]) - s.x(r[0])).toFixed(1)}" height="${s.ph}" class="zfill"/>`;
  o += `<path d="${now}L${s.m.l + s.pw} ${base}L${s.m.l} ${base}Z" class="advfill"/>`;
  if (a.moves.length) o += `<path d="${now}L${back}Z" class="advdiff"/><path d="${then}" class="advthen"/>`;
  o += `<path d="${now}" class="advnow"/>`;
  for (const m of a.moves) o += `<circle cx="${s.x(m.hz).toFixed(1)}" cy="${s.y(a.then(m.hz), m.hz).toFixed(1)}" r="5" class="advdot"/>`;
  return o + '</g>';
}
const adviceMove = m => ({ highshelf: 'High shelf', lowshelf: 'Low shelf', lowcut: 'Low cut', highcut: 'High cut' }[m.kind] || 'EQ') + ` at ${anHz(m.hz)}` + (/cut$/.test(m.kind) ? '' : `, ${anDb(m.gain)}`);
function adviceNote(a) {
  let el = $('#anAdvice');
  if (!a) { el?.remove(); return; }
  if (!el) { el = document.createElement('div'); el.id = 'anAdvice'; $('#anChart').before(el); el.addEventListener('click', e => { if (e.target.closest('button')) { AN.advice = null; renderFreq(); } }); }
  el.innerHTML = `<div><b>${esc(a.name)}</b><span><i class="now"></i>measured${a.lift < -1 ? `, drawn ${Math.round(-a.lift)} dB lower to fit` : ''}</span>${a.moves.length ? `<span><i class="then"></i>with the suggestion: ${a.moves.map(m => esc(adviceMove(m))).join(' · ')}</span>` : ''}${a.note ? `<p>${esc(a.note)}</p>` : ''}</div><button class="btn sm">Hide suggestion</button>`;
}
