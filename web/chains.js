'use strict';
/* PlugShelf – Chains tab. A chain is a typical signal flow (from chain-data.js) whose slots are
   filled with plugins from the library. Two dice:
   - "Roll plugins": same modules, every unlocked slot gets another plugin of the same kind.
   - "New chain": a new layout from the chosen category, then filled at random. */

const C = { genre: '', rubric: 'all', coll: '', chain: null, history: [], building: false, buildText: '' };
// Ableton rack export (.adg with macros). The format follows a rack Live 12.4 saved itself;
// set to false to fall back to loading the chain's plugins one by one.
const RACK_EXPORT = true;

// UA Console's channel-strip presets on this Mac become chains under "UAD Chains" (see chain-ua.js).
api.get('/api/uapresets').then(list => {
  uaRegister(list);
  roleCache = null;
  if (S.view === 'chains') renderChains();
}).catch(() => {});
let roleCache = null;

const DICE = '<svg viewBox="0 0 24 24"><rect x="3.5" y="3.5" width="17" height="17" rx="4"/><circle cx="8.5" cy="8.5" r="1.3" fill="currentColor"/><circle cx="15.5" cy="15.5" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="15.5" cy="8.5" r="1.3" fill="currentColor"/><circle cx="8.5" cy="15.5" r="1.3" fill="currentColor"/></svg>';
const LOCK = on => on
  ? '<svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg>'
  : '<svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 7.5-2"/></svg>';

// The library changed (rescan, category fixes, AAX switch): role lists must be rebuilt.
const _rebuildLibrary = rebuild;
rebuild = function () { _rebuildLibrary(); roleCache = null; };

function chainFam(f) {
  return { name: f.name, vendor: f.vendor, category: f.category, kind: f.kind, names: [...new Set(f.items.map(p => p.name))], jobs: f.jobs };
}

/* Plugins left out of chains: { family: { by, at } }. "check" – it could not be opened (crash, licence, hangs): tried again after
   three days, because a licence can come back. "you" – marked by hand: Live opens it, but it does not work here (demo over, no dongle). */
const OUT_DAYS = 3;
const leftOut = () => (settings().leftOut ||= {});
const isOut = k => { const o = leftOut()[k]; return !!o && (o.by === 'you' || Date.now() - o.at < OUT_DAYS * 864e5); };
const rackBad = () => new Set(Object.keys(leftOut()).filter(isOut));
function leaveOut(keys, by) {
  const add = (keys || []).filter(k => !isStockKey(k) && !isOut(k));
  if (!add.length) return;
  for (const k of add) leftOut()[k] = { by, at: Date.now() };
  devHits.clear();
  delete settings().rackBad;      // up to 0.7.0: a list that was never forgotten
  roleCache = null;
  saveUser();
}
const noteUnusable = keys => leaveOut(keys, 'check');
/** Gives plugins another try; the app forgets that they failed. */
async function useAgain(keys) {
  for (const k of keys) delete leftOut()[k];
  roleCache = null; macroPlans.clear(); devHits.clear();
  saveUser();
  try { await api.post('/api/rack/retry', { families: keys }); } catch { /* tried again when the mark in the app runs out */ }
}
const canServe = k => { const f = S.famBy.get(k); return !!f && f.loadable && !isOut(k) && (isStockKey(k) || f.items.some(p => p.format === 'VST3' && usable(p))); };
/** Puts the next best plugin where one is gone, has no licence or does not open. Returns what was swapped: [{ from, to }]. */
function healChain(ch) {
  if (!S.fams.length) return [];
  if (ch.slots.some(s => s.family && !canServe(s.family))) devHits.clear();      // it may still hold what is gone now
  const out = [];
  ch.slots.forEach((s, i) => {
    if (!s.family || canServe(s.family) || (isStockKey(s.family) && !S.stock.length)) return;
    const used = new Set(ch.slots.filter(x => x !== s).map(x => x.family).filter(Boolean)), from = s.family;
    s.family = null; s.preset = null;
    const k = fixedPick(s, used, String(ch.template) + i);
    s.family = k && canServe(k) ? k : null;
    out.push({ from: S.famBy.get(from)?.name || from.split(':').pop(), to: s.family ? S.famBy.get(s.family).name : '' });
  });
  return out;
}
const healText = l => l.map(x => x.to ? `${x.from} cannot be opened here – ${x.to} takes its place.` : `${x.from} cannot be opened here, and there is nothing similar to take its place.`).join(' ');

/** role -> family keys of loadable, visible effect plugins that fit it */
function roleIndex() {
  const sig = S.user.hidden.join(',') + '|' + settings().showAAX + '|' + [...rackBad()].join(',');
  if (roleCache && roleCache.sig === sig) return roleCache.map;
  // only plugins that can go into the Ableton rack as VST3; Live's own devices belong to the stock chains (stockFor)
  const bad = rackBad();
  const fx = S.fams.filter(f => f.loadable && showable(f) && !S.user.hidden.includes(f.key) && !bad.has(f.key) && f.kind !== 'inst' && f.items.some(p => p.format === 'VST3' && usable(p)));
  const map = {};
  for (const r of Object.keys(CHAIN_ROLES)) map[r] = fx.filter(f => chainRoleFits(r, chainFam(f))).map(f => f.key);
  // instruments: an Instrument Rack needs the VST3
  map.inst = S.fams.filter(f => f.loadable && showable(f) && !S.user.hidden.includes(f.key) && !bad.has(f.key) && f.kind === 'inst'
    && f.items.some(p => p.format === 'VST3' && usable(p))).map(f => f.key);
  roleCache = { sig, map };
  return map;
}

function slotWeight(key, slot) {
  const f = S.famBy.get(key);
  if (!f) return 0;
  let w = 1;
  if (slot.prefer && new RegExp(slot.prefer, 'i').test([f.name, ...f.items.map(p => p.name)].join(' '))) w *= 4;
  if (S.user.favs.includes(key)) w *= 2.5;
  if (slot.favor && new RegExp(slot.favor, 'i').test(f.vendor + ' ' + f.name)) w *= 4;
  if ((slot.role === 'eq' || slot.role === 'dyneq') && isTopEq(f)) w *= 3;
  w *= 1 + Math.min(2, Math.log2(1 + useCount(key)) / 3);      // often used: up to three times as likely
  return w;
}

const famText = f => [f.vendor, f.name, ...f.items.map(p => p.name)].join(' ');

/** The newest FabFilter Pro-Q in this library that can go into a rack. */
function newestProQ() {
  const eqs = roleIndex().eq || [];
  if (roleCache.proq === undefined) roleCache.proq = newestOnly(eqs.filter(k => /^(fabfilter )?pro-?q\b/i.test(S.famBy.get(k)?.name || '')))[0] || null;
  return roleCache.proq;
}
/** EQs the user prefers: the newest Pro-Q and the Weiss EQs – first in every EQ list. */
const isTopEq = f => !!f && (/weiss eq/i.test(f.name) || f.key === newestProQ());
/** What stands in for a clean EQ that is not installed (Weiss, bx_digital …): the newest Pro-Q, whose bands are opened to fit.
    A mid/side slot only takes an EQ that can do it, in the end Live's own EQ Eight. `slot.family` is the plugin being swapped, if any. */
function eqStandIn(slot) {
  if (slot.role !== 'eq' || !slot.device || slot.live) return null;
  const ms = (slot.macros || []).some(m => /^(Mid|Side) /.test(m));
  if (!ms && !/weiss|pro-?q|bx_digital|kirchhoff|linear.?phase|ozone(?!.*vintage).*eq/i.test(slot.label + ' ' + slot.device)) return null;
  const q = newestProQ();
  if (q && slot.family !== q) return q;
  if (!ms) return null;
  const able = (roleIndex().eq || []).filter(k => k !== slot.family && /bx_digital v3$|weiss eq/i.test(S.famBy.get(k)?.name || ''));
  return able[0] || (S.famBy.has(stockKey('EQ Eight')) ? stockKey('EQ Eight') : null);
}
/** An older FabFilter version (Pro-Q 3) gives way to the newest one installed (Pro-Q 4). */
function newestOnly(keys) {
  const base = n => n.toLowerCase().replace(/^fabfilter\s+/, '').replace(/\s*\d+$/, '');
  const ver = n => +(n.match(/(\d+)$/) || [0, 0])[1];
  const best = new Map();
  for (const k of keys) { const f = S.famBy.get(k); if (!f || f.vendor !== 'FabFilter') continue; const b = base(f.name); if (!best.has(b) || ver(f.name) > ver(S.famBy.get(best.get(b)).name)) best.set(b, k); }
  return keys.filter(k => { const f = S.famBy.get(k); return !f || f.vendor !== 'FabFilter' || best.get(base(f.name)) === k; });
}

/** Plugins in the library that emulate the slot's named hardware (any role), e.g. every 1176 model. */
function deviceMatches(slot) {
  if (!slot.device) return [];
  const re = new RegExp(slot.device, 'i');
  // Surround versions (Waves 360, 5.1) never stand in for stereo hardware.
  return S.fams.filter(f => f.loadable && f.kind !== 'inst' && showable(f) && !S.user.hidden.includes(f.key)
    && f.items.some(p => p.format === 'VST3' && usable(p)) && !rackBad().has(f.key)
    && re.test(famText(f)) && !/\b360\b|\b5\.[01]\b|\blfe/i.test(famText(f))).map(f => f.key);
}

/** Does the plugin in this slot stand in for the named hardware rather than emulate it? */
function isSubstitute(slot, f) {
  return !!(slot.device && f && !new RegExp(slot.device, 'i').test(famText(f)));
}

const DICE_FROM = [['', 'All', 'Any plugin that fits, the ones you use often a little more likely'], ['favs', 'Favourites', 'Your favourites, wherever one of them fits'],
  ['used', 'Most used', 'What you use most of each kind'], ['rare', 'Rarely used', 'What you own but hardly ever use']];
/** The kind of plugins the user wants (settings().dice), best first. Where none of them fits, the list stays empty and the usual choice applies. */
function diceSort(keys) {
  const how = settings().dice, n = useCount;
  if (how === 'favs') return keys.filter(k => S.user.favs.includes(k));
  if (how === 'used') return keys.filter(n).sort((a, b) => n(b) - n(a)).slice(0, 5);
  if (how !== 'rare') return [];
  const least = Math.min(...keys.map(n));
  return keys.filter(k => n(k) === least);
}
function diceFrom(slot, exclude) {
  // a plugin with a preset, a mid/side equalizer or a Live device is part of what the chain is
  if (!settings().dice || slot.live || slot.core || (slot.macros || []).some(m => /^(Mid|Side) /.test(m))) return null;
  // an older version that is a favourite or in use is meant; of the others only the newest
  const may = l => (settings().dice === 'rare' ? newestOnly : x => x)(l.filter(k => S.famBy.has(k) && !exclude.has(k) && (!slot.only || new RegExp(slot.only, 'i').test(famText(S.famBy.get(k))))));
  for (const l of [deviceMatches(slot), roleIndex()[slot.role] || []]) { const hit = diceSort(may(l)); if (hit.length) return hit[Math.floor(Math.random() * hit.length)]; }
  return null;
}
const diceSwitch = () => `<div class="seg dicefrom" role="group" aria-label="Plugins the dice take">${DICE_FROM.map(([k, l, tip]) => `<button data-dicefrom="${k}" class="${(settings().dice || '') === k ? 'on' : ''}" aria-pressed="${(settings().dice || '') === k}" title="${tip}">${l}</button>`).join('')}</div>`;

