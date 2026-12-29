'use strict';
/* PlugShelf – the Analysis tab, second part: listens to a song (Live, YouTube, sound card, audio file), draws loudness, true peak and balance,
   finds weak spots and says which plugins and chains of this library help. */

const SONG = { src: 'live', pair: null, what: 'mix', genre: 'all', st: { state: 'idle' }, d: null, last: null, sources: null, busy: false, sel: null, ref: null, who: 'own', kept: { own: 'live', ref: 'yt' }, uid: null, aloud: false };
const songHz = i => 20 * 2 ** ((i + .5) / 12), songRun = () => ['waiting', 'running'].includes(SONG.st.state);

/* ---------- listening ---------- */

function anSongShow() {
  if (!SONG.styled) { SONG.styled = true; const v = settings().songStyle; if (AN_GENRES.some(g => g[0] === v)) SONG.genre = v; if (settings().songWho === 'ref') { SONG.who = 'ref'; SONG.src = SONG.kept.ref; } }
  if (!$('#sgBody')) {
    $('#anSong').innerHTML = `<header><div><h2>Song Analysis</h2><p>Play a song once from start to end. PlugShelf measures loudness, true peak, balance and resonances, and shows where the sound differs from your comparison. Only the measurements are kept, never the sound.</p></div></header>
      <section id="msPanel"></section><div class="sgset"><div id="sgTools"></div><div id="sgWeb" hidden></div><div id="sgGo"></div></div><div class="prow" id="sgRefs" hidden></div>
      <div class="sglive" id="sgLive" hidden><div><h3><b id="lvTitle">Live spectrum</b> <span><i style="--c:#17804a"></i>Loudness <i style="--c:#7dffb0"></i>Peaks <i style="--c:#c9ccd1"></i>Balance to compare with</span></h3><canvas id="lvSpec"></canvas></div>
      <div><h3><button class="linkbtn" id="lvMode" aria-controls="lvStage" style="float:right">3D waterfall</button><b id="lvName">Stereo stage</b> <span id="lvAxes">left to right · height = pitch · width = loudness · depth = time</span></h3><canvas id="lvStage" aria-labelledby="lvAxes"></canvas></div></div><div id="sgBody"></div>`;
    bindSong(); msBind();
  }
  songTools(); songBody(); msDraw();
  if(MS.busy)return;
  api.get('/api/listen/sources').then(s => { SONG.sources = s; songTools(); }).catch(() => {});
  if (!SONG.busy) songPoll();
}
/** Where the music comes from: the own song and a reference have different places. */
const SONG_FROM = {
  own: [['live', 'Ableton Live', 'Press Start, then play the song in Live from the beginning.'], ['file', 'Audio file', ''], ['in', 'Sound card input', '']],
  ref: [['yt', 'YouTube', ''], ['file', 'Audio file', ''], ['mac', 'Everything this Mac plays', 'For a streaming app, a browser or anything else: press Start, then play the song from the beginning.']],
};
const songFrom = () => (SONG.src.startsWith('in:') ? 'in' : SONG.src);
/** Own song or reference: decided when the measurement starts, and by the source where only one is possible. */
const songWho = kind => (['web', 'mac'].includes(kind) ? 'ref' : ['live', 'input'].includes(kind) ? 'own' : SONG.who);
const songIsRef = (d = SONG.d) => d?.who === 'ref';
function songPick(who, from) {
  if (SONG.who !== who) { SONG.who = settings().songWho = who; saveUser(); from = SONG.kept[who]; }
  SONG.kept[who] = from;
  const inp = SONG.sources?.inputs || [];
  SONG.src = from !== 'in' ? from : 'in:' + (inp.find(i => i.uid === SONG.uid) || inp[0])?.uid;
  songTools(); if (!SONG.d && !songRun()) songBody();
}
function songTools() {
  const el = $('#sgTools'), go = $('#sgGo'), at = document.activeElement;
  if (!el || at?.tagName === 'SELECT' && (el.contains(at) || go.contains(at))) return;
  const o = (v, l, c, x = '') => `<option value="${esc(v)}" ${v === c ? 'selected' : ''} ${x}>${esc(l)}</option>`, run = songRun(), s = SONG.sources, inp = s?.inputs.find(i => 'in:' + i.uid === SONG.src), off = run ? 'disabled' : '', ref = SONG.who === 'ref', from = songFrom(), keep = at?.id;
  const not = id => (id === 'in' ? s && !s.inputs.length && 'No sound card input found' : id !== 'file' && s && !s.live.able && 'Needs macOS 14.2 or later') || '';
  const who = (id, n, d) => `<button id="sgWho-${id}" data-who="${id}" aria-pressed="${SONG.who === id}"><b>${n}</b><span>${d}</span></button>`;
  const now = SONG_FROM[SONG.who].find(f => f[0] === from) || ['', '', ''];
  el.classList.toggle('run', run);
  // while it listens only a line says what is measured, so that the pictures have the room
  el.innerHTML = run ? `<p class="sgnow">Measuring <b>${ref ? 'a reference' : 'my own song'}</b> · ${esc(inp?.name || now[1])}</p>` : `<h3>1. What do you want to measure?</h3>
    <div class="sgwho">${who('own', 'My own song', 'See what stands out and what helps.')}${who('ref', 'A reference', 'Someone else’s song, to compare mine with.')}</div>
    <h3>2. Where does it come from?</h3>
    <div class="sgfrom">${SONG_FROM[SONG.who].map(([id, n]) => `<button class="btn" id="sgFrom-${id}" data-from="${id}" aria-pressed="${from === id}" ${not(id) ? `disabled title="${esc(not(id))}"` : ''}>${n}</button>`).join('')}</div>
    ${from === 'in' ? `<div class="antools"><label>Input <select id="sgIn">${(s?.inputs || []).map(i => o('in:' + i.uid, i.name, SONG.src)).join('')}</select></label>${inp && inp.channels.length > 1 ? `<label>Channels <select id="sgPair">${inp.channels.slice(0, -1).map((c, i) => o(String(i), `${c} + ${inp.channels[i + 1]}`, String(SONG.pair ?? inp.pair))).join('')}</select></label>` : ''}</div>`
    : from === 'file' ? `<button class="sgdrop" id="sgStart"><b>Drop a song here or click to choose a file</b><span>WAV, AIFF, FLAC, MP3 or M4A. It is measured at once, you do not have to play it.</span></button><div class="antools"><label><input type="checkbox" id="sgAloud" ${SONG.aloud ? 'checked' : ''}> Play it to me while measuring</label></div>` : now[2] ? `<p class="hint">${now[2]}</p>` : ''}`;
  const what = `<label>What is it? <select id="sgWhat" ${off}>${o('mix', 'A whole song', SONG.what)}${AN_GROUPS.map(([g, n]) => `<optgroup label="${n}">${AN_INST.filter(i => i.g === g).map(i => o(i.id, i.name, SONG.what)).join('')}</optgroup>`).join('')}</select></label>`;
  const mix = SONG.what === 'mix', prof = refFor(SONG.what), use = refNow(SONG.what);
  go.innerHTML = `${run ? '' : `<h3>3. ${ref ? 'What happens with it?' : 'Where should it go?'}</h3>`}
    ${ref && !run ? '<p class="hint">Save it as a reference profile when it is done and compare your own song with it later. There is no loudness target and no advice, because this song is finished.</p>' : ''}
    <div class="antools">${what}
    ${ref ? '' : `<label>Platform <select id="sgGoal">${GOALS.map(g => o(g.id, g.name, goalSet().id)).join('')}</select></label>
    ${mix || prof.length ? `<label title="How the balance falls in every style comes from a study of 772 number-one hits; the amount of bass is an estimate.">Compare with <select id="sgGenre">${mix ? `<optgroup label="Style">${AN_GENRES.map(([id, n]) => o(id, n, use ? '' : SONG.genre)).join('')}</optgroup>` : o('example', 'Example curve', use ? '' : 'example')}${prof.length ? `<optgroup label="Reference profiles">${prof.map(r => o('ref:' + r.id, r.name, use ? 'ref:' + SONG.ref : '')).join('')}</optgroup>` : ''}</select></label>` : ''}`}
    <span class="grow"></span>${run ? '<button class="btn pri" id="sgStop">■ Stop and evaluate</button>' : from === 'file' ? '' : `<button class="btn pri" id="sgStart" ${not(from) ? 'disabled' : ''}>● Start</button>`}</div>`;
  if (YT.stage && !run) { const b = $('#sgStart'); b.id = 'sgBreak'; b.textContent = '■ Cancel'; }
  if (keep && at !== document.activeElement && !document.body.contains(at)) document.getElementById(keep)?.focus({ preventScroll: true });
  ytBox(); refRow();
}
const SONG_FILE = /\.(wav|wave|aiff?|aifc|flac|mp3|m4a|aac|caf)$/i;
/** A song dropped on the tab; the app knows where the file lies. */
function songDrop() {
  if (songRun()) return toast('A measurement is running. Stop it first.', 'err');
  if (YT.id) ytEnd();
  songPick(SONG.who, 'file'); songStart({ dropped: true });
}
async function songStart(extra, own) {
  SONG.naming = false;
  AnPlay.on && anPlay(false);
  if (SONG.d?.done) SONG.last = { curve: SONG.d.average, what: SONG.d.what, name: SONG.d.label };
  const inp = SONG.sources?.inputs.find(i => 'in:' + i.uid === SONG.src), body = own || (SONG.src === 'live' || SONG.src === 'mac') ? own || { kind: SONG.src } : SONG.src === 'file' ? { kind: 'file', aloud: SONG.aloud, ...extra } : { kind: 'input', uid: SONG.src.slice(3), pair: SONG.pair ?? inp?.pair ?? 0 };
  try { if ((await api.post('/api/listen/start', body))?.ok === false) return toast('This file could not be taken over. Click the field to choose it.', 'err'); } catch { return toast('PlugShelf is not responding', 'err'); }
  SONG.until = Date.now() + (body.kind === 'file' ? 120000 : 5000);      // the file is still being chosen
  if (!SONG.busy) songPoll();
}
const songSpecTitle = () => (!SONG.d || SONG.d.what === 'mix' ? 'Spectrum of the whole song' : `Spectrum · ${SONG.d.label || 'Track'}`);
/** What a soloed track is: what the user chose for it, else what its name says, else the last choice. */
function songTrackKind(source) {
  const p = SONG.picked?.what !== 'mix' ? SONG.picked : null, id = source.id || source.name, named = msRole(source);
  if (p && (!p.id || p.id === id)) return p.what;
  return anInst(named) ? named : null;
}
/** Follows the measurement, also while another tab is open. */
async function songPoll() {
  SONG.busy = true;
  try {
    const d = SONG.d, run = d && !d.done ? d.run : -1, r = await api.get(`/api/listen?from=${d?.shorts.length || 0}&run=${run}`), was = SONG.st.state, fresh = r.run !== SONG.run;
    const source = r.source?.name && r.source.id !== 'M' ? r.source : null;
    const picked = source ? songTrackKind(source) : null;
    if (picked) SONG.what = picked;
    SONG.st = r; SONG.run = r.run; ytFollow(r);
    if (fresh && r.state === 'running') lvReset();
    if (r.state === 'running' && r.live) {
      const l = r.live;
      if (!d || d.run !== r.run || l.from === 0 && d.shorts.length) SONG.d = { run: r.run, what: SONG.what, who: songWho(r.kind), shorts: [], peaks: [], presence: [], grid: [], correlations: [] };
      const n = SONG.d;
      if (l.from === n.shorts.length) for (const k of ['shorts', 'peaks', 'presence', 'grid', 'correlations']) n[k].push(...l[k]);
      Object.assign(n, { seconds: l.seconds, momentary: l.momentary, short: l.short, integrated: l.integrated, truePeak: l.truePeak, now: l.now, average: l.average, low: l.low, high: l.high, key: l.key, tempo: l.tempo, total: r.total, label: r.name, kind: r.kind });
    }
    if (r.state === 'done' && r.result && (fresh || was !== 'done' || !SONG.d?.done)) {
      const same = SONG.d?.run === r.run, what = same ? SONG.d.what : SONG.what, who = same ? SONG.d.who : songWho(r.kind);
      SONG.d = { ...r.result, run: r.run, what: source ? SONG.what : what, source, manual: !!picked && !anInst(msRole(source)), who: source ? "own" : who, label: source?.name || r.name, kind: r.kind, done: true }; SONG.sel = null;
      if (source && SONG.picked && !SONG.picked.id) SONG.picked.id = source.id || source.name;
      if (d === null || !AN.refs.seen) { AN.refs.seen = true; AN.refs.add('song'); }
    }
    if (was !== r.state || fresh) songTools();
    if (S.view === 'analysis') songBody(was !== r.state || fresh);
  } catch { /* the app is closing */ }
  if (songRun() || Date.now() < (SONG.until || 0)) { if (songRun()) SONG.until = 0; setTimeout(songPoll, S.view === 'analysis' ? 300 : 1000); } else SONG.busy = false;
}

