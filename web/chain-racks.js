'use strict';
/* PlugShelf – the racks saved in Live's User Library, as chains in the list, no matter where they were built.
   They are read again whenever PlugShelf opens and whenever this page comes back to the front. A rack is loaded as the file it is;
   an exchanged plugin or a new macro goes into a copy, the original is never written to. */

const RK = { list: [], sig: '', busy: false, at: 0, edits: new Map(), plans: new Map() };
CHAIN_RUBRICS.push({ id: 'racks', name: 'My racks', group: 'own' });
CHAIN_PROOF.rack = ['Your rack', 'A rack from your User Library'];
CHAIN_SOURCES.unshift({ id: 'rack', name: 'My racks', subs: { fx: 'Audio effects', inst: 'Instruments', drum: 'Drums', midi: 'MIDI effects' } });
ORIGINS.push(['rack', 'My racks']);

/** Changed settings go on free macros unless the user has said no. */
const offerOn = () => settings().rackOffer !== false;
const rackSwaps = id => RK.edits.get(id) || {};
/** What a device is for, so something of its kind can take its place. The tools with one job come first. */
const RACK_ROLE_ORDER = ['eq', 'limiter', 'clipper', 'gate', 'deess', 'transient', 'multiband', 'comp', 'dyneq'];
function rackRole(fam) {
  if (!fam || !S.famBy.has(fam)) return '';
  const idx = roleIndex();
  return [...RACK_ROLE_ORDER, ...Object.keys(CHAIN_ROLES).filter(r => r !== 'inst' && !RACK_ROLE_ORDER.includes(r))].find(r => (idx[r] || []).includes(fam) || stockFor(r).includes(fam)) || '';
}
/** A rack as a template of the list. `dev` is the place of the device in the file. */
function rackTemplate(x) {
  const more = x.count - x.devices.length;
  return { id: 'ur-' + x.id, urack: x.id, rubric: 'racks', also: [], sig: 'rack.' + x.kind, proof: 'rack', name: x.name, newer: x.newer, vals: x.macros,
    desc: [`${x.count} device${x.count === 1 ? '' : 's'}`, x.branches > 1 && `${x.branches} chains`, x.sub && `folder “${x.sub}”`].filter(Boolean).join(', ') + (more > 0 ? `. The first ${x.devices.length} are shown.` : ''),
    aim: [...new Set((x.devices.filter(d => d.family || d.kind !== 'vst3').length ? x.devices.filter(d => d.family || d.kind !== 'vst3') : x.devices).map(d => (d.kind === 'max' ? 'Max for Live' : CHAIN_ROLES[rackRole(d.family)]?.name || (x.kind === 'inst' && d.kind !== 'live' ? 'Instrument' : d.name))))].join(', '),
    slots: x.devices.map((d, i) => ({ role: '', label: d.name, dev: i, file: d.file, maker: d.kind === 'max' ? 'Max for Live' : d.own ? 'PlugShelf' : '', home: d.family || '', gone: d.kind === 'vst3' && !d.family && !d.own, top: d.top, branch: d.branch, nums: d.macros })) };
}
const rackTemplates = () => RK.list.map(rackTemplate);
function rackChain(t) {
  const swaps = rackSwaps(t.urack);
  const slots = t.slots.map(s => {
    const to = swaps[s.dev]?.family, nums = to ? [] : s.nums;
    return { ...s, role: rackRole(s.home), family: to || (S.famBy.has(s.home) ? s.home : null), swapped: !!to, set: {}, macros: [], _numbers: nums, _names: nums.map(n => t.vals[n - 1]?.name || `Macro ${n}`), _values: nums.map(n => t.vals[n - 1]?.value || 0), _macros: nums.map(() => '') };
  });
  const ch = { template: t.id, urack: t.urack, rubric: t.rubric, also: [], name: t.name, desc: t.desc, slots, _total: t.vals.length };
  const p = RK.plans.get(rackPlanKey(t.urack));
  if (p) rackPlanned(ch, p);
  return ch;
}
/** Every device of a rack is there unless its plugin is not on this Mac. */
const rackSlotState = s => (s.gone && !s.swapped ? 'none' : 'ok');
const canLoad = r => !!r.t.urack || r.ch.slots.some(s => s.family);
const canSwap = (r, s) => !r.t.newer && s.top && !!s.role;

