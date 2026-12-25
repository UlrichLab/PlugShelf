'use strict';
/* PlugShelf – Analysis over Live's browser. The same measurement as in the window, told with symbols: what, from where, Start.
   While it listens only the pictures are there; afterwards the answers come first and open on a click. */

const DA_ICON = {
  own: '<path d="M9 18V6l10-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="16.5" cy="16" r="2.5"/>',
  ref: '<path d="m12 4 2.4 5 5.6.7-4.1 3.8 1.1 5.5-5-2.8-5 2.8 1.1-5.5L4 9.7 9.6 9z"/>',
  live: '<path d="M4 6v12M8 6v12M12 6v12M16 6h5M16 10h5M16 14h5M16 18h5"/>',
  file: '<path d="M6 3h8l4 4v14H6zM14 3v4h4"/><path d="M9 14v2M12 11.5v7M15 13.5v3"/>',
  in: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v3"/>',
  yt: '<rect x="3" y="6" width="18" height="12" rx="3"/><path d="m10.5 9.5 4 2.5-4 2.5z" fill="currentColor"/>',
  mac: '<path d="M4 10v4h3l5 4V6l-5 4zM15.5 9a4 4 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11"/>',
};
const DA_NAMES = { own: 'My song', ref: 'Reference song', live: 'Ableton Live', file: 'Audio file', in: 'Sound card', yt: 'YouTube', mac: 'Any app' };
const DA_STEPS = {
  live: ['Press Start', 'Play your song in Live'], in: ['Press Start', 'Play your song'], file: ['Drop a song', 'Measured in seconds'],
  yt: ['Paste a link', 'The video plays once'], mac: ['Press Start', 'Play the song in any app'],
};
const daDone = () => !!SONG.d?.done && !songRun() && SONG.st.state !== 'error';

/** How a result looks, drawn faintly behind the Start button: bars of a song and the line it is compared with. */
const daGhost = (() => {
  const n = 46, h = i => 26 + 46 * Math.exp(-(((i - 8) / 7) ** 2)) + 22 * Math.exp(-(((i - 24) / 12) ** 2)) + 9 * Math.sin(i * 2.300) + 5 * Math.sin(i * 5.100) - i * .35;
  const bars = Array.from({ length: n }, (_, i) => `<rect x="${i * 10 + 1}" y="${(110 - h(i)).toFixed(1)}" width="7" height="${h(i).toFixed(1)}"/>`).join('');
  const line = Array.from({ length: 24 }, (_, i) => `${i * 20},${(64 - 34 * Math.exp(-(((i - 5) / 5) ** 2)) + i * .9).toFixed(1)}`).join(' ');
  return `<svg viewBox="0 0 460 110" preserveAspectRatio="none" aria-hidden="true">${bars}<polyline points="${line}"/></svg>`;
})();