/* ---------- what the numbers mean ---------- */

/** What the balance is held against, in dB against pink noise. */
function songTarget(what = SONG.what, genre = SONG.genre, plain = false) {
  const ref = plain ? null : refNow(what); if (ref) return refCurve(ref);
  if (what !== 'mix') return anLine(what);
  if (genre === 'pink') return () => 0;
  const [, , slope, low] = AN_GENRES.find(g => g[0] === genre), hits = anLine('hits');
  if (slope === null) return hits;
  // the study gives the slope between 100 Hz and 10 kHz for every style; the average of all falls .877 (log/log)
  return f => hits(f) + (slope + .877) * 6.02 * Math.log2(Math.max(100, Math.min(10000, f)) / 1000) + low * Math.max(0, Math.min(1, Math.log2(150 / f) / 1.2));
}
/** The measured curve against pink noise, smoothed to a third of an octave and laid over the target. */
function songCurve(avg, target) {
  const v = avg.map((d, i) => d + 3.01 * Math.log2(songHz(i) / 1000)), s = v.map((_, i) => { let p = 0, n = 0; for (let k = Math.max(0, i - 2); k <= Math.min(v.length - 1, i + 2); k++) { p += 10 ** (v[k] / 10); n++; } return 10 * Math.log10(p / n); });
  // the middle of the differences, so that one loud range does not move all the others
  const use = s.map((d, i) => [songHz(i), target(songHz(i)), d]).filter(([f, t]) => f > 60 && f < 10000 && t > -18).map(([, t, d]) => t - d).sort((a, b) => a - b), lift = use.length ? use[use.length >> 1] : 0;
  return s.map(d => d + lift);
}
const songAt = (c, f) => { const x = Math.max(0, Math.min(c.length - 1.001, 12 * Math.log2(f / 20) - .5)), i = Math.floor(x); return c[i] + (c[i + 1] - c[i]) * (x - i); };
/** Every range against the comparison; `top`: above it the sound cannot be judged. */
const songZones = (c, t, top = Infinity) => AN_ZONES.map(z => { let d = 0, n = 0; for (let f = z.lo; f <= Math.min(z.hi, top); f *= 2 ** (1 / 12)) if (t(f) > -26) { d += songAt(c, f) - t(f); n++; } return { z, d: n > 2 ? d / n : null }; });