/** A random plugin for a slot, weighted towards plugins made for the job; avoids `exclude`.
    A slot that names hardware takes an emulation of it whenever there is one. */
let pickForSlot = function (slot, exclude) {
  const from = diceFrom(slot, exclude);
  if (from) return from;
  // a stock chain: the Live device it was made for, or (rolled again) another one of its kind
  if (slot.live) {
    const meant = stockKey(slot.live), fit = stockFor(slot.role);
    if (!slot.family && S.famBy.has(meant)) return meant;
    const others = fit.filter(k => k !== slot.family);
    return others.length ? others[Math.floor(Math.random() * others.length)] : slot.family || null;
  }
  const own = newestOnly(deviceMatches(slot)), left = own.filter(k => !exclude.has(k));
  // a unit that is named twice in a chain may use the same plugin twice; a plugin that is rolled away stays away
  const dev = left.length || slot.family ? left : own;
  if (dev.length) {
    // The plugin named exactly like the slot (e.g. "Weiss DS1-MK3") is the one meant; other emulations get a chance.
    const norm = x => String(x).toLowerCase().replace(/[^a-z0-9]/g, '');
    const lbl = norm(slot.label);
    const exact = k => { const n = norm(S.famBy.get(k).name); return n.length > 3 && (lbl.includes(n) || n.includes(lbl)); };
    const ws = dev.map(k => slotWeight(k, slot) * (exact(k) ? 8 : 1));
    let r = Math.random() * ws.reduce((a, b) => a + b, 0);
    for (let i = 0; i < dev.length; i++) { r -= ws[i]; if (r <= 0) return dev[i]; }
    return dev[dev.length - 1];
  }
  const standIn = eqStandIn(slot);
  if (standIn) return standIn;
  const all = (roleIndex()[slot.role] || []).filter(k => S.famBy.has(k));
  let pool = newestOnly(all.filter(k => !exclude.has(k)));
  if (!pool.length) pool = all.filter(k => k !== slot.family);
  // Named hardware that is missing, or a style nothing here has: the closest kind (see chain-standins.js).
  const styleless = slot.prefer && !slot.only && !pool.some(k => new RegExp(slot.prefer, 'i').test(famText(S.famBy.get(k))));
  const close = slot.device || styleless ? standIns(slot, exclude) : [];
  if (close.length) pool = close;
  if (!pool.length) return slot.family || stockStandIn(slot.role);
  // A slot that names a maker (the UAD chains) picks from that maker's plugins whenever there are any.
  if (slot.only && !close.length) {
    const re = new RegExp(slot.only, 'i');
    const own = pool.filter(k => { const f = S.famBy.get(k); return re.test(f.vendor + ' ' + f.name); });
    if (own.length) pool = own;
  }
  // Mostly stay true to the slot's style (a "fast" compressor is usually a 1176 type), sometimes surprise.
  if (slot.prefer && !close.length) {
    const re = new RegExp(slot.prefer, 'i');
    const styled = pool.filter(k => { const f = S.famBy.get(k); return re.test([f.name, ...f.items.map(p => p.name)].join(' ')); });
    // A stand-in for named hardware should be the same kind of thing (another FET compressor, another plate).
    if (styled.length && (slot.only || slot.device || Math.random() < 0.8)) pool = styled;
  }
  const ws = pool.map(k => slotWeight(k, slot));
  let r = Math.random() * ws.reduce((a, b) => a + b, 0);
  for (let i = 0; i < pool.length; i++) { r -= ws[i]; if (r <= 0) return pool[i]; }
  return pool[pool.length - 1];
};

const SET_NAMES = { MudQ: 'Low mids Q', PresQ: 'Presence Q', 'Low Ctrl': 'Low control', 'LowMid Ctrl': 'Low-mid control', 'Harsh Ctrl': 'Harsh control', 'High Ctrl': 'High control', MidThresh: 'Mid threshold', HighThresh: 'High threshold', MidRatio: 'Mid ratio', HighRatio: 'High ratio', HighSplit: 'High band from', BandLow: 'Band from', BandHigh: 'Band to', LowThresh: 'Low threshold', LowRatio: 'Low ratio', LowSplit: 'Low band up to', LowFreq: 'Low at', HighFreq: 'High at', PresFreq: 'Presence at', MudFreq: 'Low mids at', Mud: 'Low mids', BassMono: 'Mono below', BoomFreq: 'Boom at', HPF: 'High-pass', Thresh: 'Threshold', Ratio: 'Ratio', Attack: 'Attack', Release: 'Release', Mix: 'Mix', Decay: 'Decay', PreDly: 'Pre-delay', Feedback: 'Feedback', Ceiling: 'Ceiling' };
function setLabel(k, [v, unit]) {
  const n = String(v);
  if (/Ratio$/.test(k)) return `${k === 'Ratio' ? '' : SET_NAMES[k] + ' '}${n}:1`;
  return `${SET_NAMES[k] || k} ${n}${unit === '%' ? ' %' : unit ? ' ' + unit : ''}`;
}

function rubricName(id) { return (CHAIN_RUBRICS.find(r => r.id === id) || {}).name || id; }
/* Three questions from top to bottom, and every answer goes with every other: which genre, what the chain is for,
   and where it comes from or what it is made of (stock plugins for shakers, UAD for the mix bus …). */
const PURPOSES = ['all', 'synth', 'vocals', 'drums', 'perc', 'shakers', 'bass', 'instr', 'lead', 'returns', 'mod', 'sounddesign', 'experimental', 'mixbus', 'master'];
const PURPOSE_NAMES = { all: 'Everything' };
const PURPOSE_TIPS = { synth: 'The synth, organ or shaker instrument is part of the chain, followed by its effects', instr: 'Effects for guitars, keys and synths you already have on a track – no instrument inside' };
const COLLECTIONS = [
  ['', 'All collections', () => true, ''],
  ['famous', 'Famous Chains', t => (t.also || []).includes('famous'), 'After well-known records, engineers and mastering rooms'],
  ['stock', 'Stock Plugins', t => t.rubric === 'stock', 'Made only of Live’s own devices'],
  ['uad', 'UAD Chains', t => t.rubric === 'uad', 'Made of UAD plugins: PlugShelf’s own and the channel-strip presets of your UA Console'],
  ['mine', 'My Chains', t => !!t.mine, 'Chains you saved, with your plugins, presets and knob positions, and chains from friends'],
  ['fav', 'Favourites', t => chainFavs().includes(chainKey(t)), 'Chains you marked with a star in the list'],
];
const inColl = (t, c) => (COLLECTIONS.find(x => x[0] === c) || COLLECTIONS[0])[2](t);
const inChoice = (t, g = C.genre, r = C.rubric, c = C.coll) => inGenre(t, g) && chainInRubric(t, r) && inColl(t, c);
const chainCount = (g, r, c) => CHAIN_TEMPLATES.filter(t => inChoice(t, g, r, c)).length;
/** Each number says how many chains there are together with what is chosen in the other two levels. */
function chainTiles() {
  const tile = (level, id, name, n, on, tip) => `<button class="ctile${on ? ' on' : ''}${n ? '' : ' nil'}" data-level="${level}" data-id="${id}" aria-pressed="${on}" title="${esc((tip || name) + (n ? '' : ' – none together with your other choices; a click drops the one that does not fit'))}"><span>${esc(name)}</span><b>${n}</b></button>`;
  const genres = [{ id: '', name: 'All genres' }, ...CHAIN_RUBRICS.filter(r => r.group === 'genre'), { id: 'any', name: 'All-round', tip: 'Chains that fit any style' }];
  return `<div class="ctiles">
    <h5>Genre</h5><div class="cgrid">${genres.map(g => tile('genre', g.id, g.name, chainCount(g.id, C.rubric, C.coll), C.genre === g.id, g.tip)).join('')}</div>
    <h5>Chain for</h5><div class="cgrid for">${PURPOSES.map(id => tile('rubric', id, PURPOSE_NAMES[id] || rubricName(id), chainCount(C.genre, id, C.coll), C.rubric === id, PURPOSE_TIPS[id])).join('')}</div>
    <h5>Collection</h5><div class="cgrid five six">${COLLECTIONS.map(([id, name, , tip]) => tile('coll', id, name, chainCount(C.genre, C.rubric, id), C.coll === id, tip)).join('')}</div>
  </div>`;
}
/** A tile was clicked. Where the new choice has nothing in common with the others, as few of them as possible give way, the lowest level first. */
function chooseLevel(level, id) {
  C[level] = id;
  const none = () => !chainCount(C.genre, C.rubric, C.coll);
  const all = { coll: '', rubric: 'all', genre: '' }, others = Object.keys(all).filter(l => l !== level), was = { ...C };
  for (const give of [[others[0]], [others[1]], others]) {
    if (!none()) break;
    for (const l of others) C[l] = give.includes(l) ? all[l] : was[l];
  }
  if (none()) {      // e.g. no favourites yet
    for (const l of Object.keys(all)) C[l] = l === level ? all[l] : was[l];
    if (none()) C.coll = '';
    toast(id === 'fav' ? 'No favourites yet. Open the list and click ☆ on a chain.' : id === 'mine' ? 'No chains of your own yet. Click “My Chains” next to a chain to save it or to open a chain file.' : 'There is no chain of this kind.', '');
    return renderChains();
  }
  rollChain();
}
/** "Techno · Drums · Stock Plugins": what New chain rolls from. */
const rollName = () => [C.genre && (C.genre === 'any' ? 'All-round' : rubricName(C.genre)), C.rubric !== 'all' && (PURPOSE_NAMES[C.rubric] || rubricName(C.rubric)), C.coll && COLLECTIONS.find(x => x[0] === C.coll)[1]].filter(Boolean).join(' · ') || 'All chains';
/** What was chosen last. Up to 0.7.0 all three levels were one list of categories. */
function readChoice() {
  const r = settings().chainRubric || 'all', g = settings().chainGenre || '', c = settings().chainColl || '';
  const genre = id => id === 'any' || CHAIN_RUBRICS.some(x => x.id === id && x.group === 'genre'), coll = id => COLLECTIONS.some(x => x[0] === id);
  C.genre = genre(g) ? g : genre(r) ? r : '';
  C.rubric = PURPOSES.includes(r) ? r : 'all';
  C.coll = r.startsWith('ua-') || c === 'ua' ? 'uad' : c && coll(c) ? c : r && coll(r) ? r : '';
}
/** A chain opened from the list: only the choices it does not belong to are dropped. */
function choiceFits(t) {
  if (!inGenre(t, C.genre)) C.genre = '';
  if (!chainInRubric(t, C.rubric)) C.rubric = 'all';
  if (!inColl(t, C.coll)) C.coll = '';
}

function remember() {
  if (C.chain) { delete C.chain.browsed; C.history.push(JSON.stringify(C.chain)); }
  // the list is about to show another chain: the own rack waits in the Builder
  if (C.chain?.built && C.chain.slots.length && chainListOn()) settings().built = C.chain;
  if (C.history.length > 30) C.history.shift();
}

function persistChain() {
  settings().chain = C.chain;
  settings().chainRubric = C.rubric;
  settings().chainGenre = C.genre;
  settings().chainColl = C.coll;
  saveUser();
}

/* ---------- maker presets (loaded into the plugin inside the rack) ---------- */