function daSelects() {
  const o = (v, l, c) => `<option value="${esc(v)}" ${v === c ? 'selected' : ''}>${esc(l)}</option>`, mix = SONG.what === 'mix', prof = refFor(SONG.what), use = refNow(SONG.what), ref = daDone() && !SONG.setup ? songIsRef() : SONG.who === 'ref';
  const what = `<label>What is playing<select id="sgWhat">${o('mix', 'A whole song', SONG.what)}${AN_GROUPS.map(([g, n]) => `<optgroup label="${n}">${AN_INST.filter(i => i.g === g).map(i => o(i.id, i.name, SONG.what)).join('')}</optgroup>`).join('')}</select></label>`;
  if (ref) return `<div class="daset one">${what}</div>`;
  return `<div class="daset">${what}<label>Where it goes<select id="sgGoal">${GOALS.map(g => o(g.id, g.name, goalSet().id)).join('')}</select></label>
    ${mix || prof.length ? `<label>Compare with<select id="sgGenre">${mix ? `<optgroup label="Style">${AN_GENRES.map(([id, n]) => o(id, n, use ? '' : SONG.genre)).join('')}</optgroup>` : o('example', 'Example curve', use ? '' : 'example')}${prof.length ? `<optgroup label="My references">${prof.map(r => o('ref:' + r.id, r.name, use ? 'ref:' + SONG.ref : '')).join('')}</optgroup>` : ''}</select></label>` : ''}</div>`;
}
function daTools() {
  const el = $('#sgTools'), go = $('#sgGo'), at = document.activeElement, root = $('#anSong');
  if (!el || at?.tagName === 'SELECT' && (el.contains(at) || go.contains(at))) return;
  const run = songRun(), keep = at?.id, d = SONG.d, s = SONG.sources, from = songFrom(), ref = SONG.who === 'ref';
  if (run) SONG.setup = false;
  const setup = !run && (!daDone() || !!SONG.setup);
  root.classList.toggle('dasetup', setup); root.classList.toggle('darun', run); el.classList.toggle('run', run);
  if (run) {
    const wait = SONG.st.state === 'waiting', name = SONG_FROM[SONG.who].find(f => f[0] === from)?.[0];
    el.innerHTML = `<div class="dabar"><i class="dadot${wait ? ' wait' : ''}"></i><b>${wait ? (from === 'live' ? 'Now press play in Live' : from === 'yt' ? 'The video is starting' : from === 'file' ? 'Reading the song' : 'Now play the song') : 'Listening'}</b><small>${esc(DA_NAMES[name] || '')}</small><span class="grow"></span><button class="btn pri" id="sgStop">■ ${wait ? 'Cancel' : 'Finish'}</button></div>`;
    go.innerHTML = '';
  } else if (!setup) {
    const saved = refAll().some(r => r.run === d.run && r.at === d.at);
    el.innerHTML = `<div class="dabar">${svg(DA_ICON[songIsRef() ? 'ref' : 'own'])}<b>${esc(d.label || DA_NAMES[songIsRef() ? 'ref' : 'own'])}</b><small>${songTime(d.seconds || 0)}</small><span class="grow"></span>${saved ? '<small>Saved as reference</small>' : `<button class="btn${songIsRef() ? ' pri' : ''}" data-keepref title="Compare other songs with this one later">Save as reference</button>`}${saved && songIsRef() ? '<button class="btn pri" data-who="own">Measure my song</button>' : `<button class="btn${songIsRef() ? '' : ' pri'}" data-danew>New</button>`}</div>`;
    go.innerHTML = daSelects();
  } else {
    const not = id => (id === 'in' ? s && !s.inputs.length && 'No sound card input found' : id !== 'file' && s && !s.live.able && 'Needs macOS 14.2 or later') || '';
    const inp = s?.inputs.find(i => 'in:' + i.uid === SONG.src), o = (v, l, c) => `<option value="${esc(v)}" ${v === c ? 'selected' : ''}>${esc(l)}</option>`;
    el.innerHTML = `<div class="dawho">${['own', 'ref'].map(id => `<button id="sgWho-${id}" data-who="${id}" aria-pressed="${SONG.who === id}">${svg(DA_ICON[id])}${DA_NAMES[id]}</button>`).join('')}${d?.done ? '<button data-daback title="Back to the last result">Last result</button>' : ''}</div>
      <div class="dafrom">${SONG_FROM[SONG.who].map(([id]) => `<button id="sgFrom-${id}" data-from="${id}" aria-pressed="${from === id}" ${not(id) ? `disabled title="${esc(not(id))}"` : ''}>${svg(DA_ICON[id])}<span>${DA_NAMES[id]}</span></button>`).join('')}</div>
      ${from === 'in' ? `<div class="daset"><label>Input<select id="sgIn">${(s?.inputs || []).map(i => o('in:' + i.uid, i.name, SONG.src)).join('')}</select></label>${inp && inp.channels.length > 1 ? `<label>Channels<select id="sgPair">${inp.channels.slice(0, -1).map((c, i) => o(String(i), `${c} + ${inp.channels[i + 1]}`, String(SONG.pair ?? inp.pair))).join('')}</select></label>` : ''}</div>` : ''}`;
    const steps = [...DA_STEPS[from], ref ? 'Save it and compare' : 'See what stands out'];
    const stage = from === 'yt' ? '' : from === 'file' ? `<button class="dastage sgdrop" id="sgStart">${daGhost}<b>Drop a song here</b><span>or click to choose</span></button>`
      : `<div class="dastage">${daGhost}<button class="btn pri" id="sgStart" ${not(from) ? 'disabled' : ''}>● Start</button></div>`;
    go.innerHTML = `${ref ? '' : daSelects()}${stage}<ol class="dasteps">${steps.map(x => `<li>${x}</li>`).join('')}</ol>
      ${from === 'file' ? `<label class="dacheck"><input type="checkbox" id="sgAloud" ${SONG.aloud ? 'checked' : ''}>Play it while measuring</label>` : ''}${ref ? daSelects() : ''}`;
  }
  if (keep && at !== document.activeElement && !document.body.contains(at)) document.getElementById(keep)?.focus({ preventScroll: true });
  ytBox(); refRow();
}

/* ---------- a video as the reference ---------- */

