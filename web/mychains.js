'use strict';
/* PlugShelf – My Chains: chains the user saved, with the plugins, presets and knob positions chosen, and files to give to friends.
   A saved chain is a template like the built-in ones, so searching, lists, racks and replacements work the same way.
   A chain file names plugins, it never contains any: what is missing on the other Mac is replaced by the closest plugin there. */

const MY_TYPE = 'plugshelf-chain', MY_MAX = 300;
const myChains = () => (Array.isArray(settings().myChains) ? settings().myChains : (settings().myChains = []));
const SLOT_WORDS = ['prefer', 'only', 'pcat', 'favor', 'device'];
CHAIN_RUBRICS.push({ id: 'mine', name: 'My Chains', group: 'own' });
CHAIN_PROOF.mine = ['Yours', 'A chain you saved yourself or got as a file'];
ORIGINS.push(['mine', 'My Chains']);

/** A saved chain as a template. `want` on a slot is the plugin it was saved with. */
function myTemplate(m) {
  const re = x => { try { return x ? new RegExp(x, 'i') : undefined; } catch { return undefined; } };
  return { id: m.id, rubric: m.rubric, also: [...(m.genres || []), 'mine'], name: m.name, desc: m.desc || '', src: m.from ? `From ${m.from}` : '', proof: 'mine', mine: true, ...(m.paths ? { paths: m.paths } : {}),
    slots: m.slots.map(s => ({ ...s, ...Object.fromEntries(SLOT_WORDS.map(k => [k, re(s[k])])) })) };
}
/** Puts the saved chains among the templates; called again after every change. */
function syncMyChains() {
  for (let i = CHAIN_TEMPLATES.length - 1; i >= 0; i--) if (CHAIN_TEMPLATES[i].mine) CHAIN_TEMPLATES.splice(i, 1);
  for (const m of myChains()) CHAIN_TEMPLATES.push(myTemplate(m));
  CL.index = null;
}

/** The slot's own plugin, if it is here and works. An imported slot knows it by name and maker only. */
function wantedFamily(s) {
  const w = s.want;
  if (!w) return null;
  if (w.family && canServe(w.family)) return w.family;
  const n = plainName(w.name), v = plainName(w.vendor);
  const l = S.fams.filter(f => n && [f.name, ...f.items.map(p => p.name)].some(x => plainName(x) === n) && canServe(f.key));
  return (l.find(f => plainName(f.vendor) === v) || l[0])?.key || null;
}
const _pickForSlot = pickForSlot, _fixedPick = fixedPick, _slotFrom = slotFrom, _pickPreset = pickPreset;
pickForSlot = function (s, exclude) { return (!s.family && wantedFamily(s)) || _pickForSlot(s, exclude); };
fixedPick = function (s, used, seed) { return wantedFamily(s) || _fixedPick(s, used, seed); };
slotFrom = s => ({ ..._slotFrom(s), ...(s.want ? { want: s.want } : {}), ...(s.vals ? { vals: s.vals } : {}), ...(s.own ? { own: s.own } : {}), ...(s.names ? { names: s.names } : {}) });
/** The preset the chain was saved with – never a random one instead. */
pickPreset = async function (s, choose) {
  const w = s.want;
  if (!w || !s.family || s.family !== wantedFamily(s)) return _pickPreset(s, choose);
  if (!w.preset) { s.preset = null; return; }
  const l = await presetsFor(s.family), p = l.find(x => x.name === w.preset && (!w.presetCat || x.category === w.presetCat)) || l.find(x => x.name === w.preset);
  s.preset = p ? { path: p.path, name: p.name, category: p.category, type: p.type, info: p.info } : null;
};
const _wantsPreset = wantsPreset;
wantsPreset = s => _wantsPreset(s) || !!s.want?.preset;

/* ---------- saving ---------- */