const low = s => s.charAt(0).toLowerCase() + s.slice(1);
/** Weak spots, strongest first: { id, kind, title, why, move, lo, hi, hz, gain, zone, fix: [[role, label]], words } */
function songFindings(d) {
  const mix = d.what === 'mix', t = songTarget(d.what), c = songCurve(d.average, t), out = [], from = mix ? 3 : 5, high = songTop(d.average, d.kind);
  // ranges that are off in one direction
  let run = null;
  const runs = [], end = () => { if (run && run.far) runs.push(run); run = null; };
  for (let i = 0; i < c.length; i++) {
    const f = songHz(i), x = c[i] - t(f), much = from * songLoose(d, f), ok = f > 30 && f < Math.min(15500, high) && (t(f) > -20 || x > 0 && c[i] > -16), sign = ok && Math.abs(x) >= much * .65 ? Math.sign(x) : 0;
    if (run && run.sign !== sign) end();
    if (sign) { run ||= { sign, i, v: [] }; run.v.push(x); if (Math.abs(x) >= much) run.far = true; }
  }
  end();
  for (const r of runs) {
    // a long stretch is told at its worst place, at most two octaves wide
    let p = 0; r.v.forEach((x, k) => { if (Math.abs(x) > Math.abs(r.v[p])) p = k; });
    const a = Math.max(0, p - 12), b = Math.min(r.v.length - 1, p + 12), w = Math.max(.25, (b - a + 1) / 12), lo = songHz(r.i + a - .5), hi = Math.min(high, 15500, songHz(r.i + b + .5)), hz = songHz(r.i + p), v = r.v[p];
    if (w < .3 && Math.abs(v) < from * 1.6) continue;
    const zone = AN_ZONES.reduce((x, y) => (Math.abs(Math.log2(y.ex / hz)) < Math.abs(Math.log2(x.ex / hz)) ? y : x)), up = v > 0; if (zone.id === 'rumble' && !up) continue;      // hardly any speaker plays it
    const gain = -Math.sign(v) * Math.min(4, Math.max(1, Math.round(Math.abs(v)) / 2));
    const shelf = hi > 11000 && !up ? 'high shelf' : lo < 38 && up ? 'high-pass' : null, q = Math.max(.4, Math.min(3, 1 / (2 ** (w / 2) - 2 ** (-w / 2))));
    out.push({ kind: 'range', size: Math.abs(v) * Math.sqrt(w), up, zone, lo, hi, hz, gain, q, v,
      title: `${up ? 'More' : 'Less'} ${zone.name.toLowerCase()} than ${refNow(d.what) ? 'the reference' : 'usual'}`, why: `${anDb(v)} around ${anHz(hz)}, compared with ${songVsText(d)}. That can be the style of the song. If it is not meant to be: ${low(up ? zone.much : zone.little)}.`,
      move: shelf === 'high-pass' ? `High-pass at about ${anHz(Math.max(20, Math.min(35, hz)))}.` : shelf ? `High shelf from ${anHz(lo)}, ${anDb(gain)}.` : `EQ at ${anHz(hz)}, ${anDb(gain)}, Q ${q.toFixed(1)}.`, tip: zone.tip, ...songFix(zone.id, up) });
  }
  if (!mix) {
    for(let i=out.length-1;i>=0;i--){
      const v=out[i];
      if((['cym','hats'].includes(d.what)&&v.hz<1000)||(!v.up&&['808','synb','bassg'].includes(d.what)&&v.hz>1500)||Math.abs(v.v)>15) out.splice(i,1);
    }
  }
  out.sort((a, b) => b.size - a.size); out.length = Math.min(out.length, 5);
  // resonances
  const res = msPeaks(d,d.what).filter(r => r.hz < Math.min(15500, high) && r.db >= (mix ? 8 : 6)).slice(0, mix ? 2 : 4);
  if (res.length) out.push({ kind: 'res', size: 3 + res[0].db / 4, hz: res[0].hz, res, lo: res[0].hz / 1.06, hi: Math.min(high, 15500, res[0].hz * 1.06), zone: AN_ZONES.reduce((x, y) => (Math.abs(Math.log2(y.ex / res[0].hz)) < Math.abs(Math.log2(x.ex / res[0].hz)) ? y : x)),
    title: res.length > 1 ? 'Possible resonances' : 'A possible resonance', why: `${res.map(r => `${anHz(r.hz)} (${anNote(r.hz)}, ${anDb(r.db)})`).join(', ')} ${res.length > 1 ? 'stand' : 'stands'} out most of the time.${mix ? ' Solo the tracks to find out where it comes from.' : ''} A note that is held all the way through looks the same.`,
    move: `Narrow cut at ${anHz(res[0].hz)}, −2 dB, Q 8 – or a dynamic EQ there.`, tip: 'Boost the place first and listen: only cut it if it really whistles or booms.', fix: [['dyneq', 'Soothe'], ['eq', 'Pro-Q']], words: /resonan|smooth|soothe|harsh|clean/i });
  // level and stereo
  if (mix) out.push(...goalFindings(d), ...goalPhone(d, f => songAt(c, f)));
  if (d.lowCorrelation !== undefined && d.lowCorrelation !== null && d.lowCorrelation < .5 && (mix || ['bass', 'drums'].includes(anInst(d.what)?.g))) out.push({ kind: 'mono', size: 4, title: 'Low end is not in the middle', why: `Below 120 Hz left and right differ a lot (correlation ${d.lowCorrelation.toFixed(2)}). On a club system or a mono speaker the bass gets weaker.`, move: 'Utility on the bus or on the bass: Bass Mono on, 120 Hz.', tip: '', stock: 'Utility', fix: [['width', 'Imager']], words: /mono|width|low end|mid.?side/i });
  if (d.correlation !== undefined && d.correlation !== null && d.correlation < 0) out.push({ kind: 'phase', size: 6, title: 'Out of phase', why: `Left and right work against each other (correlation ${d.correlation.toFixed(2)}). In mono much of it disappears.`, move: 'Look for a widener or a track with inverted phase, and check in mono.', tip: '', stock: 'Utility', fix: [], words: null });
  if (mix && d.lra !== undefined && d.seconds > 60 && d.lra < 3 && d.integrated > -9) out.push({ kind: 'dyn', size: 2.5, title: 'Very little dynamics', why: `The loudness range is only ${d.lra.toFixed(1)} LU at ${songNum(d.integrated)} LUFS.`, move: 'Give the limiter 1–3 dB less, or let the bus compressor open further.', tip: '', fix: [['comp', 'SSL bus'], ['limiter', 'Pro-L']], words: /glue|bus|punch|dynamic/i });
  return out.sort((a, b) => b.size - a.size).map((f, i) => ({ ...f, id: i + 1, parts: mix && f.zone && f.kind !== 'mono' ? songParts(f) : [] }));
}
/** The kind of tool for a range, and words that mark a fitting chain. */
function songFix(zone, up) {
  const eq = ['eq', 'Pro-Q'];
  return ({
    rumble: { fix: [eq], words: /low cut|high-?pass|clean|sub/i }, punch: up ? { fix: [eq, ['multiband', 'low end']], words: /low end|tight|bass|kick/i } : { fix: [['eq', 'Pultec'], ['exciter', 'bass']], words: /punch|weight|low end|pultec|sub/i },
    warmth: up ? { fix: [eq, ['dyneq', 'Pro-Q']], words: /clean|tight|clear/i } : { fix: [['eq', 'Pultec'], ['tape', 'Studer']], words: /warm|tape|tube|body/i }, mud: up ? { fix: [eq, ['dyneq', 'Pro-Q']], words: /mud|clean|clear|open/i } : { fix: [['eq', 'Neve'], ['tape', 'Studer']], words: /warm|body|full/i },
    boxy: up ? { fix: [eq, ['dyneq', 'Pro-Q']], words: /box|clean|clear|open/i } : { fix: [['eq', 'Neve'], ['sat', 'console']], words: /warm|body|full/i }, nasal: up ? { fix: [eq, ['dyneq', 'Soothe']], words: /nasal|smooth|clean/i } : { fix: [['eq', 'API'], ['sat', 'console']], words: /mid|forward|bite/i },
    harsh: up ? { fix: [['dyneq', 'Soothe'], eq], words: /harsh|smooth|soft|tame/i } : { fix: [['eq', 'SSL'], ['sat', 'Saturn']], words: /bite|forward|edge|presence|cut/i }, presence: up ? { fix: [['dyneq', 'Soothe'], eq], words: /harsh|smooth|soft|tame/i } : { fix: [['eq', 'Neve'], ['exciter', 'Aphex']], words: /presence|clar|forward|bright/i },
    sibilance: up ? { fix: [['deess', 'De-esser'], ['dyneq', 'Soothe']], words: /de-?ess|sibil|smooth/i } : { fix: [['eq', 'Maag'], ['exciter', 'Aphex']], words: /air|bright|open|sheen|clar/i }, brilliance: up ? { fix: [eq, ['tape', 'Studer']], words: /smooth|warm|tape|soft|dark/i } : { fix: [['eq', 'Maag'], ['exciter', 'Aphex']], words: /air|bright|open|sheen|shine/i },
    air: up ? { fix: [eq], words: /smooth|warm|tape/i } : { fix: [['eq', 'Maag'], ['exciter', 'Aphex']], words: /air|bright|open|sheen/i },
  })[zone];
}
/** Which parts of a mix usually cause it: their trouble ranges for too much, their body and presence for too little. */
function songParts(f) {
  return AN_INST.filter(i => ['voice', 'drums', 'bass', 'band', 'synth'].includes(i.g)).map(i => {
    const k = i.keys.filter(k => (f.up || f.kind === 'res' ? k[2] === 'bad' || k[2] === 'low' : k[2] !== 'bad') && k[0] < f.hi && k[1] > f.lo && f.hz > k[0] / 1.2 && f.hz < k[1] * 1.2);
    return k.length ? { i, w: anLine(i.id)(f.hz) + (k.some(x => x[2] === 'bad') ? 4 : 0) } : null;
  }).filter(Boolean).sort((a, b) => b.w - a.w).slice(0, 4).map(x => x.i);
}

