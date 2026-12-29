'use strict';
/* PlugShelf – the tab Freq Charts (beta): a frequency map that can be seen, heard and moved.
   Data: analysis-data.js, sounds: analysis-sound.js, the measuring of a song: analysis-song.js. */

const AN = { inst: new Set(['kick', 'bassg', 'mvox']), refs: new Set(['pink']), last: 'mvox', zone: 'mud', eq: { hz: 300, gain: 0, q: 1.4 }, only: false, tilt: 3, sum: false, sound: 'inst', off: false, quiz: null, hover: null, drawn: false };
const anHz = f => (f >= 1000 ? `${+(f / 1000).toFixed(f >= 10000 ? 0 : 1)} kHz` : `${Math.round(f)} Hz`), anShort = f => (f >= 1000 ? `${+(f / 1000).toFixed(1)}k` : `${Math.round(f)}`);
const anRange = (a, b) => (b < 1000 ? `${a}–${b} Hz` : a >= 1000 ? `${+(a / 1000).toFixed(1)}–${+(b / 1000).toFixed(1)} kHz` : `${a} Hz–${+(b / 1000).toFixed(1)} kHz`);
const anNote = f => { const n = Math.round(69 + 12 * Math.log2(f / 440)); return ['C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'A♯', 'B'][((n % 12) + 12) % 12] + (Math.floor(n / 12) - 1); };
const anDb = v => `${v > 0 ? '+' : v < 0 ? '−' : ''}${Math.abs(v).toFixed(Math.abs(v) < 9.95 ? 1 : 0)} dB`;
const anLines = {}, anLine = id => (anLines[id] ||= anSpline(id === 'hits' ? AN_HITS : anInst(id).curve));
const AN_REFS = [['pink', 'Pink noise', '#ff9ecb', () => 0], ['white', 'White noise', '#f4f6f8', f => 3.01 * Math.log2(f / 1000)], ['hits', 'Hit records (average)', '#45e08a', f => anLine('hits')(f)]];
/** The measured song joins the map once there is one. */
const anRefs = () => [...AN_REFS, ...(SONG.d?.done ? [['song', 'Measured song', '#c7ff5e', f => songCurveOf(SONG.d)(f)]] : []), ...refFor('mix').map(r => [r.id, r.name, refColor(r), refCurve(r)])];
const AN_FS = Array.from({ length: 121 }, (_, i) => 20 * 2 ** (i / 12)).filter(f => f <= 20480);
const anSumAt = (f, ids = AN.inst) => 10 * Math.log10([...ids].reduce((p, id) => p + 10 ** (anLine(id)(f) / 10), 1e-9));

/* ---------- a chart over frequency, used by both parts ---------- */

/** Positions for a plot of w × h; level is dB against pink noise, `tilt` how many dB per octave the picture is turned. */
function anScale(w, h, lo, hi, tilt = 3, m = { l: 44, r: 14, t: 58, b: 24 }) {
  const pw = w - m.l - m.r, ph = h - m.t - m.b, L = Math.log2(1000);
  return { w, h, m, pw, ph, lo, hi, tilt,
    x: f => m.l + pw * Math.log2(f / 20) / L, f: px => 20 * 2 ** ((px - m.l) / pw * L),
    raw: d => m.t + ph * (hi - d) / (hi - lo), y: (v, f) => Math.max(m.t, Math.min(m.t + ph, m.t + ph * (hi - v - (tilt - 3.01) * Math.log2(f / 1000)) / (hi - lo))),
    db: py => hi - (py - m.t) / ph * (hi - lo) };
}
const anPath = (s, fn, step = 1) => { let d = ''; for (let px = 0; px <= s.pw; px += step * 4) { const f = Math.min(20000, s.f(s.m.l + px)); d += `${d ? 'L' : 'M'}${(s.m.l + px).toFixed(1)} ${s.y(fn(f), f).toFixed(1)}`; } return d; };
function anGrid(s, { zones = true, notes = true } = {}) {
  // with the named ranges, the grid runs up behind them, so that one sees where each begins and ends
  const { m, pw, ph } = s, b = m.t + ph, up = zones ? 15 : m.t;
  let o = '';
  AN_PARTS.forEach(([n, lo, hi], i) => { const x = s.x(lo), w = s.x(hi) - x; o += `<rect x="${x}" y="${up}" width="${w}" height="${b - up}" class="part p${i % 2}"/><text x="${x + w / 2}" y="${up - 6 + (zones ? 2 : 0)}" class="pn">${w > 52 ? n : ''}</text>`; });
  for (const f of [20, 30, 40, 50, 60, 70, 80, 90, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000, 20000]) {
    const big = /^[125]0*$/.test(f), x = s.x(f);
    o += `<line x1="${x}" x2="${x}" y1="${up}" y2="${b}" class="${big ? 'g big' : 'g'}"/>${big || (pw > 760 && /^[347]0*$/.test(f)) ? `<text x="${x}" y="${b + 13}" class="ax${big ? ' big' : ''}">${anShort(f)}</text>` : ''}`;
  }
  for (let d = Math.ceil(s.lo / 6) * 6; d <= s.hi; d += 6) o += `<line x1="${m.l}" x2="${m.l + pw}" y1="${s.raw(d)}" y2="${s.raw(d)}" class="g${d % 12 ? '' : ' big'}"/>${d % 12 ? '' : `<text x="${m.l - 7}" y="${s.raw(d) + 3}" class="ay">${d > 0 ? '+' : d < 0 ? '−' : ''}${Math.abs(d)}</text>`}`;
  if (notes) for (let n = 1; n <= 10; n++) { const f = anFreq(12 * n + 12); if (f > 20 && f < 20000) o += `<text x="${s.x(f)}" y="${b + 23}" class="nt">C${n}</text>`; }
  if (zones) AN_ZONES.forEach((z, i) => { const x = s.x(z.lo), w = s.x(z.hi) - x, y = 18 + (i % 2) * 19; o += `<g class="zn${AN.zone === z.id && !(AN.quiz && !AN.quiz.gone) ? ' on' : ''}" data-zone="${z.id}" role="button" tabindex="0" aria-label="${z.name}, ${anRange(z.lo, z.hi)}"><title>${esc(`${z.name}: ${anRange(z.lo, z.hi)}`)}</title><path d="M${x} ${y + 8}V${b}H${x + w}V${y + 8}" class="zb"/><rect x="${x}" y="${y}" width="${w}" height="16" rx="3"/><text x="${x + w / 2}" y="${y + 11.5}" ${w < 7 * z.name.length ? 'style="font-size:9.5px"' : ''}>${w > 5.4 * z.name.length ? z.name : z.name.slice(0, Math.max(2, Math.floor(w / 7)))}</text></g>`; });
  return o;
}

/* ---------- the map ---------- */

const anSounding = () => (AN.sound === 'inst' ? [...AN.inst] : [AN.sound]);
/** What is heard, as a curve against pink noise. */
const anHeard = f => (AN.sound === 'inst' && AN.inst.size ? anSumAt(f) : AN.sound === 'white' ? 3.01 * Math.log2(f / 1000) : AN.sound === 'file' ? anLine('hits')(f) : 0);
/** How much louder the EQ makes it, roughly as the ear counts. */
function anMatch(eq) {
  let a = 0, b = 0;
  for (const f of AN_FS) { const p = 10 ** ((anHeard(f) + (f < 100 ? -6 * Math.log2(100 / f) : f > 1500 ? 3 : 0)) / 10); a += p; b += p * 10 ** (anBell(f, eq) / 10); }
  return Math.max(-9, Math.min(12, 10 * Math.log10(b / a)));
}
function anApply() {
  const z = anZone(AN.zone), q = AN.quiz;
  if (q) return AnPlay.shape(q.b && !q.gone ? q.eq : { ...q.eq, gain: 0 }, null, q.b && !q.gone ? anMatch(q.eq) : 0);
  AnPlay.shape(AN.off ? { ...AN.eq, gain: 0 } : AN.eq, AN.only && z ? [z.lo, z.hi] : null, AN.off || AN.only ? 0 : anMatch(AN.eq));
}
async function anPlay(on = true) {
  if (!on) { AnPlay.stop(); return anTools(); }
  if (YT.stage && YT.stage !== 'end') return toast('A video is being measured – these sounds would be heard along', 'err');
  if (AN.sound === 'inst' && !AN.inst.size) AN.sound = 'pink';
  if (AN.sound === 'file' && !AnPlay.file) return $('#anFile')?.click();
  try { await AnPlay.play(anSounding()); } catch { return toast('This Mac gives PlugShelf no sound output.', 'err'); }
  anApply(); anTools(); anSpectrum();
}
/** After a change of the choice: what plays follows. */
function anChanged() { anDraw(); anSide(); if (AnPlay.on) { AN.sound === 'inst' && !AN.inst.size ? anPlay(false) : anPlay(); } else anTools(); }

function anDraw() {
  const box = $('#anChart');
  if (!box || !box.clientWidth) return;
  if (AN.inst.size && !AN.inst.has(AN.last)) AN.last = [...AN.inst].at(-1);
  const z = anZone(AN.zone), q = AN.quiz, hide = q && !q.gone;
  const w = box.clientWidth, h = Math.max(310, Math.min(430, w * .37)), t = AN.tilt;
  // the names of the instruments below stand in the left margin
  const s = AN.scale = anScale(w, h, t === 0 ? -48 : -36, t === 0 ? 24 : 15, t, { l: 124, r: 14, t: 58, b: 24 });
  let o = anGrid(s);
  if (z && !hide) o += `<rect x="${s.x(z.lo)}" y="${s.m.t}" width="${s.x(z.hi) - s.x(z.lo)}" height="${s.ph}" class="zfill"/><line x1="${s.x(z.ex)}" x2="${s.x(z.ex)}" y1="${s.m.t}" y2="${s.m.t + s.ph}" class="zex"/>`;
  const l = [...AN.inst].map(anInst), base = s.m.t + s.ph;
  for (const i of l) { const d = anPath(s, anLine(i.id)); o += `<path d="${d}L${s.m.l + s.pw} ${base}L${s.m.l} ${base}Z" fill="${i.c}" class="cf"/><path d="${d}" stroke="${i.c}" class="cl${AN.last === i.id ? ' on' : ''}" data-inst="${i.id}"/>`; }
  if (AN.sum && l.length > 1) o += `<path d="${anPath(s, f => anSumAt(f))}" class="csum"/>`;
  for (const [id, , c, fn] of anRefs()) if (AN.refs.has(id)) o += `<path d="${anPath(s, fn)}" stroke="${c}" class="cref"/>`;
  if (!q && AN.advice) o += adviceCurves(s, AN.advice);
  if (!hide) {
    const e = q ? q.eq : AN.eq;
    if (AN.only && !q && z) o += `<rect x="${s.m.l}" y="${s.m.t}" width="${s.x(z.lo) - s.m.l}" height="${s.ph}" class="mute"/><rect x="${s.x(z.hi)}" y="${s.m.t}" width="${s.m.l + s.pw - s.x(z.hi)}" height="${s.ph}" class="mute"/>`;
    let d = ''; for (let px = 0; px <= s.pw; px += 4) d += `${d ? 'L' : 'M'}${s.m.l + px} ${s.raw(anBell(s.f(s.m.l + px), e)).toFixed(1)}`;
    o += `<path d="${d}" class="ceq${q || (e.gain && !AN.off) ? '' : ' off'}"/>${q ? '' : `<circle cx="${s.x(e.hz)}" cy="${s.raw(e.gain)}" r="8" class="knob" id="anKnob"/>`}`;
  }
  if (q?.gone && q.at) o += `<line x1="${s.x(q.at)}" x2="${s.x(q.at)}" y1="${s.m.t}" y2="${base}" class="zguess"/>`;
  $('#anSvg').setAttribute('viewBox', `0 0 ${w} ${h}`); $('#anSvg').style.height = $('#anCanvas').style.height = h + 'px';
  $('#anSvg').innerHTML = o + '<g id="anHover"></g>';
  $('#anSvg').classList.toggle('guess', !!hide && q.level === 3);
  $('.anmap').classList.toggle('quiz', !!q);
  anRanges();
  adviceNote(!q && AN.advice);
}
/** Below the map, on the same axis: one row for each chosen instrument, the lowest first. Filled: where it sounds. Dashed: where it often makes trouble. */
function anRanges() {
  const s = AN.scale, el = $('#anRanges'), low = i => Math.min(...i.keys.map(k => (k[2] === 'bad' ? 1e5 : k[0]))), l = [...AN.inst].map(anInst).sort((a, b) => low(a) - low(b));
  if (!l.length) { el.innerHTML = ''; return; }
  const row = 40, many = l.length > 1, end = l.length * row, h = end + (many ? 24 : 0), right = s.m.l + s.pw, z = AN.quiz ? null : anZone(AN.zone);
  let o = '';
  l.forEach((i, n) => { o += `<rect x="0" y="${n * row}" width="${right}" height="${row - 3}" rx="6" class="lane"/>`; });
  for (const f of [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]) o += `<line x1="${s.x(f)}" x2="${s.x(f)}" y1="0" y2="${h}" class="g big"/>`;
  if (z) o += `<rect x="${s.x(z.lo)}" y="0" width="${s.x(z.hi) - s.x(z.lo)}" height="${h}" class="zfill"/>`;
  const bar = (i, j, y) => {
    // where two filled ranges share a part, the second one begins after the first
    const k = i.keys[j], bad = k[2] === 'bad', from = bad ? k[0] : Math.max(k[0], ...i.keys.slice(0, j).filter(o => o[2] !== 'bad' && o[0] <= k[0] && o[1] < k[1]).map(o => o[1])), x = s.x(from), w = Math.max(5, s.x(Math.min(20000, k[1])) - x), long = k[3].split(/[;,–]/)[0].trim(), word = [long, long.split(/ (?:and|on|of|to|when) /)[0]].find(t => w > t.length * 5.6 + 8);
    return `<g class="rk ${k[2]}" data-key="${i.id}.${j}" role="button" tabindex="0" aria-label="${esc(`${i.name}, ${anRange(k[0], k[1])}: ${k[3]}`)}"><title>${esc(`${i.name}, ${anRange(k[0], k[1])}: ${k[3]}`)}</title><rect x="${x + .5}" y="${bad ? y + 20.5 : y + 3}" width="${w - 1}" height="${bad ? 13 : 15}" rx="3" style="--c:${i.c}"/>${word ? `<text x="${x + w / 2}" y="${bad ? y + 30.5 : y + 14}">${esc(word)}</text>` : ''}</g>`;
  };
  l.forEach((i, n) => {
    const y = n * row;
    o += `<g class="rw${AN.last === i.id ? ' on' : ''}" data-who="${i.id}" role="button" tabindex="0" aria-label="${esc(i.name)}"><rect x="0" y="${y}" width="${s.m.l - 4}" height="${row - 3}" rx="6" class="rh"/><rect x="9" y="${y + 13}" width="10" height="10" rx="3" style="fill:${i.c};stroke:none"/><text x="25" y="${y + 22}" class="rn">${esc(i.name)}</text></g>` + i.keys.map((k, j) => bar(i, j, y)).join('');
  });
  // where several are about equally loud
  if (many) {
    o += `<text x="25" y="${end + 13}" class="rn dim">Overlap</text>`;
    let run = null;
    const put = () => { if (run) o += `<rect x="${s.x(run.a)}" y="${end + 5}" width="${s.x(run.b) - s.x(run.a)}" height="8" class="crowd" style="opacity:${Math.min(.95, .25 + .2 * (run.n - 1))}"><title>${esc(`${anRange(Math.round(run.a), Math.round(run.b))}: ${run.n} are about equally loud`)}</title></rect>`; run = null; };
    for (let k = 0; k < AN_FS.length - 1; k++) {
      const v = l.map(x => anLine(x.id)(AN_FS[k])), top = Math.max(...v), n = v.filter(x => x > top - 6 && x > -14).length;
      if (run && run.n !== n) put();
      if (n > 1) run = { a: run ? run.a : AN_FS[k], b: Math.min(20000, AN_FS[k + 1]), n };
    }
    put();
  }
  el.innerHTML = `<svg viewBox="0 0 ${s.w} ${h}" style="height:${h}px">${o}</svg>
    <p class="rleg"><span><i></i>where it sounds, brightest: pitch and body</span><span><i class="bad"></i>often trouble</span>${many ? '<span><i class="crowd"></i>equally loud, they cover each other</span>' : ''}<span>Click a bar to hear it.</span></p>`;
}
/** Pairs of the chosen instruments that share a range. */
function anClashes() {
  const l = [...AN.inst].map(anInst), out = [];
  l.forEach((a, i) => l.slice(i + 1).forEach(b => {
    let best = null, run = null;
    for (const f of AN_FS) { const x = anLine(a.id)(f), y = anLine(b.id)(f); if (Math.min(x, y) > -8 && Math.abs(x - y) < 5) { run = run ? [run[0], f, run[2] + 10 + Math.min(x, y)] : [f, f, 10 + Math.min(x, y)]; if (!best || run[2] > best[2]) best = run; } else run = null; }
    if (best && best[1] / best[0] > 1.25) out.push([a, b, ...best]);
  }));
  return out.sort((a, b) => b[4] - a[4]).slice(0, 3);
}

function anTools() {
  const el = $('#anTools');
  if (!el) return;
  const e = AN.eq, seg = (id, name) => `<button data-sound="${id}" class="${AN.sound === id ? 'on' : ''}">${name}</button>`, q = AN.quiz;
  const wait = AN.sound === 'inst' && AnPlay.on ? [...AN.inst].filter(i => AnPlay.busy.has(i)).length : 0;
  el.innerHTML = `<button class="btn pri" id="anPlay">${AnPlay.on ? '■ Stop' : '▶ Play'}</button>
    <span class="seg">${seg('inst', 'Chosen instruments')}${seg('pink', 'Pink noise')}${seg('white', 'White noise')}${seg('file', esc(AnPlay.file ? AnPlay.file.name.slice(0, 22) : 'My own file…'))}</span>
    ${AN.sound === 'file' && AnPlay.file ? `<input type="range" id="anFrom" min="0" max="${Math.max(0, AnPlay.file.buffer.duration - 5).toFixed(0)}" value="${AnPlay.file.from}" title="Where to start" aria-label="Where to start"><button class="linkbtn" id="anOther">other file</button>` : ''}
    <label class="vol" title="Volume">${svg('<path d="M4 10v4h4l5 4V6L8 10zM16.5 9a4 4 0 0 1 0 6"/>')}<input type="range" id="anVol" min="0" max="1" step=".01" value="${AnPlay.vol}" aria-label="Volume"></label>
    ${wait ? `<span class="hint">Preparing ${wait} sound${wait > 1 ? 's' : ''}…</span>` : ''}<span class="grow"></span>
    ${q ? '' : `<span class="eqv"><b>EQ</b> <label><input id="anEqHz" value="${Math.round(e.hz)}" size="5" inputmode="numeric" aria-label="Frequency in hertz"> Hz</label> <label><input id="anEqDb" value="${e.gain.toFixed(1).replace('-', '−')}" size="4" aria-label="Gain in dB"> dB</label> <label>Q <input id="anEqQ" value="${e.q.toFixed(1)}" size="3" aria-label="Width (Q)"></label></span>
    <span style="display:inline-flex;gap:8px"><button class="btn sm${AN.off ? '' : ' on'}" id="anOff" title="Compare with and without the EQ. Both are matched in loudness.">${AN.off ? 'EQ off' : 'EQ on'}</button><button class="btn sm" id="anFlat" ${e.gain || AN.only ? '' : 'disabled'}>Reset</button></span>`}`;
}

function anSide() {
  const el = $('#anSide');
  if (!el) return;
  if (AN.quiz) { el.innerHTML = anQuizBox(); return; }
  const z = anZone(AN.zone), i = AN.inst.has(AN.last) ? anInst(AN.last) : null, l = [...AN.inst].map(anInst);
  const now = !AN.eq.gain && !AN.only ? 'flat' : AN.only ? 'only' : Math.abs(Math.log2(AN.eq.hz / (z?.ex || 1))) < .05 ? (AN.eq.gain > 0 ? 'much' : 'little') : '', b = (id, t) => `<button data-hear="${id}" class="${now === id ? 'on' : ''}">${t}</button>`;
  const clash = anClashes(), keys = bad => i.keys.map((k, j) => ((k[2] === 'bad') === bad ? `<button data-key="${i.id}.${j}"><b>${anRange(k[0], k[1])}</b><span>${esc(k[3])}</span></button>` : '')).join('');
  el.innerHTML = `${z ? `<div class="box anz"><header><h2>${z.name}</h2><span>${anRange(z.lo, z.hi)}</span>${anInfoBtn('zone', `Where the numbers for ${z.name} come from`)}</header>
      <div class="seg">${b('flat', 'As it is')}${b('much', 'Too much')}${b('little', 'Too little')}${b('only', 'Only this')}</div>
      <dl><dt>Too much</dt><dd>${esc(z.much)}</dd><dt>Too little</dt><dd>${esc(z.little)}</dd><dt>What helps</dt><dd>${esc(z.tip)}</dd></dl></div>` : ''}
    ${i ? `<div class="box anz"><header><em style="background:${i.c}"></em>${l.length > 1 ? `<select id="anWho" aria-label="Instrument">${l.map(x => `<option value="${x.id}" ${x === i ? 'selected' : ''}>${esc(x.name)}</option>`).join('')}</select>` : `<h2>${esc(i.name)}</h2>`}${anInfoBtn('inst', `Where the numbers for ${i.name} come from`)}</header>
      ${keys(false) ? `<h4><i style="--c:${i.c}"></i>Where it sounds</h4><div class="kl">${keys(false)}</div>` : ''}${keys(true) ? `<h4><i class="bad"></i>Often trouble</h4><div class="kl">${keys(true)}</div>` : ''}</div>`
      : '<div class="box anz"><header><h2>Instruments</h2></header><p>Choose instruments above to see and hear where they live.</p></div>'}
    <div class="box anz"><header><h2>Who is in whose way</h2></header>${clash.length ? `<p>Give this range to one of them and cut the other by 2–3 dB. Click to hear it alone.</p><div class="kl">${clash.map(([a, c, lo, hi], n) => `<button data-clash="${n}"><b>${anRange(Math.round(lo), Math.round(hi))}</b><span class="two"><i style="--c:${a.c}"></i>${esc(a.name)} <i style="--c:${c.c}"></i>${esc(c.name)}</span></button>`).join('')}</div>` : `<p>${AN.inst.size > 1 ? 'These instruments leave each other room.' : 'Choose two or more instruments to see where they overlap.'}</p>`}</div>`;
  AN.clash = clash;
}

/* ---------- where the numbers come from: a window behind every (i) ---------- */

const anInfoBtn = (id, label) => `<button class="ibtn" data-info="${id}" aria-label="${esc(label)}" title="Where the numbers come from">i</button>`;
const anLink = (id, text) => `<a href="${esc(AN_SRC[id][1])}" target="_blank" title="${esc(AN_SRC[id][0])}">${esc(text || AN_SRC[id][0].replace(/^Home Recording For |, from The Mixing.*$/g, ''))}</a>`;
function anInfo(what) {
  const z = anZone(AN.zone), i = anInst(AN.last), rows = l => `<table>${l.map(([id, n]) => `<tr><td>${anLink(id)}</td><td${(n || '').length < 26 ? ' class="nw"' : ''}>${esc(n || '')}</td></tr>`).join('')}</table>`;
  const none = i && i.keys.some(k => !k[4]), named = i ? new Set(i.keys.flatMap(k => Object.keys(k[4] || {}))) : new Set(), rest = i ? i.src.filter(s => !named.has(s)) : [];
  const [title, text] = what === 'zone' ? [`${z.name}: ${anRange(z.lo, z.hi)}`, `<p>Every guide draws the line a little differently. PlugShelf takes the part most of them share.</p>${rows(z.src.map(([id, n]) => [id, /^[\d–\s]+$/.test(n || '') ? `${n} Hz` : n]))}`]
    : what === 'inst' ? [i.name, `<p>${i.est ? esc(i.est) : 'Typical ranges from mixing guides, no measurements. Where they disagree, each keeps its own number.'}</p>
      ${i.keys.map(k => (k[4] ? `<h4>${anRange(k[0], k[1])} <span>${esc(k[3])}</span></h4>${rows(Object.entries(k[4]))}` : '')).join('')}
      ${none ? `<h4>Without a number of its own <span>drawn from general advice</span></h4><p>${i.keys.filter(k => !k[4]).map(k => `${anRange(k[0], k[1])}: ${esc(k[3])}`).join('<br>')}</p>` : ''}
      ${rest.length ? `<h4>Also read</h4><p>${rest.map(s => anLink(s)).join('<br>')}</p>` : ''}`]
    : what === 'lines' ? ['Lines to compare with', `<p><b>Pink noise</b> carries the same energy in every octave and is a good first guide for a full mix.</p><p><b>Hit records</b> are darker: the average of 772 number-one hits falls about 5 dB per octave between 100 and 4000 Hz, pink noise 3 (${anLink('hits', 'Pestana et al., AES 2013')}).</p><p><b>White noise</b> is no goal for music, it is far too bright.</p><p><b>Tilt</b> turns the picture: with <i>Pink noise is level</i> a balanced mix looks flat.</p>`]
    : ['About the map', `<p>The curves are examples drawn from mixing literature, no measurements. Every recording is different: trust your ears.</p><p>The singers and instruments you hear are real recordings (<a href="https://github.com/UlrichLab/PlugShelf/blob/main/web/sounds/CREDITS.md" target="_blank">who plays</a>), the synthesizers are calculated.</p>`];
  const m = $('#modal'), from = document.activeElement?.closest?.('[data-info]')?.dataset.info, done = () => { m.hidden = true; m.innerHTML = ''; m.onkeydown = null; $(`[data-info="${from}"]`)?.focus(); };
  m.innerHTML = `<div class="dlg aninfo" role="dialog" aria-modal="true" aria-label="${esc(title)}"><h3>${esc(title)}</h3><div class="scroll" tabindex="0">${text}</div><div class="btns"><button class="btn pri" data-no>Close</button></div></div>`;
  m.hidden = false;
  $('[data-no]', m).onclick = done; m.onclick = e => { if (e.target === m) done(); }; m.onkeydown = e => { if (e.key === 'Escape') { e.stopPropagation(); done(); } };
  $('[data-no]', m).focus();
}

function anPicker() {
  const chip = i => `<button class="ichip${AN.inst.has(i.id) ? ' on' : ''}" data-pick="${i.id}" style="--c:${i.c}" aria-pressed="${AN.inst.has(i.id)}"><em></em>${esc(i.name)}</button>`;
  $('#anPick').innerHTML = `<div class="phead"><h2>Choose instruments</h2><p>They appear in the map and in the rows above.</p><span class="grow"></span>${AN.inst.size ? '<button class="linkbtn" data-set="none">Clear all</button>' : ''}</div>
    <div class="psets"><span>Ready sets</span>${AN_SETS.map(([n, l], k) => `<button class="ichip set${l.length === AN.inst.size && l.every(x => AN.inst.has(x)) ? ' on' : ''}" data-set="${k}">${esc(n)}</button>`).join('')}</div>
    <div class="pgrid">${AN_GROUPS.map(([g, n]) => `<div class="pgroup"><h3>${esc(n)}</h3><div>${AN_INST.filter(i => i.g === g).map(chip).join('')}</div></div>`).join('')}</div>
    <div class="psets lines"><span>Compare with</span>${anRefs().map(([id, n, c]) => `<button class="ichip${AN.refs.has(id) ? ' on' : ''}" data-ref="${id}" style="--c:${c}" aria-pressed="${AN.refs.has(id)}"><em></em>${esc(n)}</button>`).join('')}${anInfoBtn('lines', 'About the lines to compare with')}
      <span class="grow"></span><label class="check"><input type="checkbox" id="anSum" ${AN.sum ? 'checked' : ''}> All together as one line</label><label class="slope">Tilt <select id="anTilt"><option value="3" ${AN.tilt === 3 ? 'selected' : ''}>Pink noise is level</option><option value="4.5" ${AN.tilt === 4.5 ? 'selected' : ''}>4.5 dB per octave</option><option value="0" ${AN.tilt === 0 ? 'selected' : ''}>As measured (0 dB)</option></select></label></div>`;
}

function renderFreq() {
  if (!AN.drawn) {
    AN.drawn = true;
    $('#freq').innerHTML = `<header class="anhead"><div><h1>Frequency Charts <span class="beta">Beta phase</span></h1><p>See and hear where sounds live, and train your ears.</p></div></header>
      <section class="hpanel anmap"><header><div><h2>Frequency map</h2><p>Click a range such as Mud or Presence to hear it. Drag the white point to move the EQ. ${anInfoBtn('map', 'About the map')}</p></div><button class="btn" id="anQuiz">Train your ears</button></header>
        <div class="antools" id="anTools"></div><input type="file" id="anFile" accept="audio/*" hidden>
        <div id="anChart"><canvas id="anCanvas"></canvas><svg id="anSvg"></svg></div><div id="anRanges"></div>
        <div id="anPick"></div><div id="anSide"></div></section>`;
    bindAnalysis();
    let sized = 0;
    new ResizeObserver(() => { cancelAnimationFrame(sized); sized = requestAnimationFrame(() => { if (S.view === 'freq') anDraw(); }); }).observe($('#anChart'));
  }
  anPicker(); anTools(); anDraw(); anSide();
}
function renderAnalysis() {
  if (!$('#anSong')) {
    $('#analysis').innerHTML = `<header class="anhead"><div><h1>Analysis <span class="beta">Beta phase</span></h1><p>Let PlugShelf listen to a song, see how it is built and compare it.</p></div></header><section class="hpanel" id="anSong"></section>`;
    let sized = 0;
    new ResizeObserver(() => { cancelAnimationFrame(sized); sized = requestAnimationFrame(() => { if (S.view === 'analysis' && SONG.wide !== $('#anSong').clientWidth) { SONG.wide = $('#anSong').clientWidth; anSongDraw(); lvDraw(); } }); }).observe($('#anSong'));
  }
  anSongShow();
  azDraw(); if (!azState) azCall();
  azSend();
}

/* ---------- what is playing, live behind the curves ---------- */

function anSpectrum() {
  const c = $('#anCanvas'), hidden = () => AN.quiz && !AN.quiz.gone;
  if (!c || anSpectrum.on) return;
  anSpectrum.on = true;
  const step = () => {
    const s = AN.scale, g = c.getContext('2d'), k = devicePixelRatio || 1;
    if (!AnPlay.on || S.view !== 'freq' || document.hidden) { anSpectrum.on = false; g.clearRect(0, 0, c.width, c.height); return; }
    if (c.width !== Math.round(s.w * k) || c.height !== Math.round(s.h * k)) { c.width = Math.round(s.w * k); c.height = Math.round(s.h * k); }
    g.setTransform(k, 0, 0, k, 0, 0); g.clearRect(0, 0, s.w, s.h);
    if (!hidden()) {
      const m = AnPlay.meter, n = m.frequencyBinCount, d = anSpectrum.buf ||= new Float32Array(n), hz = AnPlay.ctx.sampleRate / 2 / n, per = [];
      m.getFloatFrequencyData(d);
      g.beginPath(); g.moveTo(s.m.l, s.m.t + s.ph);
      for (let px = 0; px <= s.pw; px += 3) {
        // about a sixth of an octave wide, as power per hertz
        const f = s.f(s.m.l + px), a = Math.max(1, Math.floor(f / 1.06 / hz)), b = Math.min(n - 1, Math.max(a, Math.ceil(f * 1.06 / hz)));
        let p = 0; for (let i = a; i <= b; i++) p += 10 ** (d[i] / 10);
        per.push([s.m.l + px, 10 * Math.log10(p / (b - a + 1) + 1e-14) + 3.01 * Math.log2(f / 1000), f]);
      }
      // the picture is about the shape: the middle of the loud part sits where the curves are
      const loud = per.map(x => x[1]).sort((a, b) => b - a), ref = loud[Math.floor(loud.length * .15)], want = AN.sound === 'inst' ? 1 : AN.sound === 'white' ? 9 : 2;
      anSpectrum.lift = anSpectrum.lift === undefined ? want - ref : anSpectrum.lift + (want - ref - anSpectrum.lift) * .03;
      for (const [x, v, f] of per) g.lineTo(x, s.y(v + anSpectrum.lift, f));
      g.lineTo(s.m.l + s.pw, s.m.t + s.ph); g.closePath();
      g.fillStyle = 'rgba(236,238,241,.13)'; g.fill(); g.strokeStyle = 'rgba(236,238,241,.32)'; g.lineWidth = 1; g.stroke();
    }
    requestAnimationFrame(step);
  };
  anSpectrum.lift = undefined;
  requestAnimationFrame(step);
}

function anHoverAt(px, py) {
  const s = AN.scale, el = $('#anHover');
  if (!el || !s) return;
  if (px < s.m.l || px > s.m.l + s.pw || py < s.m.t || py > s.m.t + s.ph) { el.innerHTML = ''; return; }
  const f = s.f(px), q = AN.quiz && !AN.quiz.gone, z = AN_ZONES.filter(z => f >= z.lo && f <= z.hi).map(z => z.name).join(', ');
  const l = q ? [] : [...AN.inst].map(anInst).map(i => [i.name, i.c, anLine(i.id)(f)]).filter(x => x[2] > -24).sort((a, b) => b[2] - a[2]).slice(0, 6);
  const w = 148, h = 22 + (z && !q ? 14 : 0) + l.length * 14, x = px + w + 16 > s.m.l + s.pw ? px - w - 10 : px + 10, y = Math.min(py, s.m.t + s.ph - h - 4);
  el.innerHTML = `<line x1="${px}" x2="${px}" y1="${s.m.t}" y2="${s.m.t + s.ph}" class="hl"/><rect x="${x}" y="${y}" width="${w}" height="${h}" rx="6" class="hb"/><text x="${x + 9}" y="${y + 15}" class="ht">${anHz(f)}${f < 5000 ? ` · ${anNote(f)}` : ''}</text>${z && !q ? `<text x="${x + 9}" y="${y + 29}" class="hz">${z}</text>` : ''}${l.map(([n, c, v], k) => `<text x="${x + 9}" y="${y + (z ? 43 : 29) + k * 14}" style="fill:${c}" class="hi">${esc(n)}</text><text x="${x + w - 9}" y="${y + (z ? 43 : 29) + k * 14}" class="hv">${anDb(v)}</text>`).join('')}`;
}

/* ---------- ear training ---------- */

const AN_LEVELS = [['1', 'What is wrong?', 'Four answers, a clear change'], ['2', 'Every range', 'Six answers, a smaller change'], ['3', 'Find the frequency', 'Click into the map, a third of an octave counts']];
const anEars = () => (settings().ears ||= { right: 0, total: 0, by: {} });
function anQuizNew(level = AN.quiz?.level || 1) {
  // only where the chosen sound has something to change
  const ok = AN_ZONES.filter(z => z.id !== 'rumble' && z.id !== 'air' && anHeard(z.ex) > -13), pick = l => l[Math.floor(Math.random() * l.length)];
  if (ok.length < 4) { AN.sound = 'pink'; if (AnPlay.on) anPlay(); return anQuizNew(level); }
  const before = AN.quiz?.zone, up = Math.random() < .6, run = AN.quiz?.run || 0;
  if (level === 3) { const lo = 70, hi = 11000; let f; do f = lo * (hi / lo) ** Math.random(); while (anHeard(f) < -13); AN.quiz = { level, eq: { hz: f, gain: up ? 10 : -14, q: 1.6 }, b: true, run }; }
  else {
    const n = level === 1 ? 4 : 6, far = (a, b) => Math.abs(Math.log2(a.ex / b.ex)) > (level === 1 ? .95 : .35);
    const z = pick(ok.filter(x => x.id !== before)), l = [z];
    for (const x of [...ok].sort(() => Math.random() - .5)) if (l.length < n && l.every(y => y === x ? false : far(x, y))) l.push(x);
    AN.quiz = { level, zone: z.id, up, eq: { hz: z.ex, gain: level === 1 ? (up ? 12 : -18) : up ? 7 : -11, q: level === 1 ? 1 : 1.4 }, list: l.sort((a, b) => a.ex - b.ex).map(x => x.id), b: true, run };
  }
  anDraw(); anSide(); anPlay();
}
function anQuizAnswer(id, f) {
  const q = AN.quiz;
  if (!q || q.gone) return;
  const off = f ? Math.log2(f / q.eq.hz) : 0, right = f ? Math.abs(off) <= 1 / 3 : id === q.zone, e = anEars();
  const z = q.zone || AN_ZONES.reduce((a, b) => (Math.abs(Math.log2(b.ex / q.eq.hz)) < Math.abs(Math.log2(a.ex / q.eq.hz)) ? b : a)).id, by = (e.by[z] ||= [0, 0]);
  e.total++; by[1]++; if (right) { e.right++; by[0]++; }
  saveUser();
  Object.assign(q, { gone: true, right, id, at: f, off, run: right ? q.run + 1 : 0, b: true });
  if (q.zone) AN.zone = q.zone;
  anDraw(); anSide(); anApply(); anSpectrum();
}
function anQuizBox() {
  const q = AN.quiz, e = anEars(), z = q.zone && anZone(q.zone), say = x => (q.up ? x.much : x.little).split(/[,–]/)[0].trim();
  const weak = Object.entries(e.by).filter(([k, v]) => v[1] >= 4 && anZone(k)).sort((a, b) => a[1][0] / a[1][1] - b[1][0] / b[1][1])[0];
  const word = q.eq.gain > 0 ? 'boosted' : 'cut';
  return `<div class="box anq"><h2>Train your ears <span>${e.total ? `${e.right} of ${e.total} right` : ''}${q.run > 1 ? ` · ${q.run} in a row` : ''}</span></h2>
    <div class="seg">${AN_LEVELS.map(([n, t, d]) => `<button data-level="${n}" class="${q.level === +n ? 'on' : ''}" title="${d}">${n} · ${t}</button>`).join('')}</div>
    <p>${q.level === 3 ? `PlugShelf has ${word} one place by ${Math.abs(q.eq.gain)} dB. Compare, then click into the map where you hear it.` : `PlugShelf has ${q.up ? 'boosted' : 'cut'} one range. Compare both versions: which one is it?`}</p>
    <div class="btns ab"><button class="btn${q.b ? '' : ' on'}" data-ab="0">Original</button><button class="btn${q.b ? ' on' : ''}" data-ab="1">Changed</button><span class="hint">or press the space bar</span></div>
    ${q.level < 3 ? `<div class="answers">${q.list.map(id => { const x = anZone(id); return `<button class="btn${q.gone && id === q.zone ? ' good' : q.gone && id === q.id ? ' bad' : ''}" data-answer="${id}" ${q.gone ? 'disabled' : ''}><b>${q.up ? 'Too much' : 'Too little'} ${esc(x.name.toLowerCase())}</b><span>${anHz(x.ex)} · ${esc(say(x).toLowerCase())}</span></button>`; }).join('')}</div>` : ''}
    ${q.gone ? `<p class="verdict ${q.right ? 'good' : 'bad'}"><b>${q.right ? 'Right.' : 'Not quite.'}</b> ${z ? `It was ${esc(z.name.toLowerCase())}: ${anDb(q.eq.gain)} at ${anHz(q.eq.hz)}. ${esc(z.tip)}` : `It was ${anHz(q.eq.hz)}, ${anDb(q.eq.gain)}. You clicked ${anHz(q.at)}, ${Math.abs(q.off).toFixed(1)} octaves ${q.off > 0 ? 'above' : 'below'}.`}</p>` : ''}
    <div class="btns"><button class="btn${q.gone ? ' pri' : ''}" id="anNext">${q.gone ? 'Next' : 'Skip'}</button><button class="btn" id="anQuit">Back to the map</button></div>
    ${weak && weak[1][0] / weak[1][1] < .7 ? `<p class="hint">You miss ${esc(anZone(weak[0]).name.toLowerCase())} most often (${weak[1][0]} of ${weak[1][1]}). Go back to the map and listen to it a few times.</p>` : ''}
    <p class="hint">Pink noise is the easiest sound to start with. The changed version is matched in loudness, so listen to the colour and not to the volume.</p></div>`;
}
function anQuizEnd() { AN.quiz = null; AN.eq.gain = 0; AN.only = false; anApply(); anDraw(); anSide(); anTools(); }

/* ---------- events ---------- */

function anHear(what) {
  const z = anZone(AN.zone);
  AN.only = what === 'only'; AN.off = false;
  AN.eq = { hz: z.ex, gain: what === 'much' ? 9 : what === 'little' ? -14 : 0, q: 1.4 };
  anPlayNow();
}
/** Everything that asks to be heard starts the sound. */
function anPlayNow() { anApply(); anDraw(); anSide(); AnPlay.on ? anTools() : anPlay(); }
function anKey(id) {
  const [i, j] = id.split('.'), k = anInst(i).keys[+j], mid = Math.sqrt(k[0] * k[1]);
  AN.last = i; AN.sound = 'inst'; AN.only = false; AN.off = false; AN.eq = { hz: mid, gain: 9, q: Math.max(.5, Math.min(4, 1.4 / Math.log2(k[1] / k[0]))) };
  AN.zone = AN_ZONES.reduce((a, b) => (Math.abs(Math.log2(b.ex / mid)) < Math.abs(Math.log2(a.ex / mid)) ? b : a)).id;
  anPlay(); anDraw(); anSide();
}
function bindAnalysis() {
  const root = $('#freq'), sv = $('#anSvg'), pos = e => { const r = sv.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
  AnPlay.changed = () => S.view === 'freq' && anTools();
  root.addEventListener('click', async e => {
    const t = e.target.closest('[data-zone],[data-key],[data-pick],[data-ref],[data-set],[data-sound],[data-hear],[data-clash],[data-level],[data-ab],[data-answer],[data-info],[data-who],button[id]');
    if (!t) return;
    const d = t.dataset;
    if (d.zone) { if (AN.quiz && !AN.quiz.gone) { if (AN.quiz.list?.includes(d.zone)) anQuizAnswer(d.zone); return; } if (AN.quiz) return; AN.zone = d.zone; return anHear('much'); }
    if (d.info) return anInfo(d.info);
    if (d.who) { if (AN.quiz) return; AN.last = d.who; anDraw(); return anSide(); }
    if (d.key) return AN.quiz ? null : anKey(d.key);
    if (d.pick) { if (AN.inst.has(d.pick)) AN.inst.delete(d.pick); else { AN.inst.add(d.pick); AN.last = d.pick; } if (AN.sound !== 'file') AN.sound = 'inst'; anPicker(); return anChanged(); }
    if (d.ref) { AN.refs.has(d.ref) ? AN.refs.delete(d.ref) : AN.refs.add(d.ref); anPicker(); return anDraw(); }
    if (d.set) { const l = d.set === 'none' ? [] : AN_SETS[+d.set][1]; AN.inst = new Set(l); AN.last = l[0]; AN.sum = l.length > 2; if (l.length) AN.sound = 'inst'; anPicker(); return anChanged(); }
    if (d.sound) { AN.sound = d.sound; if (d.sound === 'file' && !AnPlay.file) return $('#anFile').click(); return AnPlay.on || d.sound === 'file' ? anPlay() : anTools(); }
    if (d.hear) return anHear(d.hear);
    if (d.clash) { const [a, b, lo, hi] = AN.clash[+d.clash], m = Math.sqrt(lo * hi); AN.sound = 'inst'; AN.off = false; AN.only = false; AN.eq = { hz: m, gain: 0, q: 1.4 }; AN.last = a.id; AN.zone = AN_ZONES.reduce((x, y) => (Math.abs(Math.log2(y.ex / m)) < Math.abs(Math.log2(x.ex / m)) ? y : x)).id; AN.only = true; return anPlayNow(); }
    if (d.level) return anQuizNew(+d.level);
    if (d.ab) { AN.quiz.b = d.ab === '1'; if (!AnPlay.on) await anPlay(); anApply(); return anSide(); }
    if (d.answer) return anQuizAnswer(d.answer);
    if (t.id === 'anPlay') return anPlay(!AnPlay.on);
    if (t.id === 'anOff') { AN.off = !AN.off; anApply(); anDraw(); return anTools(); }
    if (t.id === 'anFlat') return AN.eq.gain = 0, AN.only = false, anApply(), anDraw(), anSide(), anTools();
    if (t.id === 'anQuiz') return AN.quiz ? anQuizEnd() : ($('#anSide').scrollIntoView({ block: 'nearest' }), anQuizNew(1));
    if (t.id === 'anNext') return anQuizNew();
    if (t.id === 'anQuit') return anQuizEnd();
    if (t.id === 'anOther') return $('#anFile').click();
  });
  root.addEventListener('keydown', e => {
    if ((e.key === 'Enter' || e.key === ' ') && e.target.matches?.('g[data-zone],g[data-key],g[data-who]')) { e.preventDefault(); e.stopPropagation(); e.target.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
    if (e.key === 'Enter' && /^anEq/.test(e.target.id)) e.target.blur();
  });
  root.addEventListener('input', e => {
    if (e.target.id === 'anVol') AnPlay.volume(+e.target.value);
  });
  root.addEventListener('change', async e => {
    const t = e.target, num = v => parseFloat(String(v).replace('−', '-').replace(',', '.'));
    if (t.id === 'anWho') { AN.last = t.value; anDraw(); anSide(); return $('#anWho')?.focus(); }
    if (t.id === 'anTilt') { AN.tilt = +t.value; return anDraw(); }
    if (t.id === 'anSum') { AN.sum = t.checked; return anDraw(); }
    if (t.id === 'anFrom') { AnPlay.file.from = +t.value; if (AnPlay.on) { AnPlay.stop(); await anPlay(); } return; }
    if (/^anEq/.test(t.id)) {
      const v = num(t.value), k = t.id.slice(4);
      if (isFinite(v)) { if (k === 'Hz') AN.eq.hz = Math.max(20, Math.min(20000, v)); if (k === 'Db') AN.eq.gain = Math.max(-18, Math.min(15, v)); if (k === 'Q') AN.eq.q = Math.max(.3, Math.min(12, v)); AN.only = false; }
      anApply(); anDraw(); anSide(); return anTools();
    }
    if (t.id === 'anFile' && t.files[0]) {
      const f = t.files[0]; t.value = '';
      if (f.size > 400e6) return toast('This file is too big to play here (over 400 MB).', 'err');
      try { await AnPlay.open(f); AN.sound = 'file'; anPlay(); } catch { toast('This file cannot be played. WAV, AIFF, MP3, M4A and FLAC work.', 'err'); anTools(); }
    }
  });
  // the EQ point: grab it anywhere in the plot
  let drag = false;
  sv.addEventListener('pointerdown', e => {
    const [x, y] = pos(e), s = AN.scale;
    if (e.button || e.target.closest('[data-zone]') || x < s.m.l || x > s.m.l + s.pw || y < s.m.t || y > s.m.t + s.ph) return;
    if (AN.quiz) { if (AN.quiz.level === 3) anQuizAnswer(null, s.f(x)); return; }
    drag = true; AN.only = false; AN.off = false; sv.setPointerCapture(e.pointerId); move(x, y); if (!AnPlay.on) anPlay();
  });
  const move = (x, y) => { const s = AN.scale, g = s.db(y); AN.eq.hz = Math.max(20, Math.min(20000, s.f(x))); AN.eq.gain = Math.abs(g) < .7 ? 0 : Math.max(-18, Math.min(15, g)); anApply(); anDraw(); anTools(); };
  sv.addEventListener('pointermove', e => { const [x, y] = pos(e); if (drag) move(x, y); anHoverAt(x, y); });
  sv.addEventListener('pointerleave', () => { if ($('#anHover')) $('#anHover').innerHTML = ''; });
  for (const n of ['pointerup', 'pointercancel']) sv.addEventListener(n, () => { if (drag) { drag = false; anSide(); } });
  sv.addEventListener('dblclick', e => { if (AN.quiz || e.target.closest('[data-zone]')) return; AN.eq.gain = 0; anApply(); anDraw(); anSide(); anTools(); });
  sv.addEventListener('wheel', e => {
    const [x, y] = pos(e), s = AN.scale;
    if (AN.quiz || Math.hypot(x - s.x(AN.eq.hz), y - s.raw(AN.eq.gain)) > 36) return;      // elsewhere the page scrolls
    e.preventDefault(); AN.eq.q = Math.max(.3, Math.min(12, AN.eq.q * Math.exp(-e.deltaY / 300))); anApply(); anDraw(); anTools();
  }, { passive: false });
}
/** Leaving the tab: silence. */
function anLeave() { if (AnPlay.on) { AnPlay.stop(); anTools(); } }
/** Space plays, or changes between the two versions while training. */
function anSpace() { if (AN.quiz) { AN.quiz.b = !AN.quiz.b; if (!AnPlay.on) anPlay(); anApply(); anSide(); } else anPlay(!AnPlay.on); }