async function loadRackShelf() {
  if (RK.busy || Date.now() - RK.at < 3000) return;
  RK.busy = true;
  try {
    const l = await api.get('/api/userracks/shelf'), sig = JSON.stringify(l.map(x => [x.id, x.mtime, x.devices.map(d => d.family)]));
    if (sig !== RK.sig) {
      const first = !RK.sig;
      RK.sig = sig; RK.list = l; RK.plans.clear(); CL.index = null;
      if (!first) loadUserRacks();
      if (chainListOn()) renderChainList(); else if (S.view === 'chains') { if (C.chain?.urack) renderChains(); else chainViewBar(); }
    }
  } catch { /* app busy: the next time the page comes to the front */ }
  RK.busy = false; RK.at = Date.now();
}

/* ---------- what is in a rack ---------- */

const rackOrderOf = id => {
  const x = RK.list.find(r => r.id === id), swaps = rackSwaps(id);
  return { id, swaps, roles: Object.fromEntries((x?.devices || []).map((d, i) => [i, rackRole(d.family)]).filter(e => e[1])), offer: offerOn() };
};
const rackPlanKey = id => JSON.stringify([id, rackSwaps(id)]);
/** The values behind the macros and what was changed; read when a rack is looked at, not for all of them at once. */
async function planRack(r) {
  const id = r.t.urack, key = rackPlanKey(id);
  let p = RK.plans.get(key);
  if (!p) {
    try { p = await api.post('/api/userracks/plan', { ...rackOrderOf(id), offer: false }); } catch { return false; }
    RK.plans.set(key, p);
  }
  if (rackPlanKey(id) !== key) return false;
  rackPlanned(r.ch, p);
  return true;
}
function rackPlanned(ch, p) {
  ch._plan = p;
  ch.slots.forEach(s => {
    const d = p.devices?.[s.dev];
    s._read = d; s._offers = (p.offers || []).filter(o => o.device === s.dev); s._notes = p.notes?.[s.dev] || [];
    if (!d) return;
    s.set = d.set || {};
    if (s.swapped) {
      s._numbers = [...new Set(d.maps.map(m => m.macro))];
      s._names = s._numbers.map(n => p.macros[n - 1]?.name || ''); s._values = s._numbers.map(n => p.macros[n - 1]?.value || 0); s._macros = s._names;
    }
  });
}
/** The knobs of a device: on macros first, then what was moved from its usual place. */
function rackSlotKnobs(s) {
  const d = s._read;
  if (!d) return s._numbers?.length ? `<div class="cs-set mac">${s._numbers.map((n, k) => `<span><i>${n}</i>${esc(s._names[k])}</span>`).join('')}</div>` : '';
  const maps = d.maps.map(m => `<span title="Macro ${m.macro}"><i>${m.macro}</i>${esc(s.swapped ? SET_NAMES[m.title] || m.title : m.title)} ${esc(m.text.trim())}</span>`).join('');
  // those that fit on a free macro come first, with its number
  const to = c => (s._offers || []).find(o => o.title === c.title && o.text === c.text)?.macro, on = offerOn();
  const l = [...d.changed].sort((a, b) => !to(a) - !to(b)), shown = l.slice(0, 8).map(c => `<span class="chg${to(c) && on ? ' in' : ''}"${c.was ? ` title="A fresh ${esc(s.label)} has ${esc(c.was.trim())}"` : ''}>${to(c) ? `<i>${to(c)}</i>` : ''}${esc(c.title)} ${esc(c.text.trim())}</span>`).join('');
  return `${maps ? `<div class="cs-set mac">${maps}</div>` : ''}${shown ? `<small>${on && l.some(to) ? 'Changed – those with a number get a macro' : l.some(c => c.was) ? 'Changed, without a macro' : 'Without a macro'}</small><div class="cs-set">${shown}${l.length > 8 ? `<span class="chg" title="${esc(l.slice(8).map(c => `${c.title} ${c.text.trim()}`).join(', '))}">+${l.length - 8}</span>` : ''}</div>` : ''}`;
}
const slotNotes = s => (s._notes || []).map(n => `<p class="note">${esc(n)}</p>`).join('');
function rackSwapButton(r, s) {
  if (!canSwap(r, s)) return '';
  return `<div class="rkbtns"><button class="btn sm" data-rkswap="${s.dev}">Exchange…</button>${s.swapped ? `<button class="btn sm" data-rkback="${s.dev}">Back to ${esc(s.label)}</button>` : ''}</div>`;
}
/** Below the macros: the changed settings that fit on free ones. */
function rackOfferLine(ch) {
  const n = ch._plan?.offers?.length || 0;
  return n ? `<div class="autog rkoffer"><label class="check"><input type="checkbox" id="rackOffer" ${offerOn() ? 'checked' : ''}> Changed settings on free macros</label><span>${n} ${n === 1 ? 'knob' : 'knobs'}. Loads as a copy, your rack stays as it is.</span></div>` : '';
}