/** What is kept of a slot: what it is for, its plugin, preset, starting values and – taken over from Live – knob positions. */
function keepSlot(s) {
  const f = s.family && S.famBy.get(s.family), o = { role: s.role, label: s.label };
  for (const k of ['tip', 'core', 'live', 'base', ...SLOT_WORDS]) if (s[k]) o[k] = s[k];
  for (const k of ['set', 'raw', 'range']) if (s[k] && Object.keys(s[k]).length) o[k] = s[k];
  if (s.macros?.length) o.macros = s.macros;
  if (s.exact) o.exact = true;
  if (s.pre) o.pre = true;
  if (s.path) o.path = s.path;
  if (f && !(s.live && s.family === stockKey(s.live))) o.want = { family: f.key, name: f.name, vendor: f.vendor, ...(s.preset ? { preset: s.preset.name, presetCat: s.preset.category || '' } : {}) };
  // another Live device than the chain named: it is the one from now on
  if (s.live && s.family !== stockKey(s.live) && f && isStockKey(f.key)) { o.live = f.name; delete o.base; delete o.raw; delete o.want; }
  if (s.vals && s.vals.family === s.family) o.vals = s.vals;
  if (ownKnobs(s)) o.own = s.own;
  if (some(knobNames(s))) o.names = s.names;
  return JSON.parse(JSON.stringify(o));
}
function myDialog(title, m, yes) {
  return new Promise(res => {
    const el = $('#modal'), opt = (id, name, on) => `<option value="${id}" ${on ? 'selected' : ''}>${esc(name)}</option>`;
    el.innerHTML = `<div class="dlg mydlg"><h3>${esc(title)}</h3>
      <label>Name<input class="field" id="myName" maxlength="80" value="${esc(m.name)}"></label>
      <label>Note<textarea class="field" id="myDesc" rows="3" maxlength="600" placeholder="What it is good for, how to set it">${esc(m.desc || '')}</textarea></label>
      <div class="two"><label>Chain for<select class="field" id="myFor">${PURPOSES.filter(p => p !== 'all').map(p => opt(p, rubricName(p), p === m.rubric)).join('')}</select></label>
      <label>Genre<select class="field" id="myGenre">${opt('', 'All-round', !m.genres?.length)}${CHAIN_RUBRICS.filter(r => r.group === 'genre').map(r => opt(r.id, r.name, m.genres?.[0] === r.id)).join('')}</select></label></div>
      <div class="btns"><button class="btn" data-no>Cancel</button><button class="btn pri" data-yes>${esc(yes)}</button></div></div>`;
    el.hidden = false;
    $('#myName').focus(); $('#myName').select();
    const done = v => { el.hidden = true; el.innerHTML = ''; el.onkeydown = null; res(v); };
    const ok = () => { const name = $('#myName').value.trim(); if (!name) return $('#myName').focus(); const g = $('#myGenre').value; done({ name, desc: $('#myDesc').value.trim(), rubric: $('#myFor').value, genres: g ? [g, ...(m.genres || []).slice(1).filter(x => x !== g)] : [] }); };
    $('[data-yes]', el).onclick = ok;
    $('[data-no]', el).onclick = () => done(null);
    el.onclick = e => { if (e.target === el) done(null); };
    el.onkeydown = e => { if (e.key === 'Escape') done(null); if (e.key === 'Enter' && e.target.id !== 'myDesc') { e.preventDefault(); ok(); } e.stopPropagation(); };
  });
}
const purposeOf = ch => [ch.rubric, ...(ch.also || [])].find(r => r !== 'all' && PURPOSES.includes(r)) || (ch.slots.some(s => s.role === 'inst') ? 'synth' : 'mixbus');
const genresOf = ch => (ch.also || []).filter(x => GENRE_IDS.has(x));
const mineOf = ch => ch && myChains().find(m => m.id === ch.template);
function openMine(m, slots = null) {
  const t = CHAIN_TEMPLATES.find(x => x.id === m.id), ch = C.chain;
  if (slots) C.chain = chainFrom(t, ch.slots);
  else { remember(); C.chain = fixedChain(t); }
  choiceFits(t);
  persistChain();
}