const presetCache = new Map();
function presetsFor(key) {
  if (!presetCache.has(key)) presetCache.set(key, api.get('/api/presets?family=' + encodeURIComponent(key)).then(r => r.presets || []).catch(() => []));
  return presetCache.get(key);
}
/** Does the slot take a maker preset? Instruments and slots of preset chains (`pre`) do. */
let wantsPreset = s => s.role === 'inst' || !!s.pre || !!s.pcat;
/** A random preset of the slot's kind (`pcat`: category / type / name), else any. */
let pickPreset = async function (s, choose = pool => pool[Math.floor(Math.random() * pool.length)]) {
  if (!s.family || !wantsPreset(s)) { s.preset = null; return; }
  const list = await presetsFor(s.family);
  if (!list.length) { s.preset = null; return; }
  const re = s.pcat ? new RegExp(s.pcat, 'i') : null;
  const fit = re ? list.filter(p => re.test(p.category + ' ' + p.type + ' ' + p.name)) : list;
  const pool = fit.length ? fit : (s.role === 'inst' ? [] : list);
  const p = pool.length ? choose(pool) : null;
  s.preset = p ? { path: p.path, name: p.name, category: p.category, type: p.type, info: p.info } : null;
};
async function fillPresets(indices) {
  const ch = C.chain;
  await Promise.all(indices.map(i => ch.slots[i] && pickPreset(ch.slots[i])));
  // a slot with a Live Drum Rack as fallback (e.g. Shimmer Shake Strike missing) uses that rack instead
  for (const i of indices) { const s = ch.slots[i]; if (s && s.core && s.role === 'inst' && !s.preset) s.family = null; }
  if (C.chain !== ch) return;
  persistChain();
  renderChains();
}

/* ---------- the two randomizers ---------- */

/** Same modules, other plugins: every unlocked slot changes to another plugin of its kind. */
function rollPlugins() {
  if (!C.chain) return rollChain();
  if (C.chain.urack) return rackRoll();
  remember();
  const slots = C.chain.slots;
  slots.forEach((s, i) => {
    if (s.locked) return;
    const others = new Set(slots.filter((_, j) => j !== i).map(x => x.family).filter(Boolean));
    if (s.family) others.add(s.family);
    s.family = pickForSlot(s, others);
  });
  persistChain();
  renderChains(true);
  fillPresets(slots.map((s, i) => (!s.locked && wantsPreset(s) ? i : -1)).filter(i => i >= 0));
}

/** A chain's slot from its template, still without a plugin. */
let slotFrom = s => ({ role: s.role, label: s.label, ...(s.path ? { path: s.path } : {}), tip: s.tip || '', prefer: s.prefer ? s.prefer.source : '', only: s.only ? s.only.source : '',
  pcat: s.pcat ? s.pcat.source : '', pre: !!s.pre, favor: s.favor ? s.favor.source : '', core: s.core || '',
  device: s.device ? s.device.source : '', set: s.set || null, macros: s.macros || null, range: s.range || null, exact: !!s.exact, family: null, locked: false,
  ...(s.live ? { live: s.live, base: s.base || '', raw: s.raw || null } : {}) });

/** A chain made from a template, with these slots. */
const chainFrom = (t, slots, missing = []) => normPaths({ template: t.id, rubric: t.rubric, also: t.also || [], name: t.name, desc: t.desc, src: t.src || '', slots, missing, ...(t.paths ? { paths: t.paths.map(p => ({ ...p })) } : {}) });

/** A new layout from the chosen category (or any), filled at random. */
function rollChain() {
  const idx = roleIndex();
  const list = chainListOn() && !docked() && CL.rows.length > 0;
  let pool = list ? CL.rows.map(r => r.t) : CHAIN_TEMPLATES.filter(t => inChoice(t));
  if (pool.length > 1 && C.chain) pool = pool.filter(t => t.id !== C.chain.template);
  if (!pool.length) return toast('No template for this category.', 'err');
  const t = pool[Math.floor(Math.random() * pool.length)];
  if (list) { CL.sel = chainKey(t); markRow(true); }
  if (t.urack) return takeRow(CL.rows.find(r => r.t === t));
  if (t.rubric === 'stock' && !S.stock.length) return toast('Open Live once so PlugShelf knows which devices your edition has.', 'err');
  const possible = t.slots.filter(s => s.live ? S.famBy.has(stockKey(s.live)) || stockFor(s.role).length : s.core || (idx[s.role] || []).length || deviceMatches({ device: s.device ? s.device.source : '' }).length || stockStandIn(s.role));
  let chosen = possible.filter(s => Math.random() < (s.opt ?? 1));
  if (chosen.length < Math.min(2, possible.length)) chosen = possible;
  remember();
  const slots = chosen.map(slotFrom);
  const used = new Set();
  for (const s of slots) { s.family = pickForSlot(s, used); if (s.family) used.add(s.family); }
  const missing = t.slots.filter(s => !possible.includes(s)).map(s => CHAIN_ROLES[s.role].name);
  C.chain = chainFrom(t, slots, [...new Set(missing)]);
  persistChain();
  renderChains(true);
  fillPresets(slots.map((s, i) => (wantsPreset(s) ? i : -1)).filter(i => i >= 0));
}

function rollSlot(i) {
  const s = C.chain.slots[i];
  remember();
  const others = new Set(C.chain.slots.map(x => x.family).filter(Boolean));
  s.family = pickForSlot(s, others);
  s.preset = null;
  persistChain();
  renderChains();
  flashSlot(i);
  if (wantsPreset(s)) fillPresets([i]);
}

function flashSlot(i) {
  const el = $(`.cslot[data-i="${i}"]`);
  if (el) { el.classList.remove('rolled'); void el.offsetWidth; el.classList.add('rolled'); }
}

function undoChain() {
  const prev = C.history.pop();
  if (!prev) return;
  C.chain = JSON.parse(prev);
  if (C.chain.urack) { RK.edits.set(C.chain.urack, C.chain.swaps || {}); CL.index = null; }
  if (chainListOn()) { CL.sel = C.chain.key || CHAIN_TEMPLATES.filter(t => t.id === C.chain.template).map(chainKey)[0] || null; markRow(true); }
  persistChain();
  renderChains();
}

/* ---------- rendering ---------- */

const picFace = pic => `<div class="cs-face pic"><img class="bg" src="${esc(pic)}${pic.includes("?") ? "&" : "?"}s=blur" alt="" decoding="async"><img class="fg" src="${esc(pic)}${pic.includes("?") ? "&" : "?"}s=tile" alt="" decoding="async"></div>`;
function slotFace(f) {
  if (!f) return '<div class="cs-face none">No matching plugin installed</div>';
  const pic = picsOn() && S.pics.thumbs[f.key];
  const c = cat(f.category);
  if (pic) return picFace(pic);
  return `<div class="cs-face plate" style="--h:${c.hue}"><span class="fv">${esc(f.vendor)}</span><span class="fn">${esc(f.name)}</span>${svg(c.i, 'wm')}</div>`;
}

/* ---------- pictures for the plugins in the chain ---------- */
// The slots show the same pictures as the library. A plugin in the chain without a picture gets one
// taken in the background (at most once per session); the slot swaps to it as soon as it is there.
const chainPicTried = new Set();
let chainPicTimer;
function chainPics(now = false) {
  clearTimeout(chainPicTimer);
  if (!picsOn() || !C.chain || S.view !== 'chains') return;
  const keys = [...new Set(C.chain.slots.map(s => s.family).filter(Boolean))].filter(k => {
    const f = S.famBy.get(k);
    return f && !S.pics.thumbs[k] && !S.pics.failed[k] && !chainPicTried.has(k) && hostable(f);
  });
  if (!keys.length) return;
  // The app runs one capture batch at a time: try again once the running one is done.
  if (S.capture?.running) { chainPicTimer = setTimeout(chainPics, 2500); return; }
  // while the user only looks through the list, no plugin is opened for its picture
  if (C.chain.browsed && !now) { chainPicTimer = setTimeout(chainPics, 1500, true); return; }
  keys.forEach(k => chainPicTried.add(k));
  api.post('/api/capture', { families: keys }).then(r => { if (r.ok && r.queued) watchCapture(); }).catch(() => {});
}

// New pictures arrived: swap them into the chain slots, next to the library's own refresh.
const _refreshCards = refreshCards;
refreshCards = function (keys) {
  _refreshCards(keys);
  if (!C.chain) return;
  for (const el of $$('.cslot')) {
    const s = C.chain.slots[+el.dataset.i];
    const face = el.querySelector('.cs-face');
    const f = s && keys.includes(s.family) && S.famBy.get(s.family);
    if (!f || !face) continue;
    const t = document.createElement('div');
    t.innerHTML = slotFace(f);
    face.replaceWith(t.firstElementChild);
  }
};

const INIT_BUTTON = '<button class="btn" id="initChain" title="Start with an empty rack">Init</button>';
const newChainButton = list => `<button class="btn dicebtn" id="rollChain" title="${list ? 'A random one of the chains in the list above, with random plugins' : `A new layout from “${esc(rollName())}”`}">${DICE}Random chain</button>`;
/** The star and the own lists, for the chain below the list. */
const stageButtons = () => { const r = selectedChain(); return r ? `<button class="btn star${chainFavs().includes(r.key) ? ' on' : ''}" data-clfav title="Favourite (F)">${STAR}</button><button class="btn" data-cltolist title="Add this chain to one of your lists (L)">+ List</button><button class="btn" data-tobuilder title="Open this chain in the Builder to add plugins">Builder</button>` : ''; };