/* ---------- loading and exchanging ---------- */

const rackEdited = r => Object.keys(rackSwaps(r.t.urack)).length > 0 || (offerOn() && !!r.ch._plan?.offers?.length);
async function rackGo(r, name, load) {
  if (C.building) return;
  noteRecent(r);
  if (offerOn()) await planRack(r);
  if (load && !rackEdited(r)) return loadUserRack(r.t.urack);
  C.building = true; C.buildText = 'Writing the rack…'; renderChains();
  const swaps = r.ch.slots.filter(s => s.swapped).map(slotPlugin);
  let res;
  try { res = await api.post('/api/userracks/build', { ...rackOrderOf(r.t.urack), name: name || (swaps.length ? `${r.t.name} with ${swaps[0]}` : `${r.t.name} with macros`), load }); } catch { res = { ok: false, msg: 'PlugShelf is not responding' }; }
  C.building = false;
  RK.at = 0; await loadRackShelf(); renderChains();
  if (!res.ok) return toast(res.msg || 'Cannot write the rack', 'err');
  if (!load) return toast(`Saved as “${res.name}” in your User Library.`, 'ok');
  toast(res.loaded ? `“${res.name}” → Live` : `Saved as “${res.name}”, but Live did not load it: ${res.msg || 'no answer'}`, res.loaded ? 'ok' : 'err', res.offline ? { label: 'Setup', fn: () => show('setup') } : null);
}
function rackEdit(r, dev, family) {
  const e = { ...rackSwaps(r.t.urack) };
  if (family && family !== r.t.slots[dev].home) e[dev] = { family, role: r.ch.slots[dev].role }; else delete e[dev];
  RK.edits.set(r.t.urack, e);
  CL.index = null; renderChains();
}
/** What is kept of a rack as the chain that is shown; everything else is read from its file. */
const rackStub = r => ({ urack: r.t.urack, template: r.t.id, key: r.key, rubric: 'racks', also: [], name: r.t.name, swaps: rackSwaps(r.t.urack), slots: r.ch.slots.map(s => ({ label: s.label, role: s.role, family: s.family })) });
const shownRack = () => chainIndex().find(r => r.t.urack && r.t.urack === C.chain?.urack);
/** A rack with the same cards and macros as every other chain. */
function renderRackCards(out, list, animate) {
  const r = shownRack();
  if (!r) { out.innerHTML = `<div class="empty"><h3>${RK.sig ? `“${esc(C.chain.name)}” is no longer in your User Library` : 'Reading your racks…'}</h3><div class="btns">${newChainButton(list)}</div></div>`; return chainViewBar(); }
  const { t, ch } = r, busy = C.building ? 'disabled' : '', any = ch.slots.some(s => canSwap(r, s));
  C.chain = { ...rackStub(r), browsed: C.chain.browsed };
  const cards = ch.slots.map((s, i) => {
    const f = s.family && S.famBy.get(s.family), can = canSwap(r, s), kind = s.maker || CHAIN_ROLES[s.role]?.name || '';
    const why = can ? 'Pick another plugin with the same settings' : t.newer ? 'Racks saved by Live 13 cannot be changed yet' : s.maker ? `${s.maker} devices stay as they are` : 'This device cannot be exchanged';
    return `<div class="cslot" data-i="${i}" style="--h:${f ? cat(f.category).hue : moduleHue(i)};--m:${moduleHue(i)}">
      <div class="cs-top"><span class="num">${i + 1}</span><span class="role">${esc([kind || s.label, s.branch].filter(Boolean).join(' · '))}</span></div>
      <button class="cs-main" data-pick ${can ? '' : 'disabled'} title="${why}">${f ? slotFace(f) : maxPic(s.file) ? picFace(maxPic(s.file)) : s.maker ? `<div class="cs-face plate"><span class="fv">${s.maker}</span><span class="fn">${esc(s.label)}</span></div>` : '<div class="cs-face none">Not installed on this Mac</div>'}
        <div class="cs-name"><b>${esc(f ? f.name : s.label)}</b><small>${s.swapped ? `Instead of ${esc(s.label)}` : esc(f ? f.vendor : kind)}</small></div></button>
      <div class="cs-info">${rackSlotKnobs(s) || (ch._plan ? '' : '<p class="dim">reading…</p>')}${slotNotes(s)}</div>
      ${can ? `<div class="cs-acts"><button data-roll title="Another plugin of this kind with the same settings">${DICE}</button>${s.swapped ? `<button class="back" data-rkback="${s.dev}" title="Back to ${esc(s.label)}">↶</button>` : ''}</div>` : ''}</div>`;
  });
  out.innerHTML = `<div class="chaininfo"><div class="ci-text"><small>My racks</small><h1>${esc(t.name)}</h1><p>${esc(t.desc)}</p>
      <p class="rackprog" id="rackProg" ${busy ? '' : 'hidden'}>${esc(C.buildText || 'Writing the rack…')}</p></div>
    <div class="btns"><button class="btn" id="undoChain" ${C.history.length ? '' : 'disabled'} title="Previous chain">↶ Back</button>${list ? '' : INIT_BUTTON}${newChainButton(list)}
      <button class="btn dicebtn" id="rollPlugins" ${any ? '' : 'disabled'} title="Same modules, each gets another plugin of its kind with the same settings">${DICE}Roll plugins</button>${diceSwitch()}
      <span class="bsep"></span>${list ? stageButtons() : ''}
      <button class="btn" id="saveChain" ${busy} title="Saves a copy with what you have changed">Save as Ableton rack</button>
      <button class="btn pri" id="loadChain" ${busy} title="Loads the rack onto the selected track in Live">${svg('<path d="M12 4v12M6 10l6 6 6-6M4 20h16"/>')}Load in Live</button></div></div>
    <div class="flow${animate ? ' anim' : ''}">${cards.join('')}</div><div class="cfoot">${miniRack(ch)}</div>`;
  flowColumns(); chainPics(); chainViewBar();
  if (!ch._plan) { clearTimeout(RK.wait); RK.wait = setTimeout(async () => { if (await planRack(r) && C.chain?.urack === t.urack && S.view === 'chains' && !docked()) renderChains(); }, 200); }
}
/** The settings decide which plugins are offered, so they are read first. */
async function rackExchange(i) {
  const r = shownRack();
  if (!r || !canSwap(r, r.ch.slots[i]) || !(await planRack(r))) return;
  openPicker(i, r.ch, k => { if (shownRack()?.key === r.key) { remember(); rackEdit(shownRack(), i, k); } });
}
/** Another plugin of the same kind in these places, or in every one; an equalizer only gives way to one that takes all its bands. */
async function rackRoll(places) {
  const r = shownRack();
  if (!r || RK.rolling || !(await planRack(r))) return;
  RK.rolling = true;
  const e = { ...rackSwaps(r.t.urack) }, used = new Set(r.ch.slots.map(s => s.family)), stay = [];
  try {
    for (const s of r.ch.slots.filter((s, i) => canSwap(r, s) && (!places || places.includes(i)))) {
      const all = [...new Set([...(roleIndex()[s.role] || []), ...stockFor(s.role)])].filter(k => !used.has(k) && canServe(k)).map(k => [Math.random(), k]).sort((a, b) => a[0] - b[0]).map(x => x[1]), first = new Set(diceSort(all)), pool = [...all.filter(k => first.has(k)), ...all.filter(k => !first.has(k))];
      let to = pool[0];
      if (eqAsked(s)) {
        const fits = k => { const x = eqFit(s, k); return x?.ok && x.of > 0 && x.placed === x.of; };
        to = null;
        for (const k of pool.slice(0, 40)) { if (!eqFit(s, k)) await checkEqs(s, [k], () => {}, () => true); if (fits(k)) { to = k; break; } }
      }
      if (!to) { stay.push(s.label); continue; }
      if (to === s.home) delete e[s.dev]; else e[s.dev] = { family: to, role: s.role };
      used.add(to);
    }
  } finally { RK.rolling = false; }
  if (stay.length) toast(`No other plugin takes the settings of ${stay.join(', ')}.`, '');
  if (shownRack()?.key !== r.key) return;
  remember();
  RK.edits.set(r.t.urack, e); CL.index = null; renderChains(true);
}