async function saveMine() {
  const ch = C.chain;
  if (!ch.slots.some(s => s.family)) return toast('This chain has no plugins yet.', 'err');
  if (myChains().length >= MY_MAX) return toast(`My Chains holds ${MY_MAX} chains. Delete one first.`, 'err');
  const d = await myDialog('Save to My Chains', { name: ch.name, desc: ch.desc, rubric: purposeOf(ch), genres: genresOf(ch) }, 'Save');
  if (!d || C.chain !== ch) return;
  const m = { id: 'my-' + Date.now().toString(36) + Math.random().toString(36).slice(2, 5), ...d, made: Date.now(), base: mineOf(ch)?.base || (CHAIN_TEMPLATES.some(t => t.id === ch.template && !t.mine) ? ch.template : ''), ...keepPaths(ch), slots: ch.slots.map(keepSlot) };
  myChains().push(m);
  syncMyChains();
  openMine(m, ch.slots);
  renderChains();
  toast(`“${m.name}” is in My Chains.`, 'ok');
}
function updateMine() {
  const m = mineOf(C.chain);
  delete m.paths;
  Object.assign(m, keepPaths(C.chain), { slots: C.chain.slots.map(keepSlot) });
  syncMyChains(); persistChain(); renderChains();
  toast(`“${m.name}” is updated.`, 'ok');
}
async function editMine() {
  const m = mineOf(C.chain), d = await myDialog('Name, note and category', m, 'Save');
  if (!d) return;
  Object.assign(m, d);
  syncMyChains();
  if (mineOf(C.chain) === m) openMine(m, C.chain.slots); else saveUser();
  renderChains();
}
async function deleteMine() {
  const m = mineOf(C.chain);
  if (!await confirmDlg(`Delete “${m.name}”?`, 'The chain is removed from My Chains. Racks you made from it and your plugins stay.')) return;
  const at = myChains().indexOf(m);
  if (at >= 0) myChains().splice(at, 1);
  syncMyChains();
  C.chain.template = '';
  if (C.coll === 'mine' && !myChains().length) C.coll = '';
  persistChain(); renderChains();
  toast(`“${m.name}” is deleted.`, 'ok', { label: 'Undo', fn: () => { myChains().splice(at, 0, m); syncMyChains(); saveUser(); if (S.view === 'chains') renderChains(); } });
}

/** Reads the macros of the rack on Live's selected track and keeps their positions with the chain. */
async function valuesFromLive() {
  const ch = C.chain;
  if (!(await planFor(ch, () => C.chain === ch))) return toast('PlugShelf could not work out the macros of this chain.', 'err');
  let r;
  try { r = await api.post('/api/live', { op: 'inspect' }); } catch { r = null; }
  if (!r?.ok) return toast(r?.msg || 'Live does not answer.', 'err');
  const levels = ch._levels || [];
  const names = ch.slots.flatMap((s, i) => (s._names || []).map((n, k) => ({ i, n, label: s._macros[k] })));
  let best = null, score = 0;
  const look = d => {
    if (/GroupDevice$/.test(d.class)) { const p = new Map(d.params.map(x => [x[0], x[1]])), hits = names.filter(x => p.has(x.n)).length; if (hits > score) { score = hits; best = p; } }
    for (const c of d.chains || []) c.forEach(look);
  };
  (r.devices || []).forEach(look);
  if (!best || score < Math.max(2, names.length * .6)) return toast(`The rack of this chain is not on the selected track in Live${r.track ? ` (“${r.track}”)` : ''}. Load it, set its macros, then try again.`, 'err');
  if (C.chain !== ch) return;
  remember();
  ch.slots.forEach(s => { delete s.vals; });
  for (const x of names) if (best.has(x.n)) { const s = ch.slots[x.i]; (s.vals ||= { family: s.family, v: {} }).v[x.label] = Math.round(best.get(x.n) * 100) / 100; }
  for (const l of levels) if (best.has(`${l.name} Level`)) pathsOf(ch).find(p => p.id === l.id).gain = gainAt(best.get(`${l.name} Level`));
  persistChain(); renderChains();
  toast(`Took over ${score} knob positions from Live. ${mineOf(ch) ? 'Choose “Save changes” to keep them.' : 'Save the chain to keep them.'}`, 'ok');
}