function renderChains(animate = false) {
  const el = $('#chains');
  if (!el) return;
  if (!S.lib) { el.innerHTML = '<div class="empty"><h3>No scan yet</h3></div>'; return; }
  if (!C.chain && settings().chain) { C.chain = settings().chain; readChoice(); }
  // the list keeps its rows while the chain below it changes
  const list = chainListOn();
  if (list && (docked() || !$('#clStage') || CL.drawn !== chainIndex())) return renderChainList();
  if (!list) el.classList.remove('aslist');
  const out = list ? $('#clStage') : el;
  if (!C.chain) { list ? rollChain() : initChain(); return; }
  if (C.chain.urack) return renderRackCards(out, list, animate);
  const ch = C.chain;
  const idx = roleIndex();
  // A saved chain can hold a plugin that is gone, hidden or no longer usable on this Mac
  // (Intel-only, AAX-only, rejected by Live): give that slot another plugin of its kind.
  let swapped = false;
  ch.slots.forEach(s => {
    const f = s.family && S.famBy.get(s.family);
    if (!s.family || (f && canServe(f.key) && (s.live || !S.user.hidden.includes(f.key)))) return;
    if (isStockKey(s.family) && !S.stock.length) return;      // Live's device list is still loading
    const k = pickForSlot(s, new Set(ch.slots.map(x => x.family).filter(Boolean)));
    s.family = k && S.famBy.get(k)?.loadable ? k : null;
    swapped = true;
  });
  if (swapped) persistChain();
  normPaths(ch);
  nameBuilt(ch);
  // macros per module are worked out again for the current plugins (planMacros, cached per layout)
  delete ch._auto; delete ch._levels;
  ch.slots.forEach(s => { delete s._macros; delete s._numbers; delete s._names; delete s._values; delete s._knobs; });
  const cards = ch.slots.map((s, i) => {
    const f = s.family && S.famBy.get(s.family);
    const count = s.live ? stockFor(s.role).length : (idx[s.role] || []).length;
    return `<div class="cslot${s.locked ? ' locked' : ''}" data-i="${i}" style="--h:${f ? cat(f.category).hue : 220};--m:${moduleHue(i)}">
      <div class="cs-top"><span class="num">${i + 1}</span><span class="role" title="${esc(s.label)}">${esc(s.device ? CHAIN_ROLES[s.role]?.name || s.label : s.label)}</span>
        <button class="cs-lock" data-lock title="${s.locked ? 'Unlock' : 'Lock – stays put when you roll'}">${LOCK(s.locked)}</button></div>
      <button class="cs-main" data-pick title="Pick another plugin">${!f && s.core ? `<div class="cs-face none">Live Drum Rack – ${esc(s.core)}</div>` : slotFace(f)}
        <div class="cs-name"><b>${esc(f ? f.name : s.core || '—')}</b><small>${esc(f ? f.vendor : s.core ? 'Live Drum Rack (Core Library)' : CHAIN_ROLES[s.role]?.name || '')}</small></div></button>
      ${f && wantsPreset(s) ? `<button class="cs-preset" data-preset title="Pick a preset">${s.preset ? `<b>Preset</b> ${esc(s.preset.name)}<small>${esc(s.preset.type || s.preset.category || '')}</small>` : '<b>Preset</b> <small>none for this plugin – default sound</small>'}</button>` : ''}
      ${slotInfo(s, ch)}
      <div class="cs-acts">
        <button data-roll title="Roll only this module (${count} to choose from)">${DICE}</button>
        <button data-left title="Move earlier" ${movable(ch, i, -1) ? '' : 'disabled'}>‹</button>
        <button data-right title="Move later" ${movable(ch, i, 1) ? '' : 'disabled'}>›</button>
        <button data-del title="Remove module">×</button>
        <span class="cnt">${count}</span>
      </div>
    </div>`;
  });

  out.innerHTML = `
  ${list || ch.built || docked() ? '' : findBox() + chainTiles()}
  <div class="chaininfo">
    <div class="ci-text">
      <small>${ch.built ? 'Your own rack' : [...new Set([ch.rubric, ...(ch.also || []).filter(x => x !== 'famous')].map(r => esc(rubricName(r))))].join(' · ')} · ${ch.slots.length} module${ch.slots.length === 1 ? '' : 's'}</small>
      <h1>${ch.built ? `<span data-rackname title="Double-click to rename">${esc(ch.name)}</span>` : esc(ch.name)}</h1>
      ${originalChain(ch) || `<p>${esc(ch.desc || '')}</p>${ch.src ? `<p class="src">Source: ${esc(ch.src)}</p>` : ''}`}
      <p class="rackprog" id="rackProg" ${C.building ? '' : 'hidden'}>${esc(C.buildText || 'Building the rack…')}</p>
      ${ch.missing?.length ? `<p class="src">Left out because no matching plugin is installed: ${esc(ch.missing.join(', '))}</p>` : ''}
    </div>
    <div class="btns">
      <button class="btn" id="undoChain" ${C.history.length ? '' : 'disabled'} title="Previous chain">↶ Back</button>
      ${list ? '' : INIT_BUTTON}${newChainButton(list)}
      <button class="btn dicebtn" id="rollPlugins" ${ch.slots.length ? '' : 'disabled'} title="Same modules, each gets another plugin of its kind">${DICE}Roll plugins</button>
      ${diceSwitch()}
      ${list ? '<button class="btn" id="addSlot" title="Add a module at the end">+ Module</button>' : ''}
      <button class="btn" id="addPath" ${pathsOf(ch).length < PATH_MAX && ch.slots.some(s => s.role !== 'inst') ? '' : 'disabled'} title="${pathsOf(ch).length ? 'One more path next to the others' : 'Runs the effects next to the untouched signal, each with its own level'}">+ Path</button>
      <span class="bsep"></span>${list ? stageButtons() : ''}
      <button class="btn" id="myBtn" title="Save this chain with your plugins and settings, share it as a file, or open one">${svg('<path d="M6 4h12v16l-6-4-6 4z"/>')}My Chains</button>
      ${RACK_EXPORT ? `<button class="btn" id="saveChain" ${ch.slots.some(s => s.family) && !C.building ? '' : 'disabled'} title="Saves an Ableton Audio Effect Rack with mapped macros to your User Library">Save as Ableton rack</button>` : ''}
      <button class="btn pri" id="loadChain" ${ch.slots.some(s => s.family) && !C.building ? '' : 'disabled'} title="${RACK_EXPORT ? 'Builds the rack and loads it onto the selected track in Live' : 'Loads the plugins in this order onto the selected track in Live'}">${svg('<path d="M12 4v12M6 10l6 6 6-6M4 20h16"/>')}Load in Live</button>
    </div>
  </div>
  ${list ? flowHtml(ch, cards, animate) : `<div class="bench${pathsOf(ch).length ? '' : ' tight'}"><div>${flowHtml(ch, cards, animate)}</div>${PLUS_STRIP}</div>`}
  ${ch.slots.length ? `<div class="cfoot">${miniRack(ch)}${ch.built ? '' : chainAlso(ch)}</div>` : ''}
  ${rackBad().size ? `<p class="hint chainhint">${rackBad().size} plugin${rackBad().size === 1 ? ' is' : 's are'} left out of chains because ${rackBad().size === 1 ? 'it does' : 'they do'} not work here. <button class="linkbtn" id="showOut">Show</button></p>` : ''}
  ${list || ch.built || docked() ? '' : `<p class="hint chainhint">Click a plugin to pick another one. The lock keeps a module when you roll. “Load in Live” builds an Ableton rack (VST3 plugins and Live’s own devices, key knobs on named macros at the starting values) and puts it on the selected track.</p>`}`;
  flowColumns();
  chainPics();
  planMacros();
  chainViewBar();
}

/* ---------- guide below the chain ---------- */

/** What to adjust when using the chain for its purpose – by category, then per module. */
const CHAIN_ADJUST = {
  stock: ['These chains need nothing but Live. Devices that your edition of Live does not have are replaced or left out.',
    'Parallel paths are done with the Dry/Wet of each device, so the whole chain stays one line.',
    'Match the output to the bypassed level before judging: louder always sounds better at first.'],
  vocals: ['Set the input so the first compressor shows about 3–6 dB of gain reduction on the loudest words.',
    'Tune the de-esser to the singer: sibilance sits somewhere between 5 and 9 kHz.',
    'High-pass to taste (80–120 Hz) – lower for deep voices, higher for thin ones.',
    'Set reverb and delay amounts against the full track, not soloed.'],
  drums: ['Attack decides the punch: slower lets the stick hit through, faster flattens it.',
    'Tune EQ boosts to the kit – kick body 50–80 Hz, snare body 150–250 Hz, crack 2–5 kHz.',
    'When a module runs in parallel, set the blend with Mix rather than the threshold.'],
  bass: ['Match low boosts and the high-pass to the song’s key and the kick so they do not fight.',
    'Drive the saturation until the bass is heard on small speakers, then back off a little.',
    'Keep the low end below about 100 Hz in mono.'],
  perc: ['Shape attack and release to the groove – the release should breathe in time with the tempo.',
    'Thin out low end below 150–200 Hz so percussion does not cloud the kick.'],
  instr: ['Cut what the instrument does not need (low end on guitars and keys) before boosting.',
    'Set compression for an even level: 2–4 dB is usually enough.',
    'Effects in time with the song: sync delay and modulation rates to the tempo.'],
  lead: ['Bright leads: tame harshness at 2–5 kHz before adding width or reverb.',
    'Sync delays to the tempo (1/8 dotted, 1/4) and keep the mix low enough that the line stays clear.'],
  mod: ['Set rates in time with the song and keep Mix low enough that the sound stays in place.'],
  returns: ['Put the chain on a return track: every wet/dry Mix at 100 %, the amount comes from the send.',
    'High-pass the return (around 150–300 Hz) so the effect does not muddy the low end.'],
  mixbus: ['Aim for 1–3 dB of gain reduction – the bus should glue, not squash.',
    'Compare at equal loudness: match the output to the bypassed level before judging.'],
  master: ['Limiter ceiling at −1 dBTP for streaming; loudness to taste (about −14 to −9 LUFS).',
    'Compare at equal loudness and against a reference track.',
    'Small moves: EQ changes of 0.5–1.5 dB are usually enough on a master.'],
  shakers: ['Pick the shaker inside Shimmer Shake Strike (or the pad in the Drum Rack) that fits the groove, then play 16ths with velocity changes.',
    'High-pass shakers hard (300–600 Hz) – they live in the top end.',
    'Keep the level low: a shaker should be felt more than heard.'],
  synth: ['Pick the preset first (click “Preset” on the instrument), then adjust the effects to it.',
    'Play in the register the sound is meant for – basses below C2, pads and leads higher.',
    'Bright, resonant patches: let the resonance control and EQ take out harshness before reverb and delay.',
    'Sync delays and LFO effects to the tempo; set reverb and delay amounts against the full track.'],
  sounddesign: ['Most of these chains shine on a return or bounced to audio, so you can reverse, stretch and re-pitch the result.',
    'Automate the key knobs (filter, pitch, Mix) over time – sound design is movement.',
    'Bounce, reverse and process again for new material.'],
  experimental: ['Every module loads a random maker preset – roll the presets (Roll plugins, or “Preset” on a module) until something sparks.',
    'Presets are set for their original use: lower Mix and output levels to fit your track.',
    'Found something good? Save it as an Ableton rack before you roll again.'],
  uad: ['Set the input of the first UAD module so its meter moves around 0 VU – UAD emulations sound best at their nominal level.',
    'Compression: 3–6 dB on the loudest parts as a start.'],
};

/** Starting settings per module type, used when a module's own tip says little ("Colour."). [mix, master/bus] */
const ROLE_HOW = {
  preamp: ['Drive the input until the colour is heard, then match the output level.', 'Drive gently – only enough for subtle colour.'],
  eq: ['Cut before you boost; 2–4 dB moves, sweep to find the frequency.', 'Broad moves of 0.5–1.5 dB; low and high shelves first.'],
  dyneq: ['Threshold so it only reacts on the harsh or boomy moments; 2–4 dB.', 'Only 1–2 dB on problem frequencies.'],
  comp: ['Threshold for 3–6 dB of gain reduction; attack 10–30 ms, release in time with the song.', 'Ratio 1.5–2:1, slow attack, auto release, 1–2 dB.'],
  multiband: ['Only touch the bands that jump out; 2–3 dB per band.', '1–2 dB per band, mostly on lows and highs.'],
  limiter: ['Catch only the peaks: 1–3 dB.', 'Ceiling −1 dBTP; raise the input until the loudness fits, at most 2–3 dB of gain reduction.'],
  clipper: ['Clip only the loudest transients, 1–2 dB.', 'Only 0.5–1.5 dB before the limiter.'],
  gate: ['Threshold just above the bleed; release so the tail stays natural.', ''],
  transient: ['More attack for punch, less sustain for tightness – small moves.', ''],
  deess: ['Find the “s” frequency (5–9 kHz) and reduce it by 3–6 dB.', 'Only 1–2 dB on the harshest moments.'],
  sat: ['Drive until it adds warmth, then back off; match the level.', 'Very little drive – it should glue, not distort.'],
  dist: ['Drive to taste and blend with Mix for control.', ''],
  amp: ['Gain for the amount of crunch; blend with the clean signal if needed.', ''],
  tape: ['Push the input for saturation; choose the speed/tape type for the low end.', 'Low input – subtle glue and rounding of the highs.'],
  crush: ['Blend with Mix so the original stays audible.', ''],
  exciter: ['Add until it is just audible, then back off a little.', 'Very little – it adds up quickly on a master.'],
  reverb: ['Decay to the tempo; pre-delay 20–60 ms; high-pass the reverb.', ''],
  delay: ['Sync to the tempo; feedback 15–30 %; filter the repeats.', ''],
  chorus: ['Slow rate, low depth; Mix to taste.', ''],
  mod: ['Rate in time with the song; Mix to taste.', ''],
  filter: ['Set the cutoff by ear; automate it for movement.', ''],
  tune: ['Set the key and scale; retune speed fast for the hard effect, slower for natural.', ''],
  pitch: ['Small shifts (5–15 cents) for width; Mix to taste.', ''],
  width: ['Widen the highs, keep the lows mono; check in mono.', 'Little width, and keep everything below about 150 Hz mono.'],
  sidechain: ['Trigger from the kick; depth to taste, release in time with the tempo.', ''],
  meter: ['No settings – watch loudness, peaks and balance.', 'Watch integrated LUFS and true peak.'],
};