$('#chains').addEventListener('click', e => {
  const d = e.target.closest('button')?.dataset || {}, r = chainListOn() && selectedChain();
  if ('tosong' in d) { settings().analysisView = 'song'; return show('analysis'); }
  if ('rkback' in d && !docked()) { const own = shownRack(); if (own) { remember(); rackEdit(own, +d.rkback, null); } return; }
  if (!r || !r.t.urack) return;
  // the settings decide which plugins are offered, so they are read first
  if ('rkswap' in d) planRack(r).then(() => { const now = selectedChain(); if (now?.key === r.key && chainListOn()) openPicker(+d.rkswap, now.ch, k => rackEdit(now, +d.rkswap, k)); });
  if ('rkback' in d) rackEdit(r, +d.rkback, null);
});
$('#chains').addEventListener('change', e => {
  if (e.target.id !== 'rackOffer') return;
  settings().rackOffer = e.target.checked; saveUser(); renderChains();
});
addEventListener('focus', loadRackShelf);
document.addEventListener('visibilitychange', () => { if (!document.hidden) loadRackShelf(); });
const _showRacks = show;
show = function (v) { _showRacks(v); if (v === 'chains') loadRackShelf(); };
loadRackShelf();

/* ---------- which equalizers can take the same settings ---------- */