/** Plugins of this library for a finding: the closest of every kind, those that need no extra hardware first. */
function songPlugins(f) {
  const out = [], used = new Set(), take = k => { if (k && S.famBy.has(k) && !used.has(k)) { used.add(k); out.push(S.famBy.get(k)); } };
  if (f.stock) take(stockKey(f.stock));
  for (const [role, label] of f.fix) {
    const l = standInTiers({ role, label }).flat(), own = l.filter(k => !/^uad /i.test(S.famBy.get(k).name));
    (own.length ? own : l).slice(0, f.fix.length > 1 ? 2 : 3).forEach(take);
  }
  if (f.fix.length) take(stockStandIn(f.fix[0][0]));
  return out.slice(0, 5);
}
const SONG_CHAINS = { voice: 'vocals', drums: 'drums', bass: 'bass', band: 'instr', synth: 'lead', orch: 'instr' };
function songChains(f, what, used) {
  if (!f.words) return [];
  const g = what === 'mix' ? ['master', 'mixbus'] : what === 'perc' ? ['perc', 'drums'] : [SONG_CHAINS[anInst(what).g]], role = new Set(f.fix.map(x => x[0])), name = what === 'mix' ? null : new RegExp(anInst(what).name.split(/[ -]/)[0], 'i');
  return chainIndex().filter(r => !used.has(r.key) && r.ok === r.state.length && g.some(x => chainInRubric(r.t, x)) && !/speech|podcast/i.test(r.t.name)).map(r => {
    const inName = f.words.test(r.t.name), inText = f.words.test(r.t.desc || ''), has = r.ch.slots.some(s => role.has(s.role));
    return { r, w: (inName ? 4 : 0) + (inText ? 3 : 0) + (has ? 2 : 0) + (name?.test(r.t.name) ? 3 : 0) + (g[0] === r.t.rubric ? 1 : 0) - r.state.length * .1 };
  }).filter(x => x.w >= 3.5).sort((a, b) => b.w - a.w).slice(0, 2).map(x => (used.add(x.r.key), x.r));
}

/* ---------- drawing ---------- */