/** One colour per module, so a macro can be traced back to its card. */
const moduleHue = i => [28, 200, 142, 278, 345, 52, 178, 235, 310, 95][i % 10];

/** The documented chain of a famous song: its signal path, who made it and where that is from. */
function originalChain(ch) {
  if (!(ch.rubric === 'famous' || (ch.also || []).includes('famous')) || !/→/.test(ch.desc || '')) return '';
  // the path ends with its first sentence; a heading in front ("Lead vocal mix chain (…): Pultec EQ → …") goes to the notes
  const first = ch.desc.indexOf('→'), stop = ch.desc.slice(first).search(/[.;](\s|$)/), at = stop < 0 ? ch.desc.length : first + stop;
  let path = ch.desc.slice(0, at), by = '', head = '';
  const rest = ch.desc.slice(at + 1).trim();
  path = path.replace(/^([^→]*?):\s+/, (_, x) => { head = x; return ''; });
  path = path.replace(/\s*\(([^()]*)\)\s*$/, (_, x) => { by = x; return ''; });
  return `<div class="orig"><h5>Original chain</h5><div>${path.split('→').map(x => `<span>${esc(x.trim())}</span>`).join('<i>→</i>')}</div>
    <p>${[by && `<b>${esc(by)}</b>`, head && esc(head), rest && esc(rest), ch.src && `Source: ${esc(ch.src)}`].filter(Boolean).join(' · ')}</p></div>`;
}

/** A macro knob as Live draws it; value 0-127, from 7 o'clock to 5 o'clock. */
function macroKnob(value) {
  const at = (deg, r) => `${(20 + r * Math.sin(deg * Math.PI / 180)).toFixed(1)} ${(20 + r * -Math.cos(deg * Math.PI / 180)).toFixed(1)}`;
  const arc = (a, b) => `<path d="M${at(a, 15)}A15 15 0 ${b - a > 180 ? 1 : 0} 1 ${at(b, 15)}"`;
  const deg = -145 + 290 * Math.max(0, Math.min(127, value)) / 127;
  return `<svg viewBox="0 0 40 40">${arc(-145, 145)} class="bg"/>${deg > -144 ? arc(-145, deg) + ' class="val"/>' : ''}<path d="M20 20L${at(deg, 14)}" class="pin"/></svg>`;
}
/** The rack's macro view as in Live: two rows, 8 or 16 knobs, numbered from the top left, at their starting positions. */
function miniRack(ch) {
  const at = new Map();
  ch.slots.forEach((s, i) => (s._numbers || []).forEach((n, k) => at.set(n, { i, k, label: s._names?.[k] || s._macros[k], value: s._values?.[k] ?? 0, plugin: S.famBy.get(s.family)?.name || s.label })));
  const ready = ch.slots.some(s => s._numbers), auto = ch._auto || 0, levels = new Map((ready && ch._levels || []).map(l => [l.n, l])), offers = new Map((ch._plan?.offers || []).map(o => [o.macro, o])), total = ch.urack ? Math.max(8, Math.ceil(Math.max(0, ...at.keys(), ...offers.keys()) / 8) * 8) : Math.max(auto, ...at.keys(), ...levels.keys()) > 8 ? 16 : 8, on = settings().autoGain !== false;
  const why = !ready ? '' : auto && !ch._autoReady ? 'Not in the racks yet: Live has to find it first. Restart Live once.' : auto ? (autoGainFor(ch) ? 'Keeps the rack as loud as what goes in. Switch it off with its macro.' : 'Starts switched off: a mastering chain is meant to get louder.') : ch.rubric === 'returns' ? 'Not used on return tracks: the send sets the level.' : ch.slots.every(s => ['inst', 'meter', 'tune', 'width'].includes(s.role)) ? 'Not needed here: nothing changes the level.' : 'No macro left: this chain uses all 16 for its own knobs.';
  const cell = n => {
    const m = at.get(n);
    if (n === auto) return `<div class="auto" title="Macro ${n}: Auto Gain – on or off"><b><i>${n}</i>Auto Gain</b>${macroKnob(autoGainFor(ch) ? 127 : 0)}<small>PlugShelf</small></div>`;
    const l = levels.get(n);
    if (l) return `<div class="lvl" title="Macro ${n}: level of the path “${esc(l.name)}”"><b><i>${n}</i>${esc(l.name)} Level</b>${macroKnob(l.value)}<small>Path</small></div>`;
    const o = !m && offers.get(n);
    if (o) return `<button class="offer${offerOn() ? ' in' : ''}" data-mod="${o.device}" style="--m:${moduleHue(o.device)}" title="${esc(`${ch.slots[o.device]?.label}: ${o.title} ${o.text.trim()}${o.was ? `, usually ${o.was.trim()}` : ''}`)}"><b><i>${n}</i>${esc(o.title)}</b>${macroKnob(ch._plan.macros?.[n - 1]?.value || 0)}<small>${esc(o.text.trim())}</small></button>`;
    return m ? `<button data-mod="${m.i}"${ch.urack ? '' : ` data-knob="${m.i}:${m.k}"`} style="--m:${moduleHue(m.i)}" title="Macro ${n}: ${esc(m.label)} – ${esc(m.plugin)}${ch.urack ? '' : '\nDouble-click to rename'}"><b><i>${n}</i>${esc(m.label)}</b>${macroKnob(m.value)}<small><em>${m.i + 1}</em>${esc(m.plugin)}</small></button>`
      : `<div><b>Macro ${n}</b>${macroKnob(0)}</div>`;
  };
  return `<div class="mrack"><h5>Macros in the rack<span>${ready ? `${at.size + levels.size + (auto ? 1 : 0)} of ${total} used` : 'working out…'}</span></h5>
    <div class="mgrid" style="--cols:${total > 16 ? 8 : total / 2}">${Array.from({ length: total }, (_, k) => cell(k + 1)).join('')}</div>
    ${ch.urack ? rackOfferLine(ch) : `<div class="autog"><label class="check"><input type="checkbox" id="autoGain" ${on ? 'checked' : ''}> Auto Gain</label><span>${on ? why : 'Racks are built without it.'}</span></div>`}</div>`;
}

/** Modules fill the width: in one row if they fit, else in rows of about the same length (8 modules: 4 + 4, not 6 + 2). */
function flowColumns() {
  for (const el of $$('#chains .flow')) {
    // in the Builder the cards keep a fixed width, so that the strip with the plus stands right after the last one
    const bench = el.closest('.bench.tight');
    if (bench) { const n = el.children.length, fit = Math.max(1, Math.floor((bench.clientWidth - 58 + 26) / (docked() ? 165 : 296))); el.style.gridTemplateColumns = `repeat(${Math.max(1, n > fit ? Math.ceil(n / Math.ceil(n / fit)) : n)}, minmax(0, 310px))`; continue; }
    const n = el.querySelectorAll('.cslot').length, small = !!el.closest('#clStage'), fit = Math.max(1, Math.floor((el.clientWidth + (small ? 12 : 26)) / (small ? 212 : 296)));
    el.style.gridTemplateColumns = `repeat(${n > fit ? Math.ceil(n / Math.ceil(n / fit)) : Math.max(n, Math.min(3, fit))}, minmax(0, 1fr))`;
  }
}
new ResizeObserver(flowColumns).observe($('#chains'));
$('#chains').addEventListener('change', e => { if (e.target.id === 'autoGain') { settings().autoGain = e.target.checked; saveUser(); renderChains(); } });
/** Everything about one module in its card: the original hardware, what to set, starting values and the rack's macros. */
function slotInfo(s, ch) {
  if (ownKnobs(s) || (ch.built && s.family)) return ownInfo(s);
  const f = s.family && S.famBy.get(s.family);
  const o = f && typeof famOriginal === 'function' ? famOriginal(f) : null;
  const row = (title, html, tip = '') => (html ? `<h6${tip ? ` title="${esc(tip)}"` : ''}>${title}</h6>${html}` : '');
  // the hardware the chain was built around, or the original the chosen plugin models
  const hw = s.device ? `<p><b>${esc(s.label)}</b>${f && isSubstitute(s, f) ? `<em>You have no emulation of it – ${esc(f.name)} is a comparable plugin</em>` : ''}</p>` : o ? `<p><b>${esc(o.title)}</b></p>` : '';
  const pre = s.preset?.info ? `<p>${esc(s.preset.info)}</p>` : '';
  const how = [(s.tip || '').trim(), slotExtraTip(s, ch)].filter(Boolean).map(t => `<p>${esc(t)}</p>`).join('');
  const vals = Object.entries(s.set || {}).map(([k, v]) => `<span>${esc(setLabel(k, v))}</span>`).join('');
  // the macros the rack gives this plugin (worked out by the app), and what the text asks for but the plugin has no knob for
  let mac = '';
  if (f && Array.isArray(s._macros)) {
    mac = `<div class="cs-set mac">${s._macros.map((m, k) => `<span title="Macro ${s._numbers?.[k] || ''} in the rack"><i>${s._numbers?.[k] || ''}</i>${esc(s._names?.[k] || m)}</span>`).join('') || '<small>none</small>'}</div>${knobNotes(s, ch).map(t => `<p class="dim">${esc(t)}</p>`).join('')}`;
  } else if (f) mac = '<p class="dim">working out…</p>';
  mac += slotNotes(s);
  return `<div class="cs-info">${row('Original hardware', hw)}${row('Adjust', pre + how || '<p>Set to taste.</p>')}${row('Starting values', vals && `<div class="cs-set">${vals}</div>`, 'Set in the Ableton rack (via the macros)')}${row('Macros', mac)}</div>`;
}
/** General advice for this kind of chain. */
function chainAlso(ch) {
  const general = CHAIN_ADJUST[ch.rubric] || (String(ch.rubric).startsWith('ua-') ? CHAIN_ADJUST.uad : []) || [];
  return general.length ? `<div class="calso"><h5>Also check</h5><ul>${general.map(t => `<li>${esc(t)}</li>`).join('')}</ul></div>` : '';
}

/* ---------- Ableton racks ---------- */

/* ---------- macros for what the description says to set ---------- */