const EQ_BANDS = { Low: 'LowFreq', Mud: 'MudFreq', Presence: 'PresFreq', High: 'HighFreq' };
const eqFits = new Map();
const eqAsked = s => ['eq', 'dyneq', 'preamp'].includes(s.role) && Object.entries(EQ_BANDS).some(([g, f]) => s.set?.[g]?.[0] && s.set[f]);
/** Asks the app, plugin by plugin, whether every band has a place there; `draw` after each answer. */
async function checkEqs(s, keys, draw, still) {
  const set = JSON.stringify(s.set), l = keys.filter(k => !eqFits.has(set + k));
  const one = async () => {
    for (let k; still() && (k = l.shift());) {
      let r;
      try { r = await api.post('/api/eq/fit', { family: k, role: s.role, set: s.set }); } catch { r = { ok: false }; }
      eqFits.set(set + k, r);
      if (still()) draw();
    }
  };
  await Promise.all([one(), one(), one()]);       // three at a time: every one opens a plugin
}
const eqFit = (s, k) => eqFits.get(JSON.stringify(s.set) + k);
/** The equalizers in groups: everything exact, everything but not exact, and – only when there is neither – the closest. */
function eqGroups(s, keys) {
  const got = keys.map(k => [k, eqFit(s, k)]), ok = got.filter(([, r]) => r?.ok && r.of > 0), all = ok.filter(([, r]) => r.placed === r.of);
  const exact = all.filter(([, r]) => !r.notes.length), near = all.filter(([, r]) => r.notes.length), best = Math.max(0, ...ok.map(([, r]) => r.placed));
  const some = !all.length && best ? ok.filter(([, r]) => r.placed === best) : [];
  return { groups: [['Same settings', exact], ['Every band, not exact', near], ['Closest, a band is missing', some]].filter(g => g[1].length), open: got.filter(([, r]) => !r).length, out: ok.length - all.length - some.length + got.filter(([, r]) => r && !(r.ok && r.of > 0)).length };
}