/* ---------- files ---------- */

const fileSlot = s => {
  const o = JSON.parse(JSON.stringify(s));
  if (o.want) delete o.want.family;
  if (o.vals) o.vals = { v: o.vals.v };
  if (o.own) o.own = { list: o.own.list };
  if (o.names) o.names = { v: o.names.v };
  for (const k of ['prefer', 'only', 'pcat', 'favor', 'core']) delete o[k];      // search patterns stay here; the other side takes its own
  if (o.device) delete o.device;
  return o;
};
const chainFile = ms => ({ type: MY_TYPE, version: 1, chains: ms.map(m => ({ name: m.name, desc: m.desc || '', for: m.rubric, genres: m.genres || [], base: m.base || '', ...(m.paths ? { paths: m.paths } : {}), slots: m.slots.map(fileSlot) })) });
async function shareChains(ms, name) {
  const data = JSON.stringify(chainFile(ms), null, 1);
  let r;
  try { r = await api.post('/api/chains/export', { name, data }); } catch { r = null; }
  if (r?.ok) return;                                  // the app asks where to save it
  const a = document.createElement('a');              // in a normal browser
  a.href = URL.createObjectURL(new Blob([data], { type: 'application/json' }));
  a.download = name.replace(/[\\/:]/g, '-') + '.plugshelf';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}
function shareMine() {
  const ch = C.chain, m = mineOf(ch) || { name: ch.name, desc: ch.desc, rubric: purposeOf(ch), genres: genresOf(ch), base: ch.template, slots: ch.slots.map(keepSlot) };
  return shareChains([{ ...m, paths: undefined, ...keepPaths(ch), slots: ch.slots.map(keepSlot) }], m.name);
}