/** Knob labels the rack knows per role (mirrors RackBuilder.macroSpecs in Racks.swift). */
const ROLE_KNOBS = {
  comp: ['Thresh', 'Ratio', 'Attack', 'Release', 'Mix', 'Output'], multiband: ['Depth', 'Output'], limiter: ['Thresh', 'Ceiling'],
  clipper: ['Thresh', 'Output'], gate: ['Thresh', 'Range', 'Release', 'Hold'], transient: ['Attack', 'Sustain'], deess: ['Thresh', 'Freq'],
  eq: ['Low', 'High', 'HPF', 'Presence', 'Output', 'Tone'], dyneq: ['Depth', 'Mix'], sat: ['Drive', 'Mix', 'Tone'], dist: ['Drive', 'Mix', 'Tone'],
  amp: ['Gain', 'Tone'], tape: ['Drive', 'Wow', 'Noise', 'Mix'], crush: ['Crush', 'Mix', 'Noise'], exciter: ['Amount', 'Mix'],
  reverb: ['Mix', 'Decay', 'PreDly', 'Tone'], delay: ['Mix', 'Feedback', 'Time', 'Mod', 'Tone'], chorus: ['Mix', 'Depth', 'Feedback'],
  mod: ['Mix', 'Rate', 'Depth', 'Feedback'], filter: ['Cutoff', 'Reso', 'LFO', 'Drive', 'Mix'], tune: ['Retune', 'Humanize'],
  pitch: ['Pitch', 'Mix', 'Detune'], width: ['Width'], sidechain: ['Depth', 'Rate'], glitch: ['Mix'],
  preamp: ['Drive', 'Output', 'High', 'HPF', 'Low'], suite: ['Output'], inst: ['Cutoff', 'Reso', 'Attack', 'Release', 'Glide', 'Volume'],
};
/** What a description talks about → the knob that sets it. Checked in this order. */
const SAYS = [
  [/high-?pass|low[- ]?cut|\bhpf\b|rumble/, 'HPF'], [/low-?pass|high[- ]?cut|roll(s|ed)? off|soft(er)? top|band-?limit|darker|filter the repeats|filtered repeats|low-pass the/, 'Tone'],
  [/ceiling|dbtp/, 'Ceiling'], [/threshold|gain reduction|\d\s*(–\s*\d+\s*)?db\b(?! (at|of boost))|peak reduction|catch(es)? the peaks|level steady|even level|compress|limit(ing)?\b|squash|crush the|glue|de-?ess|the “s”|sibilan|duck/, 'Thresh'],
  [/ratio|\d+(\.\d)?\s*:\s*1/, 'Ratio'], [/attack|snap|punch/, 'Attack'], [/release|recovery|breathe/, 'Release'],
  [/\bmix\b|blend|parallel|wet|send|amount|low in the mix|keep the level/, 'Mix'], [/feedback|repeats|regen|self-?oscillat/, 'Feedback'],
  [/decay|reverb time|tail|\b\d(\.\d)?\s*(–\s*\d+(\.\d)?\s*)?s\b|long, |cavernous|endless|freeze/, 'Decay'], [/pre-?delay/, 'PreDly'],
  [/dotted|\b1\/\d+|\bms\b|delay time|slapback|\bsync/, 'Time'], [/wow|flutter|wobble|warble/, 'Wow'], [/noise|hiss|vinyl|crackle|dust/, 'Noise'],
  [/drive|satur|distort|grit|warmth|warm|harmonic|crunch|overdrive|bite|colour|color|thicken|hit .* hard|push/, 'Drive'], [/\bgain\b|crunch/, 'Gain'],
  [/cutoff|filter|low-?pass at|sweep|squelch|wah/, 'Cutoff'], [/resonan|squelch|scream/, 'Reso'], [/\blfo\b|movement|envelope|moving/, 'LFO'],
  [/width|wide|widen|stereo|spread|mono/, 'Width'], [/\brate\b|speed|in time|synced|tempo|1\/(8|16)/, 'Rate'], [/depth|deep|chorus|intensit/, 'Depth'],
  [/\bair\b|high shelf|top end|bright|lift .*k?hz|1[0-6]\s*khz|treble|open(s)? up|shimmer/, 'High'], [/low end|low shelf|low-end|\bbass\b|\d0\s*hz|kick|\bsub\b|weight|bottom|bump/, 'Low'],
  [/presence|\bmids?\b|mud|200|300|400|2–5 khz|crack|body|nasal|boxy/, 'Presence'], [/glide|portamento/, 'Glide'], [/octave|semitone|pitch/, 'Pitch'], [/detune|cents/, 'Detune'],
  [/retune/, 'Retune'], [/bit|sample.?rate|crush/, 'Crush'], [/sustain|tight/, 'Sustain'], [/\bhold\b/, 'Hold'], [/\brange\b|floor/, 'Range'],
  [/frequenc|\bkhz\b/, 'Freq'], [/output|make-?up|match the level|loudness|louder/, 'Output'], [/excit|harmonics|until it is (just )?audible/, 'Amount'],
];
const knobName = k => SET_NAMES[k] || k;
/** What the text talks about but the rack has no macro for, and why. */
function knobNotes(s, ch) {
  const has = s._knobs || [], both = has.includes('Time Const'), out = [];
  const open = macroWishes(s, ch).filter(w => !s._macros.includes(w) && !(both && /^(Attack|Release)$/.test(w)));
  const none = open.filter(w => !has.includes(w)), full = open.filter(w => has.includes(w));
  if (s.role === 'multiband' && /ozone\d+dynamics/i.test(s.family || '')) out.push('Ozone Dynamics starts with one band: add bands in the plugin, the depth macro then moves all of them.');
  if (both) out.push('Attack and release are one knob on this unit: Time Constant.');
  if (none.length) out.push(`This plugin has no separate ${none.map(knobName).join(' / ')} knob – skip that part of the text.`);
  if (full.length) out.push(`Not on a macro: ${full.map(knobName).join(", ")} – set it in the plugin itself.`);
  return out;
}
/** The knobs a module's description asks for, in the order they come up (only those its kind of module has). */
function macroWishes(s, ch) {
  if (s.live || s.exact) return s.macros || [];      // a stock chain or a tool rack names its knobs itself
  const knobs = ROLE_KNOBS[s.role] || [];
  const text = [s.tip, slotExtraTip(s, ch), ...(s.set ? Object.keys(s.set).map(k => SET_NAMES[k] || k) : [])].join(' ').toLowerCase();
  const out = [];
  for (const [re, label] of SAYS) if (knobs.includes(label) && re.test(text) && !out.includes(label)) out.push(label);
  for (const m of s.macros || []) if (!out.includes(m)) out.push(m);
  // all wet on a path of its own: the path's level is the knob for the amount
  if (s.path && s.path !== '>' && s.set?.Mix?.[0] >= 100 && !(s.macros || []).includes('Mix')) return out.filter(m => m !== 'Mix');
  return out;
}
/** The extra starting tip the guide adds when a module's own tip says little (see slotInfo). */
function slotExtraTip(s, ch) {
  const r = ROLE_HOW[s.role];
  const tip = (s.tip || '').trim();
  return r && !s.live && tip.length < 40 ? (/^(master|mixbus)$/.test(ch?.rubric) && r[1]) || r[0] : '';
}
/** The slots as the rack builder takes them: instrument first, then the effects. */
function rackSlots(ch) {
  const ordered = [...ch.slots.filter(s => s.family && s.role === 'inst').slice(0, 1), ...ch.slots.filter(s => s.family && s.role !== 'inst')];
  const paths = rackPaths(ch), inPath = new Set([...paths.map(p => p.id), '>']);
  return { ordered, paths, slots: ordered.map(s => ({ family: s.family, role: s.role, label: s.label, ...(paths.length && inPath.has(s.path) ? { path: s.path } : {}), set: s.set || {}, macros: macroWishes(s, ch), ...(some(knobNames(s)) ? { names: knobNames(s) } : {}), ...(ownKnobs(s) ? { own: ownKnobs(s), set: {}, macros: [] } : {}), ...(s.range ? { range: s.range } : {}), ...(s.exact ? { exact: true } : {}), ...(s.preset ? { preset: s.preset.path } : {}), ...(s.vals?.v && (!s.vals.family || s.vals.family === s.family) ? { vals: s.vals.v } : {}),
    ...(isStockKey(s.family) ? { title: s.live ? s.label : S.famBy.get(s.family)?.name || s.label } : {}), ...(s.live && s.family === stockKey(s.live) ? { base: s.base || undefined, raw: s.raw || undefined } : {}) })) };
}

// which macros each module gets – asked from the app (no file is written), cached per chain layout
const macroPlans = new Map();
let planTimer = null;
/** Works out the macros of a chain and notes them on its slots; `still` says whether the answer is still wanted. */
async function planFor(ch, still = () => true) {
  // a plugin that turns out not to open is replaced by the next choice, and that one is checked as well
  const swaps = healChain(ch);
  for (let round = 0; round < 10; round++) {
    const res = await planOnce(ch, still);
    if (!res.bad?.length) { healed(ch, swaps); return res.ok; }
    noteUnusable(res.bad);
    const more = healChain(ch);
    if (!more.length) break;
    swaps.push(...more);
  }
  healed(ch, swaps);
  return false;
}
/** Tells about swaps and shows them. */
function healed(ch, swaps) {
  if (!swaps.length) return;
  if (ch === C.chain) persistChain();
  if (S.view === 'chains') { toast(healText(swaps.slice(0, 3)) + (swaps.length > 3 ? ` ${swaps.length - 3} more were replaced.` : ''), 'warn'); if (ch === C.chain && !(docked() && chainListOn())) renderChains(); }
}
async function planOnce(ch, still) {
  const { ordered, slots, paths } = rackSlots(ch);
  if (!slots.length) return { ok: false };
  const autoGain = autoGainFor(ch);
  const sig = JSON.stringify([slots, ch.rubric === 'returns', autoGain, paths]);
  let plan = macroPlans.get(sig);
  if (!plan) {
    try { plan = await api.post('/api/rack/plan', { slots, returns: ch.rubric === 'returns', autoGain, paths }); } catch { return { ok: false }; }
    if (plan?.unusable?.length) return { ok: false, bad: plan.unusable };
    if (!plan?.ok) return { ok: false };
    if (plan.levelReady !== false) macroPlans.set(sig, plan);      // asked again until Live knows Auto Gain
  }
  if (!still()) return { ok: false };
  ch._auto = plan.autoGain || 0;
  ch._autoReady = plan.levelReady !== false;
  ch._levels = paths.filter(p => plan.paths?.[p.id]).map(p => ({ n: plan.paths[p.id], id: p.id, name: p.name, value: plan.macroValues?.[plan.paths[p.id] - 1] ?? 0 }));
  ordered.forEach((s, i) => { s._notes = plan.slotNotes?.[String(i)] || []; s._macros = plan.slotMacros?.[String(i)] || []; s._numbers = plan.slotNumbers?.[String(i)] || []; s._names = s._numbers.map(n => plan.macros?.[n - 1] || ''); s._knobs = plan.slotKnobs?.[String(i)] || []; s._values = s._numbers.map(n => plan.macroValues?.[n - 1] ?? 0); });
  return { ok: true };
}
function planMacros() {
  clearTimeout(planTimer);
  planTimer = setTimeout(async () => {
    const ch = C.chain;
    if (!ch || S.view !== 'chains') return;
    if (!(await planFor(ch, () => C.chain === ch))) return;
    ch.slots.forEach((s, i) => { const el = $(`.cslot[data-i="${i}"] .cs-info`); if (el) el.outerHTML = slotInfo(s, ch); });
    const rack = $('#chains .mrack');
    if (rack) rack.outerHTML = miniRack(ch);
  }, 250);
}