const songTime = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`, songNum = (v, u = '') => (v === null || v === undefined || v <= -70 ? '–' : `${v < 0 ? '−' : ''}${Math.abs(v).toFixed(1)}${u}`);

function songBody(whole = true) {
  const el = $('#sgBody'), st = SONG.st, d = SONG.d;
  if (!el) return;
  if (d?.done && d.source && !anInst(msRole(d.source)) && !d.manual && !songRun()) {
    $('#sgLive').hidden=true;
    const x=msJudge(d,msRole(d.source));
    el.innerHTML='<article class="find"><h3>'+esc(d.label)+' · '+d.integrated+' LUFS · '+d.truePeak+' dBTP</h3>'+x.notes.map(n=>'<p>'+esc(n)+'</p>').join('')+'<p>Choose under “What is it?” which instrument this is, and it is compared with its curve.</p></article>';
    return;
  }
  $('#sgLive').hidden = !(songRun() || (d?.done && st.state !== 'error'));
  if (st.state === 'running') lvPoll();
  $('#lvTitle').textContent = songRun() ? 'Live spectrum' : songSpecTitle();
  if (whole && d?.done && !songRun()) {
    if (LV.fields !== d.fields) LV.pin = null;
    lvAt(LV.pin);
  } else if (st.state === 'waiting') { lvReset(); lvDraw(); }
  if (st.state === 'waiting' || (st.state === 'running' && !d)) { el.innerHTML = `<div class="sgmsg"><b>${SONG.src === 'live' ? 'Press play in Live' : SONG.src === 'yt' ? 'The video is about to start' : 'Waiting for sound'}</b><p>${esc(st.msg || 'The measurement starts with the first sound and ends by itself after six seconds of silence.')}</p></div>`; return; }
  if (st.state === 'error') { el.innerHTML = `<div class="sgmsg err"><b>That did not work</b><p>${esc(st.msg)}</p></div>`; return; }
  if (!d && docked()) { el.innerHTML = ''; return; }
  if (!d) { el.innerHTML = `<div class="sgmsg"><b>Nothing measured yet</b><p>${SONG.who === 'ref' ? 'Choose where the reference plays and press Start. It is measured once from beginning to end.' : 'Choose where your song plays and press Start. Under “Compare with” choose where it should go: techno is built differently than jazz. For a single element, solo its track and choose under “What is it?” what is playing.'}</p></div>`; return; }
  if (whole || !$('#sgLoud')) {
    el.innerHTML = `${secSongBox(d)}<div class="tiles sgtiles" id="sgTiles"></div><p class="sgmeans" id="sgMeans" hidden></p>
      <div class="sgcols" id="sgOver"><div id="sgLine" hidden><span></span></div><div><h3>Loudness over time <span id="sgLegend"><i style="--c:#45e08a"></i>Short-term LUFS <i style="--c:#ffae54"></i>True peak <i style="--c:#eceef1"></i>Whole song${songNegativeSeconds(d.correlations || []).count ? ' <i style="--c:#c19dff"></i>Out of phase' : ''}</span></h3><svg id="sgLoud"></svg>
      <h3>Every range over time <span>bright = loud</span></h3><canvas id="sgGrid"></canvas>
      <h3>Presence over time <span>2–6 kHz against the middle, compared with the song’s average</span></h3><svg id="sgPres"></svg></div></div>
      <h3>Balance <span><i style="--c:#ffae54"></i>${esc(d.label || 'This song')} <i style="--c:${refNow(d.what) ? refColor(refNow(d.what)) : '#45e08a'}"></i>${esc(songVs(d))}${SONG.last && SONG.last.what === d.what && !refNow(d.what) ? ' <i style="--c:#8b93a0"></i>Measured before' : ''} <i style="--c:rgba(255,174,84,.4);height:8px;vertical-align:0"></i>Dynamics</span></h3><svg id="sgBal"></svg><p class="hint" id="sgDynHint"></p>
      <div id="sgZones"></div><div id="sgFind"></div>`;
    songList();
  }
  songTiles(); anSongDraw();
}
const REFV = { Loudness: 'lufs', 'True peak': 'tp', 'Loudness range': 'lra', Stereo: 'cor', 'Low end': 'low', Correlation: 'cor', 'Key & tempo': 'key' };
function songTiles() {
  const d = SONG.d, ref = refNow(d.what), mix = d.what === 'mix' && !songIsRef(d), t = (n, v, s, c = '') => { const id = n.toLowerCase().replace(/ .*/, m => (m === ' range' ? 'range' : '')); return `<button class="tile ${c}${SONG.focus === id ? ' on' : ''}" data-focus="${id}" aria-pressed="${SONG.focus === id}" title="Show it in the pictures"><small>${n}</small><b>${v}</b><span>${s}</span>${ref && REFV[n] !== undefined && (ref[REFV[n]] ?? null) !== null ? `<span class="rv" style="--c:${refColor(ref)}">Reference ${n === 'Stereo' ? songWide(ref.cor)[0].toLowerCase() : n === 'Low end' || n === 'Correlation' ? songSign(ref[REFV[n]]) : n === 'Key & tempo' ? esc(ref.key + (ref.bpm ? `, ${songBpm(ref.bpm)} BPM` : '')) : songNum(ref[REFV[n]])}</span>` : ''}</button>`; };
  const rel = f => { const l = []; for (let x = f[0]; x <= f[1]; x *= 2 ** (1 / 12)) l.push(x); return l; }, pr = g => { const m = l => l.reduce((a, f) => a + g(f), 0) / l.length; return m(rel([2000, 6000])) - m(rel([200, 2000])); };
  const tg = songTarget(d.what), presence = d.average && d.seconds > 3 ? pr(songCurveOf(d)) - pr(tg) : null, goal = songGoal(), tp = goalPeak(d), off = goal.lufs === null ? null : d.integrated - goal.lufs;
  $('#sgTiles').innerHTML = [
    t('Loudness', songNum(d.integrated), !mix || off === null || d.integrated <= -70 ? 'LUFS' : `LUFS · ${Math.abs(off) < .5 ? 'right on the target' : `${Math.abs(off).toFixed(1)} dB ${off > 0 ? 'over' : 'under'} ${songNum(goal.lufs).replace('.0', '')}`}`, !mix || off === null || d.integrated <= -70 ? '' : Math.abs(off) < 1 ? 'good' : goal.exact || off < -1.5 ? 'warn' : ''),
    t('True peak', songNum(d.truePeak), 'dBTP' + (d.clips ? ` · ${d.clips} clipped` : ''), !mix ? '' : d.truePeak > 0 ? 'err' : d.truePeak > tp + .05 ? 'warn' : 'good'),
    d.done ? t('Loudness range', songNum(d.lra), 'LU between quiet and loud') : t('Now', songNum(d.short), 'LUFS, last 3 seconds'),
    presence === null ? t('Presence', '–', '') : t('Presence', anDb(presence).replace(' dB', ''), 'dB · 2–6 kHz vs comparison'),
    d.done && d.correlation !== undefined ? t('Stereo', ...songWide(d.correlation), d.correlation < 0 ? 'err' : '') : t('Time', songTime(d.seconds || 0), d.total ? `of ${songTime(d.total)}` : SONG.st.state === 'running' ? 'listening' : ''),
    d.done && d.lowCorrelation !== undefined ? t('Low end', d.lowCorrelation.toFixed(2).replace('-', '−'), d.lowCorrelation < .5 ? 'not in the middle' : 'in the middle, below 120 Hz', d.lowCorrelation < .5 ? 'warn' : 'good') : '',
    songCorr(d, t), songMusic(d, t),
  ].join('');
  songNeedle(d.done && LV.at === null ? d.correlation : LV.c);
  songFocus();
}
const songSign = v => `${v > 0 ? '+' : v < 0 ? '−' : ''}${Math.abs(v).toFixed(2)}`, songKey = k => `${k.name} ${k.minor ? 'minor' : 'major'}`, songBpm = v => (Math.abs(v - Math.round(v)) < .15 ? String(Math.round(v)) : v.toFixed(1));
/** How wide, in words; the correlation itself has its own meter. */
const songWide = c => (c < 0 ? ['Out of phase', 'left and right work against each other'] : c < .2 ? ['Very wide', 'a lot at the sides'] : c < .45 ? ['Wide', 'much at the sides'] : c < .8 ? ['Medium', 'middle and sides'] : c < .97 ? ['Narrow', 'mostly in the middle'] : ['Mono', 'almost everything in the middle']);
/** The classic correlation meter from −1 to +1: the needle is the moment or the whole song, the frame where it was most of the time. */
function songNegativeSeconds(values) {
  let valid = 0, count = 0, lowest = null;
  values.forEach((value, i) => {
    if (!Number.isFinite(value)) return;
    valid++;
    if (value >= 0) return;
    count++;
    if (lowest === null || value < values[lowest]) lowest = i;
  });
  return { valid, count, lowest };
}

function songCorr(d, t) {
  const l = (d.correlations || []).filter(v => v !== null).sort((a, b) => a - b), at = p => l[Math.round((l.length - 1) * p)], v = d.done ? d.correlation : LV.c, x = q => (q + 1) * 50;
  if (v === undefined || v === null) return t('Correlation', '–', '');
  const stats = d.done && songNegativeSeconds(d.correlations || []);
  const summary = stats?.count ? `${stats.count} of ${stats.valid} s out of phase, violet on the timeline` : '';
  const lo = l.length > 3 ? at(.05) : null, hi = l.length > 3 ? at(.95) : null;
  return t('Correlation', `<span id="sgCorrV">${songSign(v)}</span><i class="corr">${lo === null ? '' : `<u style="left:${x(lo)}%;width:${Math.max(1.5, x(hi) - x(lo))}%"></u>`}<s id="sgCorrN" style="${d.done ? 'transition:none;' : ''}left:${x(v)}%"></s></i><i class="corrn"><span>−1</span><span>0</span><span>+1</span></i>`, summary || (v < .3 ? 'very wide, check in mono' : d.done && stats.valid ? 'no second out of phase' : 'works in mono'), v < 0 ? 'err' : (lo ?? v) < 0 ? 'warn' : 'good');
}
function songNeedle(v) {
  const needle = $('#sgCorrN'), label = $('#sgCorrV');
  if (!needle || !label) return;
  const valid = Number.isFinite(v), text = valid ? songSign(v) : '–';
  needle.hidden = !valid;
  if (valid) needle.style.left = (v + 1) * 50 + '%';
  if (label.textContent !== text) label.textContent = text;
  label.style.color = !valid ? 'var(--dim)' : v < 0 ? 'var(--err)' : 'var(--tx)';
}
function songMusic(d, t) {
  const k = d.key, b = d.tempo;
  if (!k && !b) return t('Key & tempo', '–', d.done ? 'nothing clear to be found' : 'needs a few seconds');
  const sure = k && k.sure >= .5, fast = b && b.sure >= .5;
  return t('Key & tempo', `<span class="kn">${k ? esc(songKey(k)) : '–'}</span><small>${b ? `${songBpm(b.bpm)} BPM` : ''}</small>`, [k ? (sure ? 'key estimated' : `unsure, maybe ${esc(k.other)} ${k.otherMinor ? 'minor' : 'major'}`) : 'no clear key', b && !fast ? 'tempo unsure' : ''].filter(Boolean).join(' · '));
}
/** What a tile means, for people who have never heard of LUFS, and what lights up in the pictures. */
const SONG_MEANS = {
  loudness: () => ['How loud the song feels over its whole length.', `The white dashed line is your song${songGoal().lufs === null ? '' : `, the blue dotted line is the level to aim for: ${songGoal().name}`}. The closer to 0, the louder; the green area shows how it goes up and down.`],
  true: () => ['The highest tip the sound wave reaches.', 'It is the orange line.' + (songIsRef() ? '' : ' Where it goes over the red dashed line, the sound can crackle after the upload – those moments are marked red at the top.')],
  loudnessrange: () => ['The distance between the quiet and the loud parts.', 'It is the height of the lit band. A narrow band means: always about the same loudness. A wide one: a lot happens between verse and chorus.'],
  presence: () => ['How close and clear the song sounds.', 'The highlighted 2–6 kHz range is measured relative to 200 Hz–2 kHz. A positive value means more presence than in the comparison.'],
  stereo: () => ['How wide the song is between left and right.', 'Look at the stage: what stands in the middle and what at the sides. Wide sounds big, but too much of it gets thin on a single speaker.'],
  correlation: () => ['Whether the song survives on a mono speaker (phone, club, kitchen radio).', '+1: left and right are the same. 0: they have nothing in common, very wide. Below zero, some sound may cancel in mono. Violet marks on the timeline show negative one-second readings. Silent gaps are excluded.'],
  key: () => ['The key and the speed, worked out from the sound.', 'The tempo is nearly always right for music with a beat. The key is an estimate: in our test with 91 tagged songs it was right in about 6 of 10, and half of the misses were close relatives. Check it by ear.'],
  low: () => ['Whether the bass stands in the middle.', 'The low sounds at the bottom of the stage should stand on the middle line. Then the bass has the same power everywhere, also in a club.'],
  now: () => ['How loud it is at this moment.', 'The end of the green area, always the last three seconds.'], time: () => ['How much has been heard so far.', 'Play the song to its end: only then the numbers count for all of it.'],
};
function songFocus() {
  const el = $('#sgMeans'), f = SONG.focus, m = f && SONG_MEANS[f]?.();
  if (!el) return;
  el.hidden = !m; el.innerHTML = m ? `<b>${esc(m[0])}</b> ${esc(m[1])}` : '';
  if (f === 'correlation' && SONG.d?.done) {
    const values = SONG.d.correlations || [], { lowest } = songNegativeSeconds(values);
    if (lowest !== null) el.innerHTML += ` <button class="linkbtn" id="sgLowest">Show lowest at ${songTime(lowest)} (${songSign(values[lowest])})</button>`;
  }
  $('#anSong').dataset.focus = m ? f : '';
}
/** The song's curve as a function of frequency; kept, because the map draws it too. */
function songCurveOf(d) { const k = `${d.run}|${d.seconds}|${d.what}|${SONG.genre}|${refNow(d.what)?.id}`; if (SONG.ck !== k) { SONG.ck = k; SONG.cv = songCurve(d.average, songTarget(d.what)); } return f => songAt(SONG.cv, f); }

function anSongDraw() {
  const d = SONG.d, a = $('#sgLoud');
  if (!d || !a || !a.clientWidth) return;
  const w = a.clientWidth, L = 44, R = 14, pw = w - L - R, n = d.done ? Math.max(d.shorts.length, 5) : Math.max(d.total || 0, d.shorts.length, 30), x = i => L + pw * i / n;
  const every = [5, 10, 15, 30, 60, 120, 300, 600].find(s => pw / (n / s) > 52) || 900, times = (h, label) => { let o = ''; for (let s = 0; s <= n; s += every) o += `<line x1="${x(s)}" x2="${x(s)}" y1="6" y2="${h}" class="g"/>${label ? `<text x="${x(s)}" y="${h + 13}" class="ax">${songTime(s)}</text>` : ''}`; return o; };
  // loudness and true peak
  { const h = docked() ? 130 : 176, top = 6, b = h - 20, y = v => top + (b - top) * Math.max(0, Math.min(1, (3 - v) / 48)); let o = times(b, true);
    for (const v of [0, -10, -20, -30, -40]) o += `<line x1="${L}" x2="${w - R}" y1="${y(v)}" y2="${y(v)}" class="g big"/><text x="${L - 7}" y="${y(v) + 3}" class="ay">${v ? '−' + -v : 0}</text>`;
    if (d.done && d.lraLow !== undefined) o += `<rect x="${L}" width="${pw}" y="${y(d.lraHigh)}" height="${Math.max(1, y(d.lraLow) - y(d.lraHigh))}" class="lra"/>`;
    SONG.x = s => L + pw * s / n; SONG.s = px => (px - L) / pw * n;
    const line = l => l.map((v, i) => `${i ? 'L' : 'M'}${x(i + .5).toFixed(1)} ${y(v ?? -70).toFixed(1)}`).join('');
    if (d.shorts.length) { const p = line(d.shorts); o += `<path d="${p}L${x(d.shorts.length - .5)} ${b}L${x(.5)} ${b}Z" class="lf"/><path d="${p}" class="ll"/><path d="${line(d.peaks)}" class="lp"/>`; }
    const goal = songGoal(), tp = goalPeak(d);
    if (goal.lufs !== null) o += `<line x1="${L}" x2="${w - R}" y1="${y(goal.lufs)}" y2="${y(goal.lufs)}" class="l14"/><text x="${w - R - 4}" y="${y(goal.lufs) - 4}" class="lt">${songNum(goal.lufs).replace('.0', '')} LUFS · ${esc(goal.name)}</text>`;
    if (isFinite(tp)) o += `<line x1="${L}" x2="${w - R}" y1="${y(tp)}" y2="${y(tp)}" class="ltp"/><text x="${w - R - 4}" y="${y(tp) + 11}" class="lt red">${songNum(tp).replace('.0', '')} dBTP</text>`;
    d.peaks.forEach((v, i) => { if (v > tp + .05) o += `<rect x="${x(i)}" y="${top - 5}" width="${Math.max(1.5, pw / n)}" height="4" class="over"/>`; });
    if (refNow(d.what)?.lufs > -70) { const r = refNow(d.what); o += `<line x1="${L}" x2="${w - R}" y1="${y(r.lufs)}" y2="${y(r.lufs)}" class="lref" style="--c:${refColor(r)}"/><text x="${L + 5}" y="${y(r.lufs) - 4}" class="lt ref" style="--c:${refColor(r)}">${songNum(r.lufs)} LUFS · Reference</text>`; }
    if (d.integrated > -70) o += `<line x1="${L}" x2="${w - R}" y1="${y(d.integrated)}" y2="${y(d.integrated)}" class="li"/>`;
    (d.correlations || []).forEach((value, i) => {
      if (value < 0) o += `<rect x="${x(i)}" y="${b - 8}" width="${Math.max(2, pw / n)}" height="8" stroke="none" fill="#c19dff"><title>${songTime(i)} · ${songSign(value)}</title></rect>`;
    });
    a.setAttribute('viewBox', `0 0 ${w} ${h}`); a.style.height = h + 'px'; a.innerHTML = o + '<g class="hx"></g>'; }
  // the picture over time: one column a second, four rows an octave
  { const c = $('#sgGrid'), k = devicePixelRatio || 1, h = docked() ? 96 : 132; c.style.height = h + 'px'; c.width = Math.round(w * k); c.height = h * k;
    const g = c.getContext('2d'); g.scale(k, k);
    const rows = d.grid[0]?.length || 40, pink = i => 3.01 * Math.log2(20 * 2 ** ((i + .5) / 4) / 1000), all = d.grid.flatMap(col => col.map((v, i) => v + pink(i))).filter(v => v > -100).sort((p, q) => p - q), hiV = all[Math.floor(all.length * .98)] ?? -20, cw = pw / n, rh = h / rows;
    g.fillStyle = '#111'; g.fillRect(L, 0, pw, h);
    d.grid.forEach((col, s) => col.forEach((v, i) => { const q = Math.max(0, Math.min(1, 1 - (hiV - v - pink(i)) / 34)); if (q > .02) { g.fillStyle = `hsl(${28 + 16 * q} ${70 + 25 * q}% ${6 + 58 * q * q}%)`; g.fillRect(L + s * cw, h - (i + 1) * rh, Math.ceil(cw * k) / k, rh + .5); } }));
    g.font = '10px ui-monospace, Menlo, monospace'; g.textAlign = 'right';
    for (const f of [50, 200, 1000, 5000]) { const y = h - Math.log2(f / 20) * 4 * rh; g.fillStyle = 'rgba(255,255,255,.12)'; g.fillRect(L, y, pw, 1); g.fillStyle = '#6f7680'; g.fillText(anShort(f), L - 7, y + 3); } }
  // presence
  { const p = $('#sgPres'), h = 66, v = d.presence.filter(q => q !== null).sort((q, r) => q - r), m = v[v.length >> 1] ?? 0, y = q => 33 - Math.max(-9, Math.min(9, q)) / 9 * 26; let o = times(60, false);
    for (const q of [-6, 0, 6]) o += `<line x1="${L}" x2="${w - R}" y1="${y(q)}" y2="${y(q)}" class="g${q ? '' : ' big'}"/><text x="${L - 7}" y="${y(q) + 3}" class="ay">${q ? (q > 0 ? '+' : '−') + Math.abs(q) : 0}</text>`;
    let e = '', on = false; d.presence.forEach((q, i) => { if (q === null || (d.shorts[i] ?? -70) < -50) { on = false; return; } e += `${on ? 'L' : 'M'}${x(i + .5).toFixed(1)} ${y(q - m).toFixed(1)}`; on = true; });
    p.setAttribute('viewBox', `0 0 ${w} ${h}`); p.style.height = h + 'px'; p.innerHTML = o + `<path d="${e}" class="lpr"/>`; }
  songBalance(); songZoneBars(); songMark(LV.at);
  if (d.done) lvDraw();
}
/** Marks one second in all pictures over time and shows it in the two above. */
function songMark(sec) {
  const l = $('#sgLine'); if (!l) return;
  const on = sec !== null && SONG.d?.done; l.hidden = !on;
  if (on) { l.style.left = SONG.x(sec + .5) + 6 + 'px'; const d = SONG.d; l.firstElementChild.textContent = `${songTime(sec)} · ${songNum(d.shorts[sec])} LUFS · ${songNum(d.peaks[sec])} dBTP`; l.classList.toggle('left', sec > d.shorts.length * .7); }
  songNeedle(on ? SONG.d.correlations?.[sec] : SONG.d?.done ? SONG.d.correlation : LV.c);
  $('#lvTitle').textContent = songRun() ? 'Live spectrum' : on ? `Spectrum at ${songTime(sec)}` : songSpecTitle();
}
function songBalance() {
  const d = SONG.d, el = $('#sgBal'), w = el.clientWidth, h = Math.max(docked() ? 180 : 230, Math.min(330, w * .3));
  const sp = songSpread(d);
  // Expand in 6 dB steps after measurement. Keep the live scale steady.
  // What the codec cut away at the top is not compared, so it does not stretch the scale either.
  const judged = songTop(d.average, d.kind);
  const extent = values => Math.ceil(Math.max(0, ...values.filter((_, i) => songHz(i) < judged)) / 6) * 6;
  const bottom = d.done && sp ? -Math.max(30, extent(sp.low.map(v => -v))) : -27;
  const ceiling = d.done && sp ? Math.max(18, extent(sp.high)) : 18;
  const s = SONG.scale = anScale(w, h, bottom, ceiling, 3, { l: 44, r: 14, t: 20, b: 24 }), t = songTarget(d.what);
  let o = anGrid(s, { zones: false, notes: false });
  if (d.average && d.seconds > 1) {
    const c = songCurveOf(d), band = d.what === 'mix' ? 3 : 5, l = [];
    for (let px = 0; px <= s.pw; px += 6) l.push(Math.min(20000, s.f(s.m.l + px)));
    const ref = refNow(d.what), foot = s.m.t + s.ph;
    if (ref) o += `<path d="${anPath(s, t)}L${s.m.l + s.pw} ${foot}L${s.m.l} ${foot}Z" class="tref" style="--c:${refColor(ref)}"/>`;
    else o += `<path d="M${l.map(f => `${s.x(f)} ${s.y(t(f) + band, f)}`).join('L')}L${[...l].reverse().map(f => `${s.x(f)} ${s.y(t(f) - band, f)}`).join('L')}Z" class="tband"/><path d="${anPath(s, t)}" class="tline"/>`;
    if (sp) { const edge = l2 => l.map(f => `${s.x(f).toFixed(1)} ${s.y(songAt(l2, f), f).toFixed(1)}`); o += `<path d="M${edge(sp.high).join('L')}L${edge(sp.low).reverse().join('L')}Z" class="tdyn"/>`; }
    if (SONG.last && SONG.last.what === d.what && !refNow(d.what)) { const p = songCurve(SONG.last.curve, t); o += `<path d="${anPath(s, f => songAt(p, f))}" class="told"/>`; }
    if (!d.done && d.now) { const p = songCurve(d.now, t); o += `<path d="${anPath(s, f => songAt(p, f))}" class="tnow"/>`; }
    if (d.done) (SONG.found || []).forEach(f => { if (!f.hz) return; const x = s.x(f.lo), b = Math.max(6, s.x(f.hi) - x); o += `<g data-find="${f.id}" class="fz${SONG.sel === f.id ? ' on' : ''}"><rect x="${x}" y="${s.m.t}" width="${b}" height="${s.ph}"/><circle cx="${x + b / 2}" cy="${s.m.t + 12}" r="9"/><text x="${x + b / 2}" y="${s.m.t + 15.5}">${f.id}</text></g>`; });
    o += `<path d="${anPath(s, c)}" class="tsong"/>`;
    const top = songTop(d.average, d.kind); if (top < 20000) o += `<rect x="${s.x(top)}" y="${s.m.t}" width="${s.m.l + s.pw - s.x(top)}" height="${s.ph}" class="tloose"/><text x="${s.m.l + s.pw - 6}" y="${s.m.t + s.ph - 8}" class="tlx">from ${anHz(top)} · excluded from comparison</text>`;
  }
  if (SONG.focus === 'presence' || SONG.focus === 'low') { const [a, b] = SONG.focus === 'low' ? [20, 120] : [2000, 6000]; o += `<rect x="${s.x(a)}" y="${s.m.t}" width="${s.x(b) - s.x(a)}" height="${s.ph}" class="flit"/>`; }
  el.setAttribute('viewBox', `0 0 ${w} ${h}`); el.style.height = h + 'px'; el.innerHTML = o;
  const hint = $('#sgDynHint'), ref = refNow(d.what);
  if (hint) hint.textContent = sp ? `Orange shows the smoothed range from quiet to loud moments (10th–95th percentiles). Arrangement and level changes both affect it. ↕ shows the spread in dB${ref?.dyn ? ', with the reference in brackets' : ''}.` : '';
}
/** The quiet and the loud moments of every range, at the height of the song's curve. */
function songSpread(d) {
  if (!d.low || !d.high || !d.average || d.seconds < 4) return null;
  songCurveOf(d);
  const near = (l, i) => { let v = 0, n = 0; for (let k = Math.max(0, i - 1); k <= Math.min(l.length - 1, i + 1); k++) { v += l[k] - d.average[k]; n++; } return v / n; };
  return { low: SONG.cv.map((v, i) => v + Math.min(0, near(d.low, i))), high: SONG.cv.map((v, i) => v + Math.max(0, near(d.high, i))) };
}
const songDyn = (l, z, top = Infinity) => { let v = 0, n = 0; if (l) for (let f = z.lo; f <= Math.min(z.hi, top); f *= 2 ** (1 / 12)) { v += l[Math.min(l.length - 1, Math.max(0, Math.round(12 * Math.log2(f / 20) - .5)))]; n++; } return n > 2 ? Math.round(v / n) : null; };
/** One bar for every character range: left too little, right too much. */
function songZoneBars() {
  const d = SONG.d; if (!d.average || d.seconds < 2) return;
  songCurveOf(d);
  const top = songTop(d.average, d.kind), dyn = d.high?.map((v, i) => v - d.low[i]), ref = refNow(d.what);
  $('#sgZones').innerHTML = songZones(SONG.cv, songTarget(d.what), top).map(({ z, d: v }) => { const y = songDyn(dyn, z, top), yr = songDyn(ref?.dyn, z, ref ? refTop(ref) : top); const q = v === null ? 0 : Math.max(-10, Math.min(10, v));
    return `<button data-hearzone="${z.id}" class="zb" title="${esc(`${anRange(z.lo, z.hi)}${top < z.hi ? `, judged only up to ${anHz(top)} due to limited bandwidth` : ''}. 0 dB = like the comparison, plus = more, minus = less. Click to hear this range`)}"><span>${z.name}</span><i><em style="background:var(--info);${q < 0 ? `right:50%;width:${-q * 5}%` : `left:50%;width:${q * 5}%`}"></em></i><b>${v === null ? '–' : anDb(v)}</b><u title="Dynamics: from quiet to loud moments">${y === null ? '' : `↕${y}${yr === null ? '' : `(${yr})`}`}</u></button>`; }).join('');
}

function songList() {
  const el = $('#sgFind'), d = SONG.d;
  if (!d.done) { el.innerHTML = '<p class="hint">The evaluation comes when the song is over. Let it play to the end, or press Stop.</p>'; return; }
  if (songIsRef(d)) {
    const kept = refAll().some(r => r.run === d.run && r.at === d.at);
    SONG.found = [];
    el.innerHTML = `<div class="sgref"><div><b>${kept ? 'Your reference is saved' : 'This is your reference'}</b><p>${kept ? 'Now measure' : 'Save it, then measure'} your own song and choose it under “Compare with”.</p></div>${kept ? '' : '<button class="btn" data-keepref>Save as reference profile</button>'}<button class="btn" data-who="own">Measure my own song</button></div>`;
    return;
  }
  const l = SONG.found = songFindings(d), used = new Set(), mix = d.what === 'mix';
  el.innerHTML = `<h3>${l.length ? 'What stands out' : 'Nothing stands out'} <span>${l.length ? 'strongest first · differences, not mistakes – your ears decide' : ''}</span></h3>${l.length ? '' : `<p class="hint">The balance stays close to ${esc(songVsText(d))}, and the levels are fine.</p>`}
    ${l.map(f => { const p = songPlugins(f), c = songChains(f, d.what, used); f.plugins = p; f.chains = c;
      return `<article class="find${SONG.sel === f.id ? ' on' : ''}" data-find="${f.id}"><header><i>${f.id}</i><b>${esc(f.title)}</b>${f.hz ? `<button class="linkbtn" data-hearfind="${f.id}">Hear this range</button>` : ''}</header>
        <p>${esc(f.why)}</p><p class="mv"><b>${f.kind === 'range' ? 'To get closer:' : 'First try:'}</b> ${esc(f.move)}${f.tip ? ` ${esc(f.tip)}` : ''}</p>
        ${f.parts.length ? `<p class="hint">Look here first: ${f.parts.map(i => esc(i.name.toLowerCase())).join(', ')}.</p>` : ''}
        ${p.length ? `<div class="fr"><span>Plugins</span><div>${p.map(x => `<button class="btn sm" data-loadp="${esc(x.key)}" title="Load ${esc(x.name)} onto the selected track in Live">${esc(x.name)}</button>`).join('')}</div></div>` : ''}
        ${c.length ? `<div class="fr"><span>Chains</span><div>${c.map(r => `<div class="fch"><b>${esc(r.t.name)}</b><small>${r.ch.slots.map(slotPlugin).map(esc).join(' › ')}</small><button class="btn sm" data-loadc="${r.n}">${docked() ? "Load" : "Load in Live"}</button><button class="btn sm" data-openc="${r.n}">Open</button></div>`).join('')}</div></div>` : ''}</article>`; }).join('')}
    ${rackBox()}${mix ? goalBox() : ''}
    ${mix ? '<p class="hint">Live Set above measures groups and tracks separately.</p>' : ''}`;
}

/* ---------- events ---------- */

function songHear(zone, hz, up) {
  if (AN.quiz) anQuizEnd();
  if (docked()) {
    // over Live's browser the range is heard on the spot; a second click ends it
    const id = `${zone}|${hz || ''}`, again = AnPlay.on && SONG.hear === id;
    if (again) { SONG.hear = null; anPlay(false); return songHearMark(); }
    AN.zone = zone; AN.only = false; AN.off = false; AN.eq = { hz: hz || anZone(zone).ex, gain: up === false ? -14 : 9, q: 1.4 };
    SONG.hear = id; anApply();
    return AnPlay.on ? songHearMark() : anPlay().then(songHearMark);
  }
  show('freq');
  AN.zone = zone; AN.only = false; AN.off = false; AN.eq = { hz: hz || anZone(zone).ex, gain: up === false ? -14 : 9, q: 1.4 };
  $('.anmap').scrollIntoView({ behavior: 'smooth', block: 'start' });
  anPlayNow();
}
/** Brings the picture a tile talks about into view, if it is not on screen. */
/** The range heard in the narrow view ends with its page. */
function songQuiet() { if (SONG.hear) { SONG.hear = null; if (AnPlay.on) anPlay(false); songHearMark(); } }
function songHearMark() {
  const on = AnPlay.on && docked() ? SONG.hear : null;
  $$('#sgBody [data-hearfind]').forEach(b => { const f = SONG.found.find(x => x.id === +b.dataset.hearfind); b.textContent = f && on === `${f.zone.id}|${f.hz}` ? '■ Stop' : docked() ? '▶ Hear' : 'Hear this range'; });
  $$('#sgBody [data-hearzone]').forEach(b => b.classList.toggle('on', on === `${b.dataset.hearzone}|`));
}
function songSee() {
  const el = $({ loudness: '#sgLoud', true: '#sgLoud', loudnessrange: '#sgLoud', now: '#sgLoud', presence: '#lvSpec', stereo: '#lvStage', correlation: '#sgLoud', low: '#lvStage' }[SONG.focus] || '#x');
  if (!el) return;
  const r = el.getBoundingClientRect(); if (r.top < 60 || r.bottom > innerHeight) el.scrollIntoView({ block: r.top < 60 ? 'start' : 'end', behavior: 'smooth' });
}
function bindSong() {
  const root = $('#anSong'), pick = id => { SONG.sel = SONG.sel === id ? null : id; $$('.find', root).forEach(x => x.classList.toggle('on', +x.dataset.find === SONG.sel)); songBalance(); };
  root.addEventListener('click', e => {
    const t = e.target.closest('button, [data-find]');
    if (!t) return;
    const d = t.dataset, row = () => chainIndex().find(r => r.n === +(d.loadc ?? d.openc));
    if(t.dataset.secAt!==undefined){LV.pin=+t.dataset.secAt;lvAt(LV.pin);songMark(LV.pin);return}
    if (t.id === 'lvMode') {
      LV.waterfall = !LV.waterfall;
      t.textContent = LV.waterfall ? 'Stereo stage' : '3D waterfall';
      $('#lvName').textContent = LV.waterfall ? '3D waterfall' : 'Stereo stage';
      $('#lvAxes').textContent = LV.waterfall ? 'frequency · weighted dB · depth = time' : 'left to right · height = pitch · width = loudness · depth = time';
      return lvDraw();
    }
    if (t.id === 'sgLowest') {
      LV.pin = songNegativeSeconds(SONG.d.correlations).lowest;
      look(LV.pin);
      $('#sgOver').scrollIntoView({ block: 'nearest' });
      return;
    }
    if (d.focus) {
      SONG.focus = SONG.focus === d.focus ? null : d.focus;
      if (LV.waterfall && ['stereo', 'low'].includes(SONG.focus)) $('#lvMode').click();
      songTiles(); anSongDraw(); lvDraw(); return songSee();
    }
    if (d.who) { songPick(d.who, SONG.kept[d.who]); return t.id ? undefined : $('.sgset').scrollIntoView({ block: 'start', behavior: 'smooth' }); }
    if (d.from) return songPick(SONG.who, d.from);
    if (d.keepref !== undefined) { SONG.naming = true; refRow(); $('#refName')?.select(); return $('#sgRefs').scrollIntoView({ block: 'center', behavior: 'smooth' }); }
    if (refClick(t)) return;
    if (t.id === 'ytOut') return ytOutside();
    if (t.id === 'sgBreak') { ytEnd(); return api.post('/api/listen/stop', {}).catch(() => {}); }
    if (MS.busy && t.id === 'sgStart') return toast('Live scan running','err');
    if (t.id === 'sgStart') return SONG.src === 'yt' ? ytStart() : songStart();
    if (t.id === 'sgStop' && YT.id) ytSay('pauseVideo');      // or a muted video is heard for a moment
    if (t.id === 'sgStop') return api.post('/api/listen/stop', {}).then(() => { SONG.until = Date.now() + 3000; if (!SONG.busy) songPoll(); }).catch(() => {});
    if (d.rackfrom) { const l = rackFrom(), id = d.rackfrom; settings().songRack = id === 'all' ? ['all'] : l.includes(id) ? (l.length > 1 ? l.filter(x => x !== id) : ['all']) : [...l.filter(x => x !== 'all'), id]; saveUser(); return songList(); }
    if (t.id === 'rkLoad') return rackBuild(true);
    if (t.id === 'rkSave') return rackBuild(false);
    if (t.id === 'rkOpen') return rackOpen();
    if (d.loadp) return loadFam(S.famBy.get(d.loadp));
    if (d.loadc) return loadChainRow(row());
    if (d.openc) { const r = row(); return docked() ? dockOpenChain(r) : (show('chains'), openChainRow(r)); }
    if (d.hearzone) return songHear(d.hearzone);
    if (d.hearfind) { const f = SONG.found.find(x => x.id === +d.hearfind); return songHear(f.zone.id, f.hz, f.kind === 'res' ? true : f.up); }
    if (d.find) { pick(+d.find); if (t.matches('g')) $(`.find[data-find="${d.find}"]`)?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }
  });
  // over the pictures: look at one second; a click keeps it
  const at = e => { const o = e.target.closest('#sgOver'), d = SONG.d; if (!o || !d?.done || !SONG.s || e.target.closest('h3')) return null; const s = Math.floor(SONG.s(e.clientX - o.getBoundingClientRect().left - 6)); return s >= 0 && s < d.shorts.length ? s : null; };
  const look = s => { if (s === LV.at || songRun()) return; lvAt(s); songMark(LV.at); };
  root.addEventListener('pointermove', e => { if (SONG.d?.done) look(at(e) ?? LV.pin); });
  root.addEventListener('pointerleave', () => SONG.d?.done && look(LV.pin));
  root.addEventListener('pointerdown', e => { const s = at(e); if (s !== null) { LV.pin = LV.pin === s ? null : s; look(LV.pin); } });
  root.addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.id === 'ytLink') $('#sgStart')?.click(); if (e.target.id === 'refName') { if (e.key === 'Enter') { const v = e.target.value; e.target.blur(); refSave(v); } if (e.key === 'Escape') { SONG.naming = false; e.target.blur(); refRow(); } } });
  root.addEventListener('change', e => {
    const t = e.target, v = t.value;
    if (t.id === 'ytLink') { YT.link = v; return; }
    if (t.id === 'refName') return;
    if (t.id === 'ytMute') { settings().ytMute = t.checked; saveUser(); return ytHint(); }
    t.blur();
    if (t.id === 'sgIn') { SONG.src = v; SONG.uid = v.slice(3); SONG.pair = null; }
    if (t.id === 'sgAloud') SONG.aloud = t.checked;
    if (t.id === 'sgPair') SONG.pair = +v;
    if (t.id === 'sgWhat') { SONG.what = v; SONG.picked = { what: v, id: SONG.d?.done && SONG.d.source ? SONG.d.source.id || SONG.d.source.name : null }; if (SONG.d?.done) { SONG.d.what = v; SONG.d.manual = true; } }
    if (t.id === 'sgGenre') { if (v.startsWith('ref:')) SONG.ref = v.slice(4); else if (v === 'example') SONG.ref = null; else { SONG.genre = settings().songStyle = v; SONG.ref = null; saveUser(); } }
    if (t.id === 'sgGoal') { settings().songGoal = v; saveUser(); }
    songTools();
    if (/sgWhat|sgGenre|sgGoal/.test(t.id)) { songBody(); msDraw(); if(MS.set)msPublish().catch(()=>{}); }
  });
}
