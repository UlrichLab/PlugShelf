'use strict';
/* PlugShelf – the racks saved in Live's User Library, as chains in the list, no matter where they were built.
   They are read again whenever PlugShelf opens and whenever this page comes back to the front. A rack is loaded as the file it is;
   an exchanged plugin or a new macro goes into a copy, the original is never written to. */

const RK = { list: [], sig: '', busy: false, at: 0, edits: new Map(), plans: new Map() };
CHAIN_RUBRICS.push({ id: 'racks', name: 'My racks', group: 'own' });
CHAIN_PROOF.rack = ['Your rack', 'A rack from your User Library'];
CHAIN_SOURCES.unshift({ id: 'rack', name: 'My racks', subs: { fx: 'Audio effects', inst: 'Instruments', drum: 'Drums', midi: 'MIDI effects' } });
ORIGINS.push(['rack', 'My racks']);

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
    slots: x.devices.map((d, i) => ({ role: '', label: d.name, dev: i, home: d.family || '', gone: d.kind === 'vst3' && !d.family, top: d.top, branch: d.branch, nums: d.macros })) };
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
const rackSlotState = s => (s.swapped ? 'sub' : s.gone ? 'none' : 'ok');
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
      if (chainListOn()) renderChainList(); else if (S.view === 'chains') chainViewBar();
    }
  } catch { /* app busy: the next time the page comes to the front */ }
  RK.busy = false; RK.at = Date.now();
}

/* ---------- what is in a rack ---------- */

const rackOrderOf = id => {
  const x = RK.list.find(r => r.id === id), swaps = rackSwaps(id);
  return { id, swaps, roles: Object.fromEntries((x?.devices || []).map((d, i) => [i, rackRole(d.family)]).filter(e => e[1])), offer: !!settings().rackOffer };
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
  const to = c => (s._offers || []).find(o => o.title === c.title && o.text === c.text)?.macro, on = settings().rackOffer;
  const l = [...d.changed].sort((a, b) => !to(a) - !to(b)), shown = l.slice(0, 8).map(c => `<span class="chg${to(c) && on ? ' in' : ''}"${c.was ? ` title="A fresh ${esc(s.label)} has ${esc(c.was.trim())}"` : ''}>${to(c) ? `<i>${to(c)}</i>` : ''}${esc(c.title)} ${esc(c.text.trim())}</span>`).join('');
  return `${maps ? `<div class="cs-set mac">${maps}</div>` : ''}${shown ? `<small>${l.some(c => c.was) ? 'Changed, without a macro' : 'Without a macro'}</small><div class="cs-set">${shown}${l.length > 8 ? `<span class="chg" title="${esc(l.slice(8).map(c => `${c.title} ${c.text.trim()}`).join(', '))}">+${l.length - 8}</span>` : ''}</div>` : ''}`;
}
const slotNotes = s => (s._notes || []).map(n => `<p class="note">${esc(n)}</p>`).join('');
function rackSwapButton(r, s) {
  if (!canSwap(r, s)) return '';
  return `<div class="rkbtns"><button class="btn sm" data-rkswap="${s.dev}">Exchange…</button>${s.swapped ? `<button class="btn sm" data-rkback="${s.dev}">Back to ${esc(s.label)}</button>` : ''}</div>`;
}
/** Below the macros: the changed settings that fit on free ones. */
function rackOfferLine(ch) {
  const n = ch._plan?.offers?.length || 0;
  return n ? `<div class="autog rkoffer"><label class="check"><input type="checkbox" id="rackOffer" ${settings().rackOffer ? 'checked' : ''}> Changed settings on free macros</label><span>${n} ${n === 1 ? 'knob' : 'knobs'}. Loads as a copy, your rack stays as it is.</span></div>` : '';
}

/* ---------- loading and exchanging ---------- */

const rackEdited = r => Object.keys(rackSwaps(r.t.urack)).length > 0 || (!!settings().rackOffer && !!r.ch._plan?.offers?.length);
async function rackGo(r, name, load) {
  if (C.building) return;
  noteRecent(r);
  if (settings().rackOffer) await planRack(r);
  if (load && !rackEdited(r)) return loadUserRack(r.t.urack);
  C.building = true; C.buildText = 'Writing the rack…'; renderChainList();
  const swaps = r.ch.slots.filter(s => s.swapped).map(slotPlugin);
  let res;
  try { res = await api.post('/api/userracks/build', { ...rackOrderOf(r.t.urack), name: name || (swaps.length ? `${r.t.name} with ${swaps[0]}` : `${r.t.name} with macros`), load }); } catch { res = { ok: false, msg: 'PlugShelf is not responding' }; }
  C.building = false;
  RK.at = 0; await loadRackShelf(); renderChainList();
  if (!res.ok) return toast(res.msg || 'Cannot write the rack', 'err');
  if (!load) return toast(`Saved as “${res.name}” in your User Library.`, 'ok');
  toast(res.loaded ? `“${res.name}” → Live` : `Saved as “${res.name}”, but Live did not load it: ${res.msg || 'no answer'}`, res.loaded ? 'ok' : 'err', res.offline ? { label: 'Setup', fn: () => show('setup') } : null);
}
function rackEdit(r, dev, family) {
  const e = { ...rackSwaps(r.t.urack) };
  if (family && family !== r.t.slots[dev].home) e[dev] = { family, role: r.ch.slots[dev].role }; else delete e[dev];
  RK.edits.set(r.t.urack, e);
  CL.index = null; renderChainList();
}
/** A rack has no dice: its place is the list. */
function showRackRow(r) {
  if (docked()) return dockOpenChain(r);
  Object.assign(CL, { src: '', q: '', genre: '', origin: '', device: '', full: false, set: false, sel: r.key });
  if (chainListOn()) renderChainList(); else setChainView('list');
  $('#clRows .clrow.on')?.scrollIntoView({ block: 'center' });
}

$('#chains').addEventListener('click', e => {
  const d = e.target.closest('button')?.dataset || {}, r = chainListOn() && selectedChain();
  if ('tosong' in d) { settings().analysisView = 'song'; return show('analysis'); }
  if (!r?.t.urack) return;
  // the settings decide which plugins are offered, so they are read first
  if ('rkswap' in d) planRack(r).then(() => { const now = selectedChain(); if (now?.key === r.key && chainListOn()) openPicker(+d.rkswap, now.ch, k => rackEdit(now, +d.rkswap, k)); });
  if ('rkback' in d) rackEdit(r, +d.rkback, null);
});
$('#chains').addEventListener('change', e => {
  if (e.target.id !== 'rackOffer') return;
  settings().rackOffer = e.target.checked; saveUser(); renderChainDetail();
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