/** Auto Gain for this chain: undefined when switched off in PlugShelf, else whether its switch in the rack starts on.
    A mastering chain is meant to get louder, so there it is ready but off. */
const autoGainFor = ch => (settings().autoGain === false ? undefined : ch.rubric !== 'master');

/** A chain as the app builds it; null when none of its plugins is left. */
function rackOrder(ch, name, load) {
  const { slots, paths } = rackSlots(ch), core = ch.slots.find(s => s.role === 'inst' && !s.family && s.core)?.core;
  return slots.length ? { name, annotation: [ch.desc, ch.src && 'Source: ' + ch.src].filter(Boolean).join(' – '), slots, returns: ch.rubric === 'returns', load, autoGain: autoGainFor(ch), paths, ...(core ? { core } : {}) } : null;
}

/** Builds an Audio Effect Rack (.adg) from the chain; with `load`, puts it on Live's selected track. */
async function buildRack(name, load, ch = C.chain) {
  if (C.building) return;
  C.building = true;
  C.buildText = 'Checking the plugins…';
  renderChains();
  // every plugin is opened once before the rack is written, so none that fails gets into it
  await planFor(ch);
  C.building = false;
  // the instrument goes first; an Instrument Rack lands on a MIDI track
  const order = rackOrder(ch, name, load);
  if (!order) { renderChains(); return toast('None of the plugins in this chain can be opened.', 'err'); }
  let r;
  try {
    r = await api.post('/api/rack/build', order);
  } catch { r = { ok: false, msg: 'PlugShelf is not responding' }; }
  if (!r.ok) { renderChains(); return toast(r.msg || 'Cannot build the rack', 'err'); }
  C.building = true;
  C.buildText = 'Building the rack…';
  renderChains();
  const poll = async () => {
    let p;
    try { p = await api.get('/api/rack/build'); } catch { p = { running: false, result: { ok: false, msg: 'PlugShelf is not responding' } }; }
    if (p.running) {
      C.buildText = `Building the rack – ${p.done + 1 > p.total ? p.total : p.done + 1} of ${p.total}: ${p.current || ''} (reading parameters)`;
      const el = $('#rackProg'); if (el) el.textContent = C.buildText;
      return setTimeout(poll, 500);
    }
    C.building = false;
    renderChains();
    const res = p.result || {};
    noteUnusable(res.unusable);
    const skipped = (res.skipped?.length ? ` Not in the rack: ${res.skipped.join(', ')}.` : '') + (res.levelNote ? ` ${res.levelNote}.` : '');
    if (!res.ok) return toast((res.msg || 'Cannot build the rack') + skipped, 'err');
    if (load) {
      if (res.loaded) toast(`${res.core && !res.coreMsg ? `Live Drum Rack “${res.core}” and r` : 'R'}ack “${res.name}” with ${res.macros.length} macros → ${String(res.msg || '').split('\u2192 ').pop()}.${res.coreMsg ? ' ' + res.coreMsg + '.' : ''}${skipped}`, 'ok');
      else toast(`Rack saved, but Live did not load it: ${res.msg || 'no answer'}.${skipped}`, 'err', res.offline ? { label: 'Setup', fn: () => show('setup') } : null);
    } else {
      toast(res.instrument
        ? `Saved instrument rack “${res.name}” – ${res.devices} plugins, ${res.macros.length} macros. In Live: Browser › User Library › Presets › Instruments › Instrument Rack › PlugShelf Instruments.${skipped}`
        : `Saved rack “${res.name}” – ${res.devices} plugins, ${res.macros.length} macros. In Live: Browser › User Library › Presets › Audio Effects › Audio Effect Rack › PlugShelf.${skipped}`, 'ok');
    }
  };
  setTimeout(poll, 400);
}

/* ---------- plugins that do not work here ---------- */

/** Marked by hand: chains use the next choice from now on. */
function notWorking(f) {
  leaveOut([f.key], 'you');
  const swaps = C.chain ? healChain(C.chain) : [];
  if (swaps.length) persistChain();
  if (S.view === 'chains') renderChains();
  toast(swaps[0]?.to ? `${f.name} is left out of chains. ${swaps[0].to} takes its place.` : `${f.name} is left out of chains.`, 'ok', { label: 'Undo', fn: async () => { await useAgain([f.key]); if (S.view === 'chains') renderChains(); } });
}
/** All plugins that are left out, with the reason and a way back. */
function outDlg() {
  const m = $('#modal');
  const draw = () => {
    const l = Object.entries(leftOut()).filter(([k]) => isOut(k)).map(([k, o]) => ({ k, o, f: S.famBy.get(k) })).sort((a, b) => (a.f?.name || a.k).localeCompare(b.f?.name || b.k));
    m.innerHTML = `<div class="dlg outs"><h3>Left out of chains</h3><p>${l.length ? 'Chains use the next best plugin instead. After renewing a licence or reinstalling, choose “Use again”.' : 'Every plugin can be used in chains.'}</p>
      <div class="outlist">${l.map(x => `<div><span><b>${esc(x.f?.name || x.k.split(':').pop())}</b><small>${esc(x.f?.vendor || 'not installed')} · ${x.o.by === 'you' ? 'marked by you' : 'could not be opened (crash or licence)'}</small></span><button class="btn sm" data-again="${esc(x.k)}">Use again</button></div>`).join('')}</div>
      <div class="btns">${l.length > 1 ? '<button class="btn" data-all>Use all again</button>' : ''}<button class="btn pri" data-no>Close</button></div></div>`;
    $('[data-no]', m).onclick = close;
    if ($('[data-all]', m)) $('[data-all]', m).onclick = async () => { await useAgain(l.map(x => x.k)); draw(); };
  };
  const close = () => { m.hidden = true; m.innerHTML = ''; if (S.view === 'chains') renderChains(); };
  m.onclick = async e => { if (e.target === m) return close(); const b = e.target.closest('[data-again]'); if (b) { await useAgain([b.dataset.again]); draw(); } };
  draw();
  m.hidden = false;
}

/* ---------- picking by hand ---------- */

/** `done`: gets the choice instead of the chain in the chain view (racks). */
function openPicker(i, ch = C.chain, done = null) {
  const s = ch.slots[i];
  const idx = roleIndex();
  const fits = (idx[s.role] || []).map(k => S.famBy.get(k)).filter(Boolean).sort(mostUsed);
  // The same kind of device first: emulations of the named hardware, plugins of the slot's style
  // (another preamp for a preamp, another opto compressor for an opto) and models of the same original.
  // a saved chain keeps the style it was made with; take the template's current one when it still exists
  const ts = CHAIN_TEMPLATES.find(t => t.id === ch.template)?.slots.find(x => x.role === s.role && x.label === s.label);
  const prefer = ts ? (ts.prefer ? ts.prefer.source : '') : s.prefer;
  const same = new Set(deviceMatches(ts ? { device: ts.device ? ts.device.source : '' } : s));
  if (prefer) { const re = new RegExp(prefer, 'i'); for (const f of fits) if (re.test([f.name, ...f.items.map(p => p.name)].join(' '))) same.add(f.key); }
  const cur = s.family && S.famBy.get(s.family);
  const orig = cur && typeof famOriginal === 'function' ? famOriginal(cur) : null;
  if (orig) for (const f of fits) if (famOriginal(f) === orig) same.add(f.key);
  if (cur && fits.includes(cur)) same.add(cur.key);
  // EQ slots: the newest Pro-Q and the Weiss EQs always at the top
  // Live's own devices of this kind: first in a stock chain, last in the others
  const liveF = stockFor(s.role).map(k => S.famBy.get(k));
  const topF = s.role === 'eq' || s.role === 'dyneq' ? S.fams.filter(f => isTopEq(f) && f.loadable && showable(f) && f.items.some(p => p.format === 'VST3' && usable(p))).sort(mostUsed) : [];
  const top = new Set(topF.map(f => f.key));
  const sameF = (s.device && !s.live ? [] : [...same]).filter(k => !top.has(k)).map(k => S.famBy.get(k)).filter(Boolean).sort(mostUsed);
  // what the chain names first, then the closest kinds as second and third choice
  const hw = s.device && !s.live ? newestOnly(deviceMatches(s)).filter(k => !top.has(k)) : [], ranked = new Set([...hw, ...top]);
  const closest = s.device && !s.live ? [...deviceMatches(s), ...(standInTiers(s)[0] || [])] : [];
  const ahead = !hw.length && closest.some(k => top.has(k)) ? 1 : 0;      // the first choice already stands among the top EQs
  const choices = hw.length ? [['First choice – what the chain names', hw]] : [];
  if (s.device && !s.live) for (const l of standInTiers(s)) {
    const keys = l.filter(k => !ranked.has(k)).slice(0, 12), n = choices.length + ahead;
    if (n > 3) break;
    if (!keys.length) continue;
    keys.forEach(k => ranked.add(k));
    choices.push([['First', 'Second', 'Third', 'Fourth'][n] + ' choice', keys]);
  }
  const shown = new Set(sameF.map(f => f.key));
  const rest = fits.filter(f => !shown.has(f.key) && !top.has(f.key) && !ranked.has(f.key));
  const roleName = CHAIN_ROLES[s.role]?.name || 'Plugins';
  const m = $('#modal');
  const row = (f, note = '') => `<button class="pk${f.key === s.family ? ' on' : ''}" data-k="${esc(f.key)}" style="--h:${cat(f.category).hue}"><i class="dot"></i><span class="t">${esc(f.name)}${typeof note === 'string' && note ? `<small>${esc(note)}</small>` : ''}</span><span class="v">${esc(f.vendor)}</span></button>`;
  // an equalizer with bands set: only those that can take the same bands
  const tuned = eqAsked(s), eqKeys = tuned ? [...new Set([...topF, ...fits, ...liveF].map(f => f.key))] : [];
  const listHTML = (q, all) => {
    const ql = q.toLowerCase();
    const hit = f => !ql || f.hay.includes(ql);
    if (tuned && !all) {
      const { groups, open, out } = eqGroups(s, eqKeys);
      return groups.map(([n, l]) => { const h = l.map(([k, r]) => [S.famBy.get(k), r]).filter(([f]) => hit(f)); return h.length ? `<div class="pkh">${n} · ${h.length}</div>${h.map(([f, r]) => row(f, r.notes.join(' · '))).join('')}` : ''; }).join('')
        + (open ? `<div class="hint">Checking ${eqKeys.length - open} of ${eqKeys.length}…</div>` : out ? `<div class="hint">${out} more cannot take all of these bands.</div>` : '');
    }
    if (all) {
      const src = S.fams.filter(f => f.loadable && showable(f) && (s.role === 'inst' ? f.kind === 'inst' : f.kind !== 'inst') && (f.items.some(p => p.format === 'VST3' && usable(p)) || STOCK_RACK.has(f.key)));
      return src.filter(hit).sort(mostUsed).slice(0, 300).map(f => row(f, jobLabel(f.jobs?.[0]))).join('') || '<div class="hint">Nothing found.</div>';
    }
    const t = topF.filter(hit), a = sameF.filter(hit), b = rest.filter(hit);
    const lv = liveF.filter(hit), live = lv.length ? `<div class="pkh">Live’s own devices · ${lv.length}</div>${lv.map(row).join('')}` : '';
    const head = (s.live ? live : '') + (t.length ? `<div class="pkh">Your top EQs · ${t.length}</div>${t.map(row).join('')}` : '')
      + choices.map(([n, l]) => { const h = l.map(k => S.famBy.get(k)).filter(hit).sort(mostUsed); return h.length ? `<div class="pkh">${esc(n)} · ${h.length}</div>${h.map(row).join('')}` : ''; }).join(''), tail = s.live ? '' : live;
    if (!sameF.length) return head + (b.length && head ? `<div class="pkh">More: ${esc(roleName)} · ${b.length}</div>` : '') + b.map(row).join('') + tail || '<div class="hint">Nothing found.</div>';
    return head + (a.length ? `<div class="pkh">Same kind · ${a.length}</div>${a.map(row).join('')}` : '')
      + (b.length ? `<div class="pkh">More: ${esc(roleName)} · ${b.length}</div>${b.map(row).join('')}` : '') + tail
      || '<div class="hint">Nothing found.</div>';
  };
  const lead = tuned ? `Can set ${Object.entries(EQ_BANDS).filter(([g, h]) => s.set[g]?.[0] && s.set[h]).map(([g, h]) => `${s.set[g][0] > 0 ? '+' : ''}${s.set[g][0]} dB at ${s.set[h][0] >= 1000 && s.set[h][1] === 'Hz' ? `${Math.round(s.set[h][0] / 100) / 10} kHz` : s.set[h].join(' ')}`).join(', ')}:` : sameF.length ? `${sameF.length} of the same kind in your library, ${rest.length} more of type “${esc(roleName)}”.` : choices.length ? `${fits.length} matching plugins in your library, the closest ones first.` : `${fits.length} matching plugins in your library.`;
  m.innerHTML = `<div class="dlg picker"><h3>${esc(s.label)}</h3><p>${lead}</p>
    <input class="field" id="pkQ" placeholder="Search" autocomplete="off">
    <label class="check" style="margin:8px 0"><input type="checkbox" id="pkAll"> Show all effects</label>
    <div class="pklist" id="pkList">${listHTML('', false)}</div>
    <div class="btns">${cur && !isStockKey(cur.key) ? `<button class="btn" data-out title="For a plugin that opens but does not work, e.g. because its licence has run out. Chains take the next choice from now on.">${esc(cur.name)} does not work here</button>` : ''}<button class="btn" data-no>Close</button></div></div>`;
  m.hidden = false;
  const q = $('#pkQ'), all = $('#pkAll'), list = $('#pkList');
  const upd = () => { list.innerHTML = listHTML(q.value, all.checked); };
  q.oninput = upd; all.onchange = upd;
  if (tuned) checkEqs(s, eqKeys, () => { if (!all.checked) upd(); }, () => list.isConnected);
  q.focus();
  const close = () => { m.hidden = true; m.innerHTML = ''; };
  q.onkeydown = e => { if (e.key === 'Escape') close(); e.stopPropagation(); };
  $('[data-no]', m).onclick = close;
  m.onclick = e => { if (e.target === m) close(); };
  if ($('[data-out]', m)) $('[data-out]', m).onclick = () => { close(); notWorking(cur); };
  list.onclick = e => {
    const b = e.target.closest('.pk'); if (!b) return;
    if (done) { close(); return done(b.dataset.k); }
    remember();
    if (leftOut()[b.dataset.k]) useAgain([b.dataset.k]);      // picked by hand: it gets another try
    s.family = b.dataset.k;
    s.preset = null;
    persistChain();
    close();
    renderChains();
    flashSlot(i);
    if (wantsPreset(s)) fillPresets([i]);
  };
}

