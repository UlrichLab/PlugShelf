'use strict';
/* PlugShelf – the Analysis tab: reference profiles. A finished measurement (a song, a video, a single track) is kept with its curve and its
   numbers; with one click it lies half transparent behind the next one, which is then compared with it. Only measurements are kept. */

const REF_COLORS = ['#4ad0ff', '#b48bff', '#ff8fc8', '#6aa8ff', '#5fe0c4', '#e0c15f'];
const refAll = () => (settings().songRefs ||= []);
const refFor = what => refAll().filter(r => r.what === what);
/** The reference in use, if it fits to what is measured. */
const refNow = (what = SONG.d?.what ?? SONG.what) => (SONG.ref ? refAll().find(r => r.id === SONG.ref && r.what === what) : null) || null;
const refColor = r => REF_COLORS[Math.max(0, refAll().indexOf(r)) % REF_COLORS.length];
/** Up to where a sound can be judged. Compressed sound (YouTube, MP3, AAC) loses its top: a video counts up to 14 kHz, everything else up to
    a cliff that no mix has, if there is one. */
function songTop(avg, kind) {
  if (kind === 'web') return 14000;
  const v = avg.map((d, i) => d + 3.01 * Math.log2(songHz(i) / 1000));
  for (let i = 107; i < 115; i++) if (v[i] - v[i + 3] > 14) return Math.max(10000, Math.min(14500, songHz(i) * .92));
  return Infinity;
}
const refTop = r => r.top || (r.top === 0 ? Infinity : songTop(r.curve));
/** Its balance against pink noise, at the height of the hit records. Above the place up to where it can be judged the style takes over. */
const refCurves = {}, refCurve = r => (refCurves[r.id + SONG.genre] ||= (() => {
  const base = songTarget(r.what, SONG.genre, true), c = songCurve(r.curve, base), top = refTop(r);
  return f => { const v = Math.max(songAt(c, f), base(f) - 14, -40), k = Math.max(0, Math.min(1, 1 + Math.log2(f / top) * 4)); return k ? v * (1 - k) + base(f) * k : v; };
})());
/** How far from the comparison is still normal, in dB; twice as much where the reference itself is only a guess. */
const songLoose = (d, f) => { const r = refNow(d.what); return r && f > refTop(r) * .84 ? 2 : 1; };
/** The name of what the song is held against. */
const songVs = d => refNow(d.what)?.name ?? (d.what === 'mix' ? AN_GENRES.find(g => g[0] === SONG.genre)[1] : 'Example: ' + anInst(d.what).name);
/** The same inside a sentence. */
const songVsText = d => { const r = refNow(d.what), id = SONG.genre; return r ? `“${r.name}”` : d.what !== 'mix' ? 'the example curve' : id === 'pink' ? 'pink noise' : id === 'all' ? 'the average of number-one hits' : `${AN_GENRES.find(g => g[0] === id)[1].replace(', Electronic', '')} records`; };

/** The row above the pictures: one button for each profile, and the one that saves. */
function refRow() {
  const el = $('#sgRefs'), d = SONG.d; if (!el || el.contains(document.activeElement) && document.activeElement.tagName === 'INPUT') return;
  const what = d?.what ?? SONG.what, l = refFor(what), can = d?.done && !songRun() && SONG.st.state !== 'error', saved = can && l.find(r => r.run === d.run && r.at === d.at), html = !l.length && !can ? '' : `<h3>References</h3><div>${l.map(r => `<span class="refc${SONG.ref === r.id ? ' on' : ''}" style="--c:${refColor(r)}"><button data-prof="${esc(r.id)}" aria-pressed="${SONG.ref === r.id}" title="${esc(`${SONG.ref === r.id ? 'Hide' : 'Show behind the song and compare with'} “${r.name}” · ${songNum(r.lufs)} LUFS · ${songNum(r.tp)} dBTP`)}"><em></em>${esc(r.name)}</button><button data-refdel="${esc(r.id)}" title="Delete this profile" aria-label="Delete ${esc(r.name)}">×</button></span>`).join('')}
    ${can ? (SONG.naming ? `<input class="field" id="refName" maxlength="80" aria-label="Name of the profile" value="${esc(d.label || 'Reference')}"><button class="btn sm pri" id="refKeep">Save</button><button class="btn sm" id="refNo">Cancel</button>` : saved ? '<span class="hint">Saved as reference</span>' : '<button class="btn sm" id="refSave">Save as reference profile</button>') : ''}</div>`;
  if (el.dataset.h !== html) { el.dataset.h = html; el.innerHTML = html; azSend(); }
  el.hidden = !html;
}
function refSave(name) {
  const d = SONG.d; if (!d?.done) return;
  d.at ||= Date.now(); SONG.naming = false; $('#refName')?.blur();
  const r = v => (typeof v === 'number' && isFinite(v) ? Math.round(v * 100) / 100 : null);
  refAll().push({ id: 'r' + d.at.toString(36), run: d.run, at: d.at, name: name.trim() || 'Reference', what: d.what, seconds: Math.round(d.seconds || d.shorts.length), top: isFinite(songTop(d.average, d.kind)) ? Math.round(songTop(d.average, d.kind)) : 0, kind: d.kind, dyn: d.high?.map((v, i) => Math.round(v - d.low[i])), key: d.key ? songKey(d.key) : null, bpm: d.tempo?.bpm ?? null, curve: d.average.map(v => Math.round(Math.max(-140, v) * 10) / 10), lufs: r(d.integrated), tp: r(d.truePeak), lra: r(d.lra), cor: r(d.correlation), low: r(d.lowCorrelation) });
  saveUser(); toast('Saved as reference profile', 'ok'); songTools(); if (songIsRef(d)) songList(); if (AN.drawn) anPicker();
}
function refUse(id) { SONG.ref = SONG.ref === id ? null : id; songTools(); refRow(); if (SONG.d) songBody(); lvDraw(); }
async function refDelete(id) {
  const r = refAll().find(x => x.id === id); if (!r || !confirm(`Delete the reference profile “${r.name}”?`)) return;
  settings().songRefs = refAll().filter(x => x !== r); AN.refs.delete(id); saveUser();
  if (SONG.ref === id) refUse(id); else songTools();
  if (songIsRef() && SONG.d.done) songList();
  if (AN.drawn) { anPicker(); anDraw(); }
}
/** Clicks in the row; true when one was handled. */
function refClick(t) {
  const d = t.dataset;
  if (d.prof) refUse(d.prof); else if (d.refdel) refDelete(d.refdel); else if (t.id === 'refSave') { SONG.naming = true; refRow(); $('#refName')?.select(); }
  else if (t.id === 'refNo') { SONG.naming = false; $('#refName')?.blur(); refRow(); } else if (t.id === 'refKeep') refSave($('#refName').value); else return false;
  return true;
}