/** A chain file comes from somebody else: only known fields of the right kind and size get in. Returns the chains, or throws a sentence. */
function readChainFile(text) {
  if (text.length > 4e6) throw 'The file is too large for a chain.';
  let o;
  try { o = JSON.parse(text); } catch { throw 'This is not a PlugShelf chain file.'; }
  if (!o || o.type !== MY_TYPE || !Array.isArray(o.chains)) throw 'This is not a PlugShelf chain file.';
  if (!(o.version <= 1)) throw 'This file was made by a newer PlugShelf. Update PlugShelf to open it.';
  const str = (x, n) => (typeof x === 'string' ? x.replace(/[<>"`\u0000-\u0008\u000b-\u001f\u2028\u2029]/g, '').slice(0, n).trim() : '');
  const num = x => typeof x === 'number' && Number.isFinite(x) && Math.abs(x) < 1e9;
  const key = k => /^[\w ./()&+-]{1,40}$/.test(k) && !['__proto__', 'constructor', 'prototype'].includes(k);
  const table = (x, max, value) => (x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).filter(([k]) => key(k)).map(([k, v]) => [k, value(v)]).filter(([, v]) => v !== null).slice(0, max)) : {});
  const some = x => (Object.keys(x).length ? x : undefined);
  const out = [];
  for (const c of o.chains.slice(0, 100)) {
    if (!c || typeof c !== 'object' || !Array.isArray(c.slots)) continue;
    const base = CHAIN_TEMPLATES.find(t => t.id === c.base && !t.mine);
    const paths = (Array.isArray(c.paths) ? c.paths : []).filter(p => p && typeof p === 'object' && /^[a-z0-9]{1,12}$/.test(p.id)).slice(0, PATH_MAX).map(p => ({ id: p.id, name: str(p.name, 24) || 'Path', gain: num(p.gain) ? Math.max(-70, Math.min(6, p.gain)) : 0 })).filter((p, i, l) => l.findIndex(q => q.id === p.id) === i);
    const slots = c.slots.slice(0, 24).filter(s => s && typeof s === 'object' && Object.hasOwn(CHAIN_ROLES, s.role)).map(s => {
      const r = { role: s.role, label: str(s.label, 60) || CHAIN_ROLES[s.role].name };
      const live = str(s.live, 40), want = s.want && typeof s.want === 'object' && str(s.want.name, 80);
      if (str(s.tip, 400)) r.tip = str(s.tip, 400);
      if (live) { r.live = live; if (/^[\w ()&+-]+$/.test(str(s.base, 40))) r.base = str(s.base, 40); r.raw = some(table(s.raw, 80, v => (num(v) ? v : null))); }
      if (want) r.want = { name: want, vendor: str(s.want.vendor, 80), ...(str(s.want.preset, 120) ? { preset: str(s.want.preset, 120), presetCat: str(s.want.presetCat, 120) } : {}) };
      r.set = some(table(s.set, 24, v => (Array.isArray(v) && num(v[0]) ? [v[0], str(v[1], 6)] : null)));
      r.range = some(table(s.range, 24, v => (Array.isArray(v) && num(v[0]) && num(v[1]) ? [v[0], v[1], str(v[2], 6)] : null)));
      const vals = table(s.vals?.v, 16, v => (num(v) && v >= 0 && v <= 127 ? v : null));
      if (some(vals)) r.vals = { v: vals };
      const own = Array.isArray(s.own?.list) ? s.own.list.filter(k => k && Number.isInteger(k.id) && k.id >= 0 && k.id < 2 ** 32 && str(k.name, 120)).slice(0, MACRO_MAX).map(k => ({ id: k.id, name: str(k.name, 120) })) : null;
      if (own) r.own = { list: own };
      const names = table(s.names?.v, 32, v => str(v, 40) || null);
      if (some(names)) r.names = { v: names };
      const mac = Array.isArray(s.macros) ? s.macros.filter(x => typeof x === 'string' && key(x)).slice(0, 16) : [];
      if (mac.length) r.macros = mac;
      if (s.exact === true) r.exact = true;
      if (s.pre === true) r.pre = true;
      if (paths.length > 1 && (s.path === '>' || paths.some(p => p.id === s.path))) r.path = s.path;
      // what the slot looks for, from the built-in chain it was made of; else the plugin's own name leads to the closest kind
      const kin = base?.slots.find(x => x.role === r.role && x.label === r.label);
      if (kin) for (const k of SLOT_WORDS) if (kin[k]) r[k] = kin[k].source || String(kin[k]);
      if (want && !r.live && !r.device) r.device = want.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      return JSON.parse(JSON.stringify(r));
    });
    if (slots.length) out.push({ name: str(c.name, 80) || 'Chain', desc: str(c.desc, 600), rubric: PURPOSES.includes(c.for) && c.for !== 'all' ? c.for : 'mixbus', genres: Array.isArray(c.genres) ? c.genres.filter(g => GENRE_IDS.has(g)).slice(0, 4) : [], base: base?.id || '', ...(paths.length > 1 ? { paths } : {}), slots });
  }
  if (!out.length) throw 'There is no chain in this file.';
  return out;
}
async function importChains(text, from = '') {
  let l;
  try { l = readChainFile(text); } catch (e) { return toast(typeof e === 'string' ? e : 'This file cannot be read.', 'err'); }
  if (myChains().length + l.length > MY_MAX) return toast(`My Chains holds ${MY_MAX} chains. Delete some first.`, 'err');
  // the same chain again (a file opened twice) is not added twice
  const plain = m => JSON.stringify(readChainFile(JSON.stringify(chainFile([m])))[0]);      // both in the form a file gives, whatever the order of their fields
  const mine = new Map(myChains().map(x => [plain(x), x])), same = m => mine.get(plain(m));
  const known = l.map(same), fresh = l.filter((m, i) => !known[i]);
  fresh.forEach((m, i) => { m.id = 'my-' + Date.now().toString(36) + i + Math.random().toString(36).slice(2, 5); m.made = Date.now(); m.from = from.replace(/\.(plugshelf|json)$/i, '').replace(/[<>"`]/g, '').slice(0, 80); if (m.from === m.name) m.from = 'a chain file'; });
  myChains().push(...fresh);
  syncMyChains();
  const m = fresh[0] || known[0];
  if (S.view !== 'chains') show('chains');
  openMine(m);
  setChainView('chain', true);
  const ch = C.chain;
  await fillPresets(ch.slots.map((s, i) => (wantsPreset(s) ? i : -1)).filter(i => i >= 0));
  const swapped = ch.slots.filter(s => s.want && s.family && s.family !== wantedFamily(s)), gone = ch.slots.filter(s => !s.family);
  toast(`${fresh.length ? (fresh.length === 1 ? `“${m.name}” is in My Chains.` : `${fresh.length} chains are in My Chains.`) : `“${m.name}” was already in My Chains.`}${swapped.length ? ' ' + swapped.slice(0, 3).map(s => `${S.famBy.get(s.family).name} stands in for ${s.want.name}.`).join(' ') : ''}${gone.length ? ` Nothing fitting for ${gone.map(s => s.want?.name || s.label).join(', ')}.` : ''}`, swapped.length || gone.length ? 'warn' : 'ok');
}
async function pickChainFile() {
  let r;
  try { r = await api.post('/api/chains/open', {}); } catch { r = null; }
  if (r?.ok) return;                                  // the app shows the file dialog and calls takeIncoming
  const i = document.createElement('input');
  i.type = 'file'; i.accept = '.plugshelf,.json';
  i.onchange = async () => { const f = i.files[0]; if (f) importChains(await f.text(), f.name); };
  i.click();
}
/** Files opened in the app (double-click in the Finder, or the file dialog). */
async function takeIncoming() {
  let r;
  try { r = await api.get('/api/chains/incoming'); } catch { return; }
  for (const f of r.files || []) await importChains(f.data, f.name);
}

/* ---------- menu, drop, start ---------- */

function myMenu(x, y) {
  const m = mineOf(C.chain);
  menu(x, y, [
    ...(m ? [{ label: 'Save changes', bold: true, hint: m.name, fn: updateMine }] : []),
    { label: m ? 'Save as a new chain…' : 'Save to My Chains…', bold: !m, fn: saveMine },
    { label: 'Take over knob positions from Live', disabled: !S.daw.ok, fn: valuesFromLive },
    ...(m ? [{ label: 'Name, note, category…', fn: editMine }] : []),
    '-',
    { label: 'Share as a file…', fn: shareMine },
    ...(myChains().length > 1 ? [{ label: `Share all ${myChains().length} of My Chains…`, fn: () => shareChains(myChains(), 'My PlugShelf Chains') }] : []),
    { label: 'Open a chain file…', fn: pickChainFile },
    ...(m ? ['-', { label: 'Delete from My Chains…', fn: deleteMine }] : []),
  ]);
}
$('#chains').addEventListener('click', e => { const b = e.target.closest('#myBtn'); if (b) { const r = b.getBoundingClientRect(); myMenu(r.left, r.bottom + 4); } });
const hasFiles = e => !S.dragKey && [...(e.dataTransfer?.types || [])].includes('Files');
addEventListener('dragover', e => { if (hasFiles(e)) { e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; $('.sgdrop')?.classList.add('over'); } });
for (const n of ['dragleave', 'drop']) addEventListener(n, e => { if (n === 'drop' || !e.relatedTarget) $('.sgdrop')?.classList.remove('over'); });
addEventListener('drop', async e => {
  if (!hasFiles(e)) return;
  e.preventDefault();                                 // never let a dropped file replace the page
  const f = [...e.dataTransfer.files].find(x => /\.(plugshelf|json)$/i.test(x.name));
  if (f) return importChains(await f.text(), f.name);
  const song = [...e.dataTransfer.files].some(x => SONG_FILE.test(x.name));
  if (song && S.view === 'analysis') songDrop();
  else toast(song ? 'Drop songs on the Analysis tab to measure them.' : S.view === 'analysis' ? 'This is not an audio file PlugShelf can measure.' : 'PlugShelf opens .plugshelf chain files.', 'err');
});