async function openPresetPicker(i) {
  const s = C.chain.slots[i];
  if (!s.family) return;
  const list = await presetsFor(s.family);
  const m = $('#modal');
  const f = S.famBy.get(s.family);
  const row = p => `<button class="pk${s.preset?.path === p.path ? ' on' : ''}" data-p="${esc(p.path)}"><span class="t">${esc(p.name)}</span><span class="v">${esc(p.type || p.category)}</span></button>`;
  const listHTML = q => {
    const ql = q.toLowerCase();
    const hit = list.filter(p => !ql || (p.name + ' ' + p.category + ' ' + p.type).toLowerCase().includes(ql)).slice(0, 400);
    let last = null, out = '';
    for (const p of hit) { if (p.category !== last) { out += `<div class="pkh">${esc(p.category || 'Presets')}</div>`; last = p.category; } out += row(p); }
    return out || '<div class="hint">No presets found.</div>';
  };
  m.innerHTML = `<div class="dlg picker"><h3>${esc(f ? f.name : '')} – preset</h3><p>${list.length ? `${list.length} presets of this plugin that PlugShelf can load into the rack.` : 'PlugShelf cannot load presets of this plugin into a rack – it starts with its default sound.'}</p>
    <input class="field" id="ppQ" placeholder="Search presets" autocomplete="off">
    <div class="pklist" id="ppList">${listHTML('')}</div>
    <div class="btns"><button class="btn" data-none>Default sound</button><button class="btn" data-rnd>${DICE} Random</button><button class="btn" data-no>Close</button></div></div>`;
  m.hidden = false;
  const q = $('#ppQ'), box = $('#ppList');
  q.oninput = () => { box.innerHTML = listHTML(q.value); };
  q.focus();
  const close = () => { m.hidden = true; m.innerHTML = ''; };
  const done = () => { persistChain(); close(); renderChains(); flashSlot(i); };
  q.onkeydown = e => { if (e.key === 'Escape') close(); e.stopPropagation(); };
  $('[data-no]', m).onclick = close;
  $('[data-none]', m).onclick = () => { remember(); s.preset = null; done(); };
  $('[data-rnd]', m).onclick = async () => { remember(); await pickPreset(s); done(); };
  m.onclick = e => { if (e.target === m) close(); };
  box.onclick = e => {
    const b = e.target.closest('.pk'); if (!b) return;
    const p = list.find(x => x.path === b.dataset.p); if (!p) return;
    remember();
    s.preset = { path: p.path, name: p.name, category: p.category, type: p.type, info: p.info };
    done();
  };
}

function addSlotMenu(x, y, path = pathsOf(C.chain).length ? '>' : '') {
  const idx = roleIndex();
  const roles = Object.entries(CHAIN_ROLES).filter(([k]) => (idx[k] || []).length).sort((a, b) => a[1].name.localeCompare(b[1].name, 'de'));
  menu(x, y, roles.map(([k, r]) => ({
    label: r.name, hint: String(idx[k].length),
    fn: () => {
      remember();
      const s = { role: k, label: r.name, tip: '', prefer: '', family: null, locked: false, ...(path ? { path } : {}) };
      // the first effect on a path of its own is all wet, the path's level sets the amount
      if (path && path !== '>' && ['reverb', 'delay', 'chorus', 'mod'].includes(k) && !C.chain.slots.some(x => x.path === path)) s.set = { Mix: [100, '%'] };
      s.family = pickForSlot(s, new Set(C.chain.slots.map(x => x.family).filter(Boolean)));
      C.chain.slots.push(s);
      normPaths(C.chain);
      persistChain();
      renderChains();
      flashSlot(C.chain.slots.indexOf(s));
    },
  })));
}

/* ---------- events ---------- */

function bindChains() {
  const el = $('#chains');
  el.addEventListener('click', async e => {
    const t = e.target.closest('button');
    if (!t) return;
    if (t.dataset.level) return chooseLevel(t.dataset.level, t.dataset.id);
    if (t.id === 'rollPlugins') return rollPlugins();
    if (t.dataset.dicefrom != null) { settings().dice = t.dataset.dicefrom; saveUser(); return rollPlugins(); }
    if (t.id === 'rollChain') return rollChain();
    if (t.id === 'undoChain') return undoChain();
    if (t.id === 'showOut') return outDlg();
    if (t.id === 'addSlot') { const r = t.getBoundingClientRect(); return addSlotMenu(r.left, r.bottom + 4); }
    if (t.id === 'loadChain') {
      if (C.chain.urack) return rackGo(shownRack(), '', true);
      if (RACK_EXPORT) return buildRack(C.chain.name, true);
      return loadRack({ name: C.chain.name, items: C.chain.slots.filter(s => s.family).map(s => ({ family: s.family, format: null })) });
    }
    if (t.id === 'saveChain') {
      if (C.chain.urack) { const n = await ask('Save as Ableton rack', 'A copy in your User Library, with the exchanged devices and the macros shown. Your rack stays as it is.', C.chain.name); if (n) rackGo(shownRack(), n, false); return; }
      const inst = C.chain.slots.some(s => s.role === 'inst' && s.family);
      const name = await ask('Save as Ableton rack', inst
        ? 'An Instrument Rack in your User Library under Presets › Instruments › Instrument Rack › PlugShelf Instruments – instrument, effects and presets, with the key knobs on macros.'
        : 'Goes to your User Library under Presets › Audio Effects › Audio Effect Rack › PlugShelf – with the key knobs on named, coloured macros.', C.chain.name);
      if (name) buildRack(name, false);
      return;
    }
    if (t.dataset.mod) return flashSlot(+t.dataset.mod);
    const slot = t.closest('.cslot');
    if (!slot) return;
    const i = +slot.dataset.i, s = C.chain.slots[i];
    if (C.chain.urack) return 'roll' in t.dataset ? rackRoll([i]) : 'pick' in t.dataset ? rackExchange(i) : undefined;
    if ('lock' in t.dataset) { s.locked = !s.locked; persistChain(); return renderChains(); }
    if ('roll' in t.dataset) return rollSlot(i);
    if ('pick' in t.dataset) return ownKnobs(s) ? openBuild(s) : openPicker(i);
    if ('preset' in t.dataset) return openPresetPicker(i);
    if ('del' in t.dataset) { remember(); C.chain.slots.splice(i, 1); persistChain(); return renderChains(); }
    if ('left' in t.dataset || 'right' in t.dataset) {
      remember();
      const j = moveSlot(C.chain, i, 'left' in t.dataset ? -1 : 1);
      persistChain();
      renderChains();
      flashSlot(j);
    }
  });
  // pointing at a macro marks its module, pointing at a module marks its macros
  el.addEventListener('mouseover', e => {
    const i = e.target.closest('[data-mod]')?.dataset.mod ?? e.target.closest('.cslot')?.dataset.i ?? e.target.closest('[data-dcmod]')?.dataset.dcmod ?? $('.dcmod.on', el)?.dataset.dcmod;
    $$('.dcmod', el).forEach(x => x.classList.toggle('hl', !!e.target.closest('[data-mod]') && x.dataset.dcmod === i));
    $$('.cslot', el).forEach(x => x.classList.toggle('hl', !!e.target.closest('[data-mod]') && x.dataset.i === i));
    $$('[data-mod]', el).forEach(x => x.classList.toggle('hl', x.dataset.mod === i));
  });
  el.addEventListener('contextmenu', e => {
    const slot = e.target.closest('.cslot');
    if (!slot) return;
    e.preventDefault();
    const s = C.chain.slots[+slot.dataset.i];
    const f = s.family && S.famBy.get(s.family);
    if (!f) return;
    menu(e.clientX, e.clientY, [
      { label: 'Load only this plugin in Live', bold: true, fn: () => loadFam(f) },
      { label: 'Details', fn: () => { show('lib'); openInfo(f.key); } },
      { label: S.user.favs.includes(f.key) ? 'Remove from favourites' : 'Add to favourites', fn: () => { toggleFav(f.key); renderChains(); } },
    ]);
  });
}

bindChains();