function daYtBox() {
  const el = $('#sgWeb'), on = SONG.src === 'yt' && !(daDone() && !SONG.setup);
  el.hidden = !on;
  if (!on) { if (YT.id) ytEnd(); el.innerHTML = ''; return; }
  if (!$('#ytLink')) {
    el.dataset.dock = '1';
    el.innerHTML = `<div class="ytl"><input class="field" id="ytLink" type="url" placeholder="Paste a YouTube link" aria-label="YouTube link" value="${esc(YT.link)}" spellcheck="false" autocomplete="off"><button class="btn pri" id="sgStart">● Start</button></div>
      <div class="ytopt"><label class="dacheck"><input type="checkbox" id="ytMute" ${ytMuted() ? 'checked' : ''}>Without sound</label><button class="ibtn" data-dainfo aria-expanded="false" aria-label="Good to know" title="Good to know">i</button></div>
      <ul class="dainfo" hidden><li>Only the numbers are kept, never the sound.</li><li>YouTube turns loud songs down: the original can be louder.</li><li>Adverts in the middle are measured too.</li></ul>
      <div id="ytPlay" hidden></div><p class="hint" id="ytHint"></p>`;
  }
  const b = $('.ytl .btn', el), busy = !!YT.id;
  b.id = busy ? 'sgBreak' : 'sgStart'; b.textContent = busy ? '■ Cancel' : '● Start';
  $('.ytl', el).hidden = $('.ytopt', el).hidden = songRun();
  $('#ytMute').disabled = busy || songRun();
  ytHint();
}

/* ---------- the result: answers first ---------- */

/** Every finding is one line; what to do opens below it. The rack and the export tips are closed the same way. */
function daList() {
  const el = $('#sgFind');
  if (!el || !SONG.d?.done) return;
  const h = $(':scope > h3 span', el); if (h) h.textContent = SONG.found.length ? 'click one for help' : '';
  $$('.find', el).forEach(x => {
    const f = SONG.found.find(k => k.id === +x.dataset.find);
    if (f?.hz) $('header b', x).insertAdjacentHTML('afterend', `<small>${f.v !== undefined ? `${anDb(f.v)} · ` : ''}${anHz(f.hz)}</small>`);
    // the numbers stand in the line already
    const p = f?.why && $$('p', x).find(p => p.textContent.includes(f.why)), i = p ? f.why.indexOf('If it is not meant to be: ') : -1;
    if (i > 0) p.innerHTML = `<b>If it is not meant to be:</b> ${esc(f.why.slice(i + 26))}`;
  });
  $$('.srack, .goal', el).forEach(x => {
    const id = x.classList.contains('goal') ? 'goal' : 'rack', open = !!SONG.unfold?.[id];
    x.classList.toggle('on', open);
    $('h3', x).outerHTML = `<h3><button data-dafold="${id}" aria-expanded="${open}">${$('h3', x).innerHTML}</button></h3>`;
  });
  songHearMark();
}

/** The tiles are half as wide as in the window: the same words, shorter. The long explanation comes with a click. */
const DA_SHORT = { 'LU between quiet and loud': 'LU, quiet to loud', 'dB · 2–6 kHz vs comparison': 'dB, 2–6 kHz', 'in the middle, below 120 Hz': 'in the middle', 'no second out of phase': 'never out of phase' };
const _songTiles = songTiles;
songTiles = function () { _songTiles(); if (docked()) $$('#sgTiles .tile > span:not(.rv)').forEach(x => { const s = DA_SHORT[x.textContent.trim()]; if (s) x.textContent = s; }); };

const _songTools = songTools, _ytBox = ytBox, _ytHint = ytHint, _songList = songList;
songTools = function () { return docked() ? daTools() : ($('#anSong')?.classList.remove('dasetup', 'darun'), _songTools()); };
songList = function () { _songList(); if (docked()) daList(); };
ytBox = function () {
  const el = $('#sgWeb');
  if (!el) return;
  if (docked()) { if (!el.dataset.dock && !YT.id) el.innerHTML = ''; return el.dataset.dock || !YT.id ? daYtBox() : _ytBox(); }
  if (el.dataset.dock) { $('.ytl .btn', el)?.remove(); if (!YT.id) { el.innerHTML = ''; delete el.dataset.dock; } }
  _ytBox();
};
ytHint = function () {
  _ytHint();
  const el = $('#ytHint');
  if (docked() && el && !YT.err && !YT.msg) el.textContent = '';
};
$('#analysis').addEventListener('click', e => {
  if (!docked()) return;
  const t = e.target.closest('button'), d = t?.dataset;
  if (!d) return;
  if ('danew' in d || 'daback' in d) { SONG.setup = 'danew' in d; songTools(); if (!SONG.setup) songBody(); $('#analysis').scrollTop = 0; }
  else if (d.who && !t.id) { SONG.setup = true; songTools(); $('#analysis').scrollTop = 0; }
  else if ('dainfo' in d) { const l = $('.dainfo'); l.hidden = !l.hidden; t.setAttribute('aria-expanded', !l.hidden); }
  else if (d.dafold) { const x = t.closest('article'), on = x.classList.toggle('on'); (SONG.unfold ||= {})[d.dafold] = on; t.setAttribute('aria-expanded', on); }
});
