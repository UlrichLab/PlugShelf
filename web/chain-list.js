'use strict';
/* PlugShelf – Chains as a list, for people who know what they are looking for.
   Left the signal source, in the middle one row per chain with the plugins it really loads, right the details.
   Nothing is rolled here: a chain always takes the best-fitting plugins of this library, so the same row gives the same rack. */

const CL = { q: '', src: '', genre: '', origin: '', device: '', full: false, set: false, sort: 'src', dir: 1, sel: null, rows: [], index: null, sig: '', plan: 0 };
const STAR = '<svg viewBox="0 0 24 24"><path d="m12 3.5 2.6 5.4 5.9.8-4.3 4.1 1 5.9L12 16.9l-5.2 2.8 1-5.9L3.5 9.7l5.9-.8z"/></svg>';
const ORIGINS = [
  ['', 'Any origin'], ['people', 'Engineers, artists & songs'], ['doc', 'Documented only'], ['ua', 'UA Console presets'], ['stock', 'Live devices only'], ['uad', 'Made of UAD plugins'], ['own', 'PlugShelf templates'],
];

// the list with the chosen chain below it, unless the user wants the chain alone (chainAlone: a new name, so everyone sees the new page once)
const chainListOn = () => S.view === 'chains' && !settings().chainAlone;
const chainFavs = () => settings().chainFavs || [];
const chainRecent = () => settings().chainRecent || [];
/** The user's own lists: { id, name, group: a source id or '' for the top, chains: [key] } */
const chainLists = () => (settings().chainLists ||= []);
const listOf = src => src.startsWith('*l:') ? chainLists().find(l => l.id === src.slice(3)) : null;
/** The bar on top of the Chains tab: in the same place in both views, and it never scrolls away. */
function chainViewBar() {
  const list = chainListOn(), tab = (v, on, icon, name, sub, tip) => `<button role="tab" data-clview="${v}" aria-selected="${on}" class="${on ? 'on' : ''}" title="${esc(tip)}">${svg(icon)}<b>${name}</b><small>${esc(sub)}</small></button>`;
  const side = settings().treeHidden ? 'Show the sidebar' : 'Hide the sidebar';
  $('#cvBar').innerHTML = (list && !docked() ? `<button class="cvside${settings().treeHidden ? '' : ' sel'}" data-clside aria-pressed="${!settings().treeHidden}" aria-label="${side}" title="${side} (Cmd+Shift+S)">${svg('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/>')}</button>` : '') + tab('list', list, '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>', 'List', `${chainIndex().length} chains`, 'Shows all chains to search, filter and collect in your own lists, with the chosen one below.')
    + tab('chain', !list, '<rect x="3" y="6" width="5" height="12" rx="1"/><rect x="10" y="6" width="5" height="12" rx="1"/><rect x="17" y="6" width="4" height="12" rx="1"/>', 'Builder', (list && settings().built || C.chain)?.name || 'Your own rack', 'Build a rack yourself: plugins one after another, with the macros you choose.');
}

/* ---------- the same plugins every time ---------- */

function hash32(s) {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
  h = Math.imul(h ^ (h >>> 15), 2246822507);
  return (h ^ (h >>> 13)) >>> 0;
}
const reCache = new Map();
const reOf = src => { if (!reCache.has(src)) reCache.set(src, new RegExp(src, 'i')); return reCache.get(src); };
let famTexts = new Map(), devHits = new Map();
const textOf = k => { if (!famTexts.has(k)) famTexts.set(k, famText(S.famBy.get(k))); return famTexts.get(k); };
const hitsOf = s => { if (!devHits.has(s.device)) devHits.set(s.device, newestOnly(deviceMatches(s))); return devHits.get(s.device); };

/** Is it the very model the slot names? A Neve 88RS is a Neve, but not the 1073 the chain was built with.
    The plugin's name or the original it models (originals.js) has to carry one of the model numbers. */
function rightModel(s, k) {
  const nums = s.label.match(/\d{3,4}/g);
  if (!nums) return true;
  if (/\b9000\b/.test(textOf(k)) && !nums.includes('9000')) return false;      // SSL 9000 J: its original is listed with the 4000 series
  const o = typeof famOriginal === 'function' ? famOriginal(S.famBy.get(k)) : null, t = `${textOf(k)} ${o ? o.title : ''}`;
  return nums.some(n => t.includes(n)) || (nums.includes('1176') && /\b(fet|black|blue|cla)-?\s?76\b/i.test(t));
}

/** The best plugin for a slot. Equal ones are told apart by the chain, so not every chain gets the same EQ. */
let fixedPick = function (s, used, seed) {
  if (s.live) {
    const meant = stockKey(s.live);
    return S.famBy.has(meant) ? meant : [...stockFor(s.role)].sort()[0] || null;
  }
  const best = keys => {
    let top = null, w = -1, h = -1;
    for (const k of keys) {
      const f = S.famBy.get(k), t = textOf(k);
      const v = (s.prefer && reOf(s.prefer).test(t) ? 4 : 1) * (S.user.favs.includes(k) ? 2.5 : 1) * (s.favor && reOf(s.favor).test(t) ? 4 : 1) * (/eq$/.test(s.role) && isTopEq(f) ? 3 : 1);
      // often used ones win more often, but not always: the chains should not all get the same EQ
      const x = ((hash32(seed + k) >>> 0) / 2 ** 32) ** (1 / (1 + Math.log2(1 + useCount(k)) / 2));
      if (v > w || (v === w && x > h)) { top = k; w = v; h = x; }
    }
    return top;
  };
  const free = keys => keys.filter(k => !used.has(k) && S.famBy.has(k));
  if (s.device) {
    const left = free(hitsOf(s)), hits = left.length ? left : hitsOf(s).filter(k => S.famBy.has(k)), model = hits.filter(k => rightModel(s, k)), dev = model.length ? model : hits;
    if (dev.length) {
      const norm = x => String(x).toLowerCase().replace(/[^a-z0-9]/g, ''), l = norm(s.label);
      const exact = dev.filter(k => { const n = norm(S.famBy.get(k).name); return n.length > 3 && (l.includes(n) || n.includes(l)); });
      return best(exact.length ? exact : dev);
    }
  }
  const standIn = eqStandIn(s);
  if (standIn) return standIn;
  const all = roleIndex()[s.role] || [];
  let pool = newestOnly(free(all));
  if (!pool.length) pool = all.filter(k => S.famBy.has(k));
  const close = s.device || (s.prefer && !s.only && !pool.some(k => reOf(s.prefer).test(textOf(k)))) ? standIns(s, used) : [];
  if (close.length) return best(close);
  if (!pool.length) return stockStandIn(s.role);
  for (const re of [s.only, s.prefer]) {
    if (!re) continue;
    const own = pool.filter(k => reOf(re).test(textOf(k)));
    if (own.length) pool = own;
  }
  return best(pool);
};

/** ok: what the chain asks for · sub: something comparable · none: nothing fits in this library */
function slotState(s) {
  if ('dev' in s) return rackSlotState(s);
  if (!s.family) return s.core ? 'ok' : 'none';
  if (s.want) return s.family === wantedFamily(s) ? 'ok' : 'sub';
  if (s.live) return s.family === stockKey(s.live) ? 'ok' : 'sub';
  if (s.device) return reOf(s.device).test(textOf(s.family)) && rightModel(s, s.family) ? 'ok' : 'sub';
  const want = s.only || (s.role === 'inst' ? s.prefer : '');
  return !want || reOf(want).test(textOf(s.family)) ? 'ok' : 'sub';
}

function fixedChain(t) {
  const slots = t.slots.map(slotFrom), used = new Set();
  slots.forEach((s, i) => { s.family = fixedPick(s, used, t.id + i); if (s.family) used.add(s.family); });
  return chainFrom(t, slots);
}
const slotPlugin = s => S.famBy.get(s.family)?.name || (s.core ? `Drum Rack ${s.core}` : s.label);

/** One entry per chain; built again when the library, the favourites or the list of chains changed. */
function chainIndex() {
  const map = roleIndex();
  const sig = [S.fams.length, S.stock.length, CHAIN_TEMPLATES.length, RK.list.length, S.user.favs.join(), [...rackBad()].join()].join('|');
  if (CL.index && CL.map === map && CL.sig === sig) return CL.index;
  CL.map = map; CL.sig = sig;
  famTexts = new Map(); devHits = new Map();
  CL.index = [...CHAIN_TEMPLATES, ...rackTemplates()].map((t, n) => {
    const ch = t.urack ? rackChain(t) : fixedChain(t), src = chainSource(t), state = ch.slots.map(slotState), proof = chainProof(t);
    const genres = CHAIN_RUBRICS.filter(r => r.group === 'genre' && (t.also || []).includes(r.id));
    const group = CHAIN_SOURCES.find(g => g.id === src.split('.')[0]);
    return {
      key: chainKey(t), n, t, ch, src, proof, state, ok: state.filter(x => x === 'ok').length, genres,
      order: CHAIN_SOURCES.indexOf(group) * 100 + Math.max(0, Object.keys(group.subs).indexOf(src.split('.')[1])),
      set: t.slots.some(s => s.set), devices: CHAIN_DEVICES.filter(([, re]) => t.slots.some(s => re.test(s.label))).map(d => d[0]),
      people: proof === 'ua' || (t.also || []).includes('famous'), uad: t.rubric === 'uad',
      hay: [t.name, t.desc, aimBare(t) ? chainAim(t) : '', t.src, group.name, sourceName(src), CHAIN_PROOF[proof][0], ...genres.map(g => g.name), t.paths ? 'parallel side by side' : '', ...ch.slots.flatMap(s => [s.label, CHAIN_ROLES[s.role]?.name, slotPlugin(s)])].join(' ').toLowerCase(),
    };
  });
  return CL.index;
}

/* ---------- filters ---------- */

const inOrigin = (r, o) => !o || (o === 'people' ? r.people : o === 'stock' ? r.t.rubric === 'stock' : o === 'uad' ? r.uad : r.proof === o);
const inSource = (r, s) => !s || (s === '*fav' ? chainFavs().includes(r.key) : s === '*rec' ? chainRecent().includes(r.key) : s.startsWith('*l:') ? !!listOf(s)?.chains.includes(r.key) : r.src === s || r.src.startsWith(s + '.'));
/** Everything but the source, so the numbers on the left say what a click there would show. */
function chainFilter() {
  const words = CL.q.toLowerCase().split(/\s+/).filter(Boolean);
  return chainIndex().filter(r => words.every(w => r.hay.includes(w)) && inGenre(r.t, CL.genre) && inOrigin(r, CL.origin)
    && (!CL.device || r.devices.includes(CL.device)) && (!CL.full || r.ok === r.state.length) && (!CL.set || r.set));
}
/** Over Live's browser the list can be read by what the chains are for instead of by their names. */
const byUse = () => settings().chainBy === 'use';
/** Grouped by use: in the window a click on a column sorts across the groups. */
const useGroups = () => byUse() && (docked() || CL.sort === 'src') && !(CL.src === '*rec' && !docked());
/** The switch, the same in the window and over Live's browser. */
const bySwitch = () => `<div class="seg clby" role="group" aria-label="Show the chains by"><button data-clby="" class="${byUse() ? '' : 'on'}" aria-pressed="${!byUse()}" title="The name first, grouped by instrument">By name</button><button data-clby="use" class="${byUse() ? 'on' : ''}" aria-pressed="${byUse()}" title="What the chain does first, grouped by its main use">By purpose</button></div>`;
function chainRows(list) {
  const rows = list.filter(r => inSource(r, CL.src)), rec = chainRecent();
  const name = (a, b) => a.t.name.localeCompare(b.t.name, 'en', { numeric: true });
  const by = {
    src: (a, b) => a.order - b.order || name(a, b), name,
    path: (a, b) => a.state.length - b.state.length || name(a, b),
    ready: (a, b) => b.ok / b.state.length - a.ok / a.state.length || name(a, b),
    proof: (a, b) => Object.keys(CHAIN_PROOF).indexOf(a.proof) - Object.keys(CHAIN_PROOF).indexOf(b.proof) || name(a, b),
  }[CL.sort];
  if (useGroups()) { const at = r => CHAIN_USES.findIndex(u => u[0] === chainUse(r.t)); return rows.sort((a, b) => (at(a) - at(b)) * (docked() ? 1 : CL.dir) || a.order - b.order || name(a, b)); }
  return rows.sort(CL.src === '*rec' && CL.sort === 'src' ? (a, b) => rec.indexOf(a.key) - rec.indexOf(b.key) : (a, b) => by(a, b) * CL.dir);
}

/* ---------- rendering ---------- */

/** Without the sources on the left they are a menu; over Live's browser they are always one, and the list on the left can be opened as well. */
const treeOff = () => docked() ? !settings().dockTree : !!settings().treeHidden;
function toggleTree() { if (docked()) settings().dockTree = treeOff(); else settings().treeHidden = !treeOff(); saveUser(); renderChainList(); }
/** Height of the rows above the chosen chain; the style keeps room for both. Nothing: the usual one. */
function listHeight(px) { const el = $('#clRows'); if (px) el.style.setProperty('--rows', px + 'px'); else el.style.removeProperty('--rows'); }

function renderChainList() {
  const el = $('#chains');
  if (!$('#clRows')) {
    el.innerHTML = `<aside class="cltree" id="clTree"></aside>
      <div class="clmain"><div class="clbar" id="clBar"></div><div class="clhead" id="clHead"></div><div class="clrows" id="clRows" role="listbox" aria-label="Chains"></div><div class="clsplit" id="clSplit" role="separator" aria-orientation="horizontal" aria-label="Height of the list" tabindex="0" title="Drag to change the height of the list. Double-click: usual height"></div><section class="clstage" id="clStage" aria-label="The chosen chain"></section></div>`;
  }
  el.classList.add('aslist');
  el.classList.toggle('notree', treeOff());
  listHeight(settings().listHeight);
  chainViewBar();
  if (CL.src.startsWith('*l:') && !listOf(CL.src)) CL.src = '';
  syncSearch(); closePick();
  const list = chainFilter(), n = s => list.filter(r => inSource(r, s)).length;
  const node = (id, name, sub = false) => { const c = n(id); return `<button data-clsrc="${id}" class="${sub ? 'sub ' : ''}${CL.src === id ? 'on' : ''}${c ? '' : ' zero'}">${esc(name)}<i>${c}</i></button>`; };
  const top = (id, name, title) => `<div class="cltop">${node(id, name)}<button class="cladd" data-cladd="${id}" title="${esc(title)}" aria-label="${esc(title)}">+</button></div>`;
  const own = g => chainLists().filter(l => l.group === g).map(l => {
    const id = `*l:${l.id}`, c = n(id);
    return `<div class="clown"><button data-clsrc="${id}" class="sub ${CL.src === id ? 'on' : ''}${c || !l.chains.length ? '' : ' zero'}"><span>${esc(l.name)}</span><i>${c}</i></button><button class="cladd" data-clmore="${l.id}" title="Rename or delete this list" aria-label="Rename or delete this list">⋯</button></div>`;
  }).join('');
  $('#clTree').innerHTML = `<div>${top('', 'All chains', 'New list')}${node('*fav', 'Favourites')}${node('*rec', 'Recently used')}${own('')}</div>
    <div><button data-tosong title="Measures a song and builds a rack for it, with the values set">Rack from a song…</button></div>
    ${CHAIN_SOURCES.map(g => `<div>${top(g.id, g.name, `New list in ${g.name}`)}${Object.entries(g.subs).map(([k, v]) => node(`${g.id}.${k}`, v, true)).join('')}${own(g.id)}</div>`).join('')}`;

  const opt = (v, l, cur) => `<option value="${esc(v)}" ${v === cur ? 'selected' : ''}>${esc(l)}</option>`;
  const dev = CHAIN_DEVICES.map(([d, , kind]) => [d, chainIndex().filter(r => r.devices.includes(d)).length, kind]).filter(d => d[1]);
  const any = CL.q || CL.genre || CL.origin || CL.device || CL.full || CL.set;
  // over Live's browser there is no tree on the left, so its entries are a menu
  const srcs = docked() || treeOff() ? `<select id="clSource" aria-label="Signal source" class="${CL.src ? 'on' : ''}">${opt('', `All chains (${n('')})`, CL.src)}${opt('*fav', `Favourites (${n('*fav')})`, CL.src)}${opt('*rec', `Recently used (${n('*rec')})`, CL.src)}${chainLists().map(l => opt(`*l:${l.id}`, `${l.name} (${n(`*l:${l.id}`)})`, CL.src)).join('')}
    ${CHAIN_SOURCES.map(g => `<optgroup label="${esc(g.name)}">${opt(g.id, `${g.name} (${n(g.id)})`, CL.src)}${Object.entries(g.subs).map(([k, v]) => opt(`${g.id}.${k}`, `${v} (${n(`${g.id}.${k}`)})`, CL.src)).join('')}</optgroup>`).join('')}</select>` : '';
  const flt = `<select id="clDevice" title="Shows only chains built around this piece of hardware, e.g. an 1176 or a Pultec." class="${CL.device ? 'on' : ''}">${opt('', 'Any hardware', CL.device)}${[...new Set(dev.map(d => d[2]))].map(k => `<optgroup label="${esc(k)}">${dev.filter(d => d[2] === k).map(([d, c]) => opt(d, `${d} (${c})`, CL.device)).join('')}</optgroup>`).join('')}</select>
    <select id="clOrigin" title="Where a chain comes from: known engineers and songs, UA Console presets, or PlugShelf’s own templates." class="${CL.origin ? 'on' : ''}">${ORIGINS.map(([v, l]) => opt(v, l, CL.origin)).join('')}</select>
    <select id="clGenre" title="Shows only chains made for this style. All-round: chains that fit any style." class="${CL.genre ? 'on' : ''}">${opt('', 'All genres', CL.genre)}${CHAIN_RUBRICS.filter(r => r.group === 'genre').map(r => opt(r.id, r.name, CL.genre)).join('')}${opt('any', 'All-round', CL.genre)}</select>
    <button class="cchip${CL.full ? ' on' : ''}" data-clflag="full" aria-pressed="${CL.full}" title="Shows only chains you can load in full: you have a fitting plugin for every module, no stand-ins.">Complete</button>
    <button class="cchip${CL.set ? ' on' : ''}" data-clflag="set" aria-pressed="${CL.set}" title="Shows only chains that come with starting values such as threshold, ratio or attack, so you do not start from zero.">With settings</button>
    ${docked() ? `<button class="cchip" data-clreset ${any ? '' : 'disabled'} title="Clears the search and all filters">Reset</button>` : any ? '<button class="link" data-clreset title="Clears the search and all filters. The selection on the left stays.">Reset</button>' : ''}`;
  $('#clBar').innerHTML = docked() ? dockChainBar(srcs, flt) : bySwitch() + srcs + flt;
  $('#chains').classList.toggle('table', docked() && dockTable());
  $('#chains').classList.toggle('byuse', byUse() && !docked());

  CL.rows = chainRows(list);
  const racks = CL.src.split('.')[0] === 'rack';
  const head = (id, name, tip) => `<button data-clsort="${id}" class="c-${id}${CL.sort === id ? ' on' : ''}" title="${esc(tip)}">${name}${CL.sort === id ? (CL.dir > 0 ? ' ↑' : ' ↓') : ''}</button>`;
  $('#clHead').innerHTML = `<button data-clsort="src" class="c-src${CL.sort === 'src' ? ' on' : ''}" title="${byUse() ? 'Grouped by main use' : 'Grouped by signal source'}">${CL.rows.length}</button>${byUse() && !docked() ? '<span class="c-aim">' + (racks ? 'Name' : 'Purpose') + '</span>' : ''}${head('name', racks && byUse() && !docked() ? 'Devices' : 'Chain', 'Sort by name')}${head('path', 'Signal path', 'Sort by the number of modules')}${head('ready', 'Ready', 'Modules you have a fitting plugin for. 3/4 means one module uses a stand-in. Click to sort.')}${head('proof', 'Origin', 'Where the chain comes from and how well that is documented. Click to sort.')}`;
  // a rack is known by its name; what is in it comes second
  const devices = r => pathLine(r.ch, s => `<span>${esc(slotPlugin(s))}</span>`);
  let last = null;
  const favs = new Set(chainFavs());
  $('#clRows').innerHTML = CL.rows.map((r, i) => {
    let h = '';
    if (useGroups()) { const u = chainUse(r.t); if (u !== last) { last = u; h = `<h5>${esc(useName(u))}</h5>`; } }
    else if (!byUse() && CL.sort === 'src' && CL.src !== '*rec' && r.src !== last) {
      last = r.src;
      const g = CHAIN_SOURCES.find(x => x.id === r.src.split('.')[0]).name, s = sourceName(r.src);
      // over Live's browser the menu above has said it already
      if (!docked() || CL.src !== r.src) h = `<h5>${docked() && CL.src === r.src.split('.')[0] && s !== g ? esc(s) : esc(g) + (s !== g ? ` · ${esc(s)}` : '')}</h5>`;
    }
    const all = r.ok === r.state.length;
    return `${h}<div class="clrow" role="option" data-i="${i}" aria-selected="false"${docked() ? ' data-tip="chain"' : ''}>
      <button class="star${favs.has(r.key) ? ' on' : ''}" data-clfav title="Favourite (F)">${STAR}</button>
      ${byUse() && !docked() ? r.t.urack ? `<span class="aim" title="${esc(r.t.name)}">${esc(r.t.name)}</span>` : `<span class="aim" title="${esc(chainAim(r.t))}">${esc(chainAim(r.t).replace(/\.$/, ''))}</span>` : ''}
      <b${docked() ? '' : ` title="${esc(byUse() && r.t.urack ? r.ch.slots.map(slotPlugin).join(' › ') : r.t.name)}"`}>${!byUse() || (docked() && (r.t.urack || dockTable())) ? esc(r.t.name) : docked() ? esc(chainAim(r.t).replace(/\.$/, '')) : r.t.urack ? devices(r) : dockNameLine(r)}</b>
      ${docked() && !dockTable() ? `<span class="path aim">${byUse() && !r.t.urack ? dockNameLine(r) : esc(chainAim(r.t))}</span>` : `<span class="path">${pathLine(r.ch, (s, k) => `<span class="${r.state[k]}" title="${esc(slotWhy(s, r.state[k]))}">${esc(slotPlugin(s))}</span>`)}</span>`}
      ${docked() ? dockRowEnd(r) : `<span class="rdy${all ? ' all' : ''}">${r.ok}/${r.state.length}</span>`}
      <span class="prf ${r.proof}" title="${esc(CHAIN_PROOF[r.proof][1])}">${esc(CHAIN_PROOF[r.proof][0])}</span></div>`;
  }).join('') || `<div class="empty"><h3>${listOf(CL.src)?.chains.length === 0 ? 'Empty list' : 'No chain found'}</h3><p>${CL.src === '*fav' && !chainFavs().length ? 'Mark chains with the star or the F key.' : listOf(CL.src)?.chains.length === 0 ? 'This list is still empty. Go to any chain and press L, or right-click it, to add it here.' : CL.src === '*rec' && !chainRecent().length ? 'Chains you load or open show up here.' : 'Try fewer words, or reset the filters.'}</p>${CL.src && list.length ? `<button class="btn" data-clsrc="">Show ${list.length} in all chains</button>` : ''}</div>`;
  CL.drawn = CL.index;
  if (docked()) { $('#clStage').innerHTML = ''; const at = CL.rows.findIndex(r => r.key === CL.sel); return selectChain(at < 0 ? 0 : at, false); }
  // a chain from elsewhere (song analysis, My Chains) has no row of its own
  if (C.chain && selectedChain()?.t.id !== C.chain.template) CL.sel = null;
  markRow();
  if (!C.chain && !settings().chain && CL.rows.length) selectChain(0, false); else renderChains();
}

const closePick = () => $('#pickPane')?.remove();
/** The choices of a menu as a pane: a line for every group, what belongs to it beside its name. A choice is made in the menu itself. */
function openPick(sel, keys = false) {
  closePick(); hideTip();
  const cell = (o, cls = '') => { const [, name, n] = o.text.match(/^(.*?)(?: \((\d+)\))?$/); return `<button data-v="${esc(o.value)}" class="${cls}${o.selected ? ' on' : ''}${n === '0' ? ' zero' : ''}" aria-pressed="${o.selected}">${esc(name)}${n ? `<i>${n}</i>` : ''}</button>`; };
  const loose = [...sel.children].filter(o => o.tagName === 'OPTION');
  // the first choice of a source is the whole group: it is the name of the line
  const line = g => { const l = [...g.children], all = l[0].text.startsWith(g.label + ' ('); return `<div>${all ? cell(l.shift(), 'all') : `<b>${esc(g.label)}</b>`}<p>${l.map(o => cell(o)).join('')}</p></div>`; };
  const pane = Object.assign(document.createElement('div'), { id: 'pickPane', className: sel.querySelector('optgroup') ? 'lines' : '', for: sel.id });
  pane.innerHTML = `<p>${loose.map(o => cell(o)).join('')}</p>${$$('optgroup', sel).map(line).join('')}`;
  document.body.append(pane);
  const bar = $('#clBar').getBoundingClientRect(), r = sel.getBoundingClientRect(), wide = Math.min(760, bar.width);
  Object.assign(pane.style, { width: wide + 'px', left: Math.max(bar.left, Math.min(r.left, bar.right - wide)) + 'px', top: r.bottom + 4 + 'px', maxHeight: innerHeight - r.bottom - 12 + 'px' });
  pane.onclick = e => { const b = e.target.closest('button'); if (!b) return; closePick(); sel.value = b.dataset.v; sel.dispatchEvent(new Event('change', { bubbles: true })); };
  if (keys) ($('.on', pane) || $('button', pane)).focus();
}
addEventListener('mousedown', e => { if ($('#pickPane') && !e.target.closest('#pickPane, #clBar select')) closePick(); }, true);
addEventListener('resize', closePick);
addEventListener('keydown', e => {
  const pane = $('#pickPane'); if (!pane) return;
  const all = $$('button', pane), at = all.indexOf(document.activeElement), step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
  if (e.key === 'Escape') { const id = pane.for; closePick(); $('#' + id)?.focus(); }
  else if (step) all[(at + step + all.length) % all.length].focus();
  else return;
  e.preventDefault(); e.stopPropagation();
}, true);

function slotWhy(s, state) {
  const p = slotPlugin(s);
  if ('dev' in s) return s.swapped ? `${p} instead of ${s.label}` : s.gone ? `${s.label}: not installed on this Mac` : p;
  return state === 'none' ? `${s.label}: no matching plugin installed, left out` : state === 'sub' ? `${s.want?.name || s.label}: not installed, ${p} is a comparable plugin` : p === s.label ? p : `${s.label}: ${p}`;
}

/** Marks the row of the chain that is shown. */
function markRow(scroll = false) {
  let i = CL.rows.findIndex(r => r.key === CL.sel);
  if (i < 0 && !docked() && C.chain) { i = CL.rows.findIndex(r => r.t.id === C.chain.template); if (i >= 0) CL.sel = CL.rows[i].key; }
  $$('#clRows .clrow').forEach(x => { const on = +x.dataset.i === i; x.classList.toggle('on', on); x.setAttribute('aria-selected', on); });
  if (scroll) $(`#clRows .clrow[data-i="${i}"]`)?.scrollIntoView({ block: 'nearest' });
}
/** Shows a chain of the list to work on. The one before can be brought back with Back, unless it was only looked at. */
function takeRow(r) {
  if (C.chain && !C.chain.browsed) remember();
  const put = () => {
    if (r.t.urack) C.chain = rackStub(r);
    else {
      C.chain = JSON.parse(JSON.stringify(r.ch));
      C.chain.missing = r.ch.slots.filter((s, i) => r.state[i] === 'none').map(s => s.label);
      C.chain.slots = C.chain.slots.filter(s => s.family || s.core);
    }
    C.chain.browsed = true;
    persistChain(); renderChains();
  };
  const st = $('#clStage'); if (st) st.scrollTop = 0;
  put();
  const mine = C.chain;
  // an instrument's preset takes a moment: only for the chain the user stops at, and not over a change already made
  if (!r.t.urack && !r.ready && r.ch.slots.some(wantsPreset)) { clearTimeout(CL.plan); CL.plan = setTimeout(async () => { await fixedPresets(r); r.ready = true; if (C.chain === mine && mine.browsed) put(); }, 300); }
}
function selectChain(i, scroll = true) {
  const r = CL.rows[i];
  CL.sel = r ? r.key : null;
  markRow(scroll);
  if (!docked()) { if (r) takeRow(r); return; }
  renderChainDetail();
  if (!r) return;
  // presets and macros take a moment: only for the chain the user stops at
  clearTimeout(CL.plan);
  const still = () => CL.sel === r.key && chainListOn();
  CL.plan = setTimeout(async () => { if (!still()) return; if (r.t.urack) { if (await planRack(r) && still()) renderChainDetail(); return; } await fixedPresets(r); if (await planFor(r.ch, still) && still()) renderChainDetail(); }, 400);
}
const selectedChain = () => CL.rows.find(r => r.key === CL.sel);

/** Instruments start from a fitting preset – always the same one. */
function fixedPresets(r) {
  if (r.t.urack) return Promise.resolve();
  return (r.presets ||= Promise.all(r.ch.slots.map(async (s, i) => {
    if (!wantsPreset(s)) return;
    await pickPreset(s, pool => pool[hash32(r.t.id + i) % pool.length]);
    if (s.core && s.role === 'inst' && !s.preset) s.family = null;      // Live's own Drum Rack instead
  })));
}

/** Over Live's browser: the open chain. In the window it stands below the list, drawn by renderChains. */
function renderChainDetail() { if (docked()) dockShowDetail(); else renderChains(); }

/* ---------- actions ---------- */

function noteRecent(r) {
  settings().chainRecent = [r.key, ...chainRecent().filter(k => k !== r.key)].slice(0, 40);
  saveUser();
}
function toggleChainFav(r) {
  const l = chainFavs();
  settings().chainFavs = l.includes(r.key) ? l.filter(k => k !== r.key) : [...l, r.key];
  saveUser();
  renderChainList();
}
/** A new own list in a category; with a chain, that chain goes straight in. */
async function newChainList(group, r = null) {
  const g = CHAIN_SOURCES.find(x => x.id === group);
  const name = await ask(g ? `New list in ${g.name}` : 'New list', 'e.g. My go-to chains, Album project, Client mixes');
  if (!name) return;
  chainLists().push({ id: Date.now().toString(36), name, group: g ? g.id : '', chains: r ? [r.key] : [] });
  saveUser();
  renderChainList();
  toast(r ? `“${r.t.name}” added to “${name}”` : `“${name}” created. Press L on a chain, or right-click it, to add it`, 'ok');
}
function toggleInList(l, r) {
  const has = l.chains.includes(r.key);
  l.chains = has ? l.chains.filter(k => k !== r.key) : [...l.chains, r.key];
  saveUser();
  renderChainList();
  toast(`“${r.t.name}” ${has ? 'removed from' : 'added to'} “${l.name}”`, 'ok');
}
/** The user's lists as menu entries, those of the chain's own category first. */
function listItems(r) {
  const g = r.src.split('.')[0], all = chainLists(), ls = [...all.filter(l => l.group === g), ...all.filter(l => l.group !== g)];
  return [...ls.map(l => ({ label: l.name, hint: l.chains.includes(r.key) ? '✓' : CHAIN_SOURCES.find(x => x.id === l.group)?.name || '', fn: () => toggleInList(l, r) })), ...(ls.length ? ['-'] : []), { label: 'New list…', fn: () => newChainList(g, r) }];
}
function listMenu(id, x, y) {
  const l = chainLists().find(k => k.id === id);
  if (!l) return;
  menu(x, y, [
    { label: 'Rename…', fn: async () => { const name = await ask('Rename list', '', l.name); if (name) { l.name = name; saveUser(); renderChainList(); } } },
    { label: 'Delete list…', fn: async () => {
      if (!await confirmDlg(`Delete “${l.name}”?`, 'Only the list is deleted. The chains in it stay.')) return;
      settings().chainLists = chainLists().filter(k => k !== l);
      saveUser();
      renderChainList();
    } },
  ]);
}
function chainRowMenu(r, x, y) {
  const l = listOf(CL.src);
  menu(x, y, [
    { label: 'Load in Live', bold: true, disabled: C.building || !canLoad(r), fn: () => loadChainRow(r) },
    ...(r.t.urack ? [] : [{ label: 'Edit', fn: () => openChainRow(r) }]),
    '-',
    { label: chainFavs().includes(r.key) ? 'Remove from favourites' : 'Add to favourites', fn: () => toggleChainFav(r) },
    { label: 'Add to list', sub: listItems(r) },
    ...(l ? [{ label: `Remove from “${l.name}”`, fn: () => toggleInList(l, r) }] : []),
  ]);
}

async function loadChainRow(r, name = r.t.name, load = true) {
  if (C.building || !canLoad(r)) return;
  if (r.t.urack) return rackGo(r, name === r.t.name ? '' : name, load);
  await fixedPresets(r);
  noteRecent(r);
  return buildRack(name, load, r.ch);
}
async function openChainRow(r) {
  if (r.t.urack && docked()) return dockOpenChain(r);
  noteRecent(r);
  // changes made below the list come along
  if (docked() || C.chain?.template !== r.t.id) { await fixedPresets(r); r.ready = true; takeRow(r); }
  if (!r.t.urack) choiceFits(r.t);
  persistChain();
  setChainView('chain', true);
}
/** The chain below the list, with everything that was changed in it. */
function loadShown() {
  const r = selectedChain();
  if (C.chain.urack) return rackGo(shownRack(), '', true);
  if (r) noteRecent(r);
  return buildRack(C.chain.name, true);
}
/** `take`: the shown chain goes into the Builder, else the own rack that waits there comes back. */
function setChainView(v, take = false) {
  settings().chainAlone = v === 'chain';
  if (v === 'chain' && settings().built) {
    if (take) C.history.push(JSON.stringify(settings().built)); else C.chain = settings().built;
    delete settings().built;
    persistChain();
  }
  if (take) delete C.chain.browsed;
  saveUser();
  $('#chains').innerHTML = '';
  $('#chains').scrollTop = 0;
  renderChains();
  syncSearch();
}
function chainSearch(q) { CL.q = q; $('#clRows').scrollTop = 0; CL.sel = null; renderChainList(); }

/** The search field on top belongs to the list while it is open. */
function syncSearch() {
  const on = chainListOn(), q = $('#q'), v = on ? CL.q : S.f.q || '';
  q.placeholder = on ? 'Search chains, engineers, plugins, hardware' : docked() ? dockHint() : 'Search plugins, makers, categories';
  if (q.value !== v && document.activeElement !== q) { q.value = v; }
  $('#qClear').hidden = !q.value;
}
const _showView = show;
show = function (v) { const q = $('#q'); if (v !== S.view) q.blur(); _showView(v); syncSearch(); };

function chainListKey(e, inField, inSearch) {
  hideTip();
  if (!$('#menu').hidden || !$('#modal').hidden) return;
  if ((inField && !inSearch) || e.metaKey || e.ctrlKey || e.altKey) return;
  const at = CL.rows.findIndex(r => r.key === CL.sel), r = CL.rows[at];
  if (!r && (docked() || !CL.rows.length)) return;
  const step = { ArrowDown: 1, ArrowUp: -1, PageDown: 12, PageUp: -12 }[e.key];
  if (step) { e.preventDefault(); const to = Math.max(0, Math.min(CL.rows.length - 1, at + step)); if (CL.open) { CL.open = CL.rows[to].key; CL.mod = 0; } return selectChain(to); }
  if (e.key === 'Enter' && !e.repeat) { if (!docked() && /BUTTON/.test(document.activeElement?.tagName)) return; e.preventDefault(); return !r ? selectChain(0) : docked() ? loadChainRow(r) : loadShown(); }
  if (inSearch || !r) return;
  if (e.key === ' ') { e.preventDefault(); if (!e.repeat) openChainRow(r); }
  if (e.key === 'f' || e.key === 'F') { e.preventDefault(); toggleChainFav(r); }
  if (e.key === 'l' || e.key === 'L') { e.preventDefault(); const b = ($('#chains [data-cltolist]') || $('#clRows .clrow.on')).getBoundingClientRect(); menu(b.left, b.bottom + 4, listItems(r)); }
}

let tipFor = null, tipTimer = 0;
function hideTip() { clearTimeout(tipTimer); tipFor = null; $('#clTip')?.remove(); }
function showTip(t) {
  if (!t.isConnected || !t.dataset.tip || t.matches('.clrow.open') || !$('#menu').hidden || !$('#modal').hidden) return;
  const b = document.createElement('div'), r = t.getBoundingClientRect();
  b.id = 'clTip';
  b.setAttribute('role', 'tooltip');
  if (t.dataset.tip === 'chain') b.innerHTML = dockChainTip(CL.rows[+t.dataset.i]); else b.textContent = t.dataset.tip;
  document.body.append(b);
  b.style.left = Math.max(8, Math.min(r.left, innerWidth - b.offsetWidth - 8)) + 'px';
  b.style.top = Math.max(8, r.bottom + 7 + b.offsetHeight > innerHeight ? r.top - b.offsetHeight - 7 : r.bottom + 7) + 'px';
}

(function bindChainList() {
  $('#cvBar').addEventListener('click', e => { if (e.target.closest('[data-clside]')) return toggleTree(); const v = e.target.closest('[data-clview]')?.dataset.clview; if (v && (v === 'chain') !== !!settings().chainAlone) setChainView(v); });
  const el = $('#chains');
  const keep = px => { settings().listHeight = px; saveUser(); listHeight(px); };
  el.addEventListener('pointerdown', e => {
    if (e.target.id !== 'clSplit') return;
    e.preventDefault();
    const bar = e.target, from = $('#clRows').offsetHeight - e.clientY;
    bar.setPointerCapture(e.pointerId);
    bar.onpointermove = m => listHeight(Math.max(1, from + m.clientY));
    bar.onpointerup = bar.onpointercancel = () => { bar.onpointermove = bar.onpointerup = bar.onpointercancel = null; keep($('#clRows').offsetHeight); };
  });
  el.addEventListener('dblclick', e => { if (e.target.id === 'clSplit') keep(null); });
  el.addEventListener('keydown', e => {
    const by = { ArrowUp: -32, ArrowDown: 32 }[e.key];
    if (e.target.id !== 'clSplit' || !by) return;
    e.preventDefault(); e.stopPropagation();
    listHeight($('#clRows').offsetHeight + by); keep($('#clRows').offsetHeight);
  });
  el.addEventListener('click', async e => {
    const t = e.target.closest('button'), row = e.target.closest('.clrow'), d = t?.dataset || {};
    if (!chainListOn()) return;
    t?.blur();                                   // the keys go on working on the list
    if ('clfav' in d) { const r = row ? CL.rows[+row.dataset.i] : selectedChain(); return r && toggleChainFav(r); }
    if ('dcload' in d) { selectChain(+row.dataset.i, false); return loadChainRow(CL.rows[+row.dataset.i]); }
    if ('dcmore' in d) return;
    if (row) return !docked() ? selectChain(+row.dataset.i) : e.detail > 1 ? undefined : dockToggle(+row.dataset.i);
    if (!t) return;
    const top = () => { $('#clRows').scrollTop = 0; renderChainList(); };
    if ('cladd' in d) return newChainList(d.cladd);
    if (d.clmore) { const b = t.getBoundingClientRect(); return listMenu(d.clmore, b.left, b.bottom + 4); }
    if ('clsrc' in d) { CL.src = d.clsrc; if (docked() && innerWidth < 460) settings().dockTree = false; return top(); }      // there it lies over the rows
    if (d.clflag) { CL[d.clflag] = !CL[d.clflag]; return top(); }
    if ('clreset' in d) { Object.assign(CL, { q: '', genre: '', origin: '', device: '', full: false, set: false }); $('#q').value = ''; return top(); }
    if ('clby' in d) { settings().chainBy = d.clby; saveUser(); CL.open = null; CL.sort = 'src'; CL.dir = 1; return top(); }
    if (d.clsort) { CL.dir = CL.sort === d.clsort ? -CL.dir : 1; CL.sort = d.clsort; return top(); }
    const r = selectedChain();
    if (!r) return;
    if ('cltolist' in d) { const b = t.getBoundingClientRect(); return menu(b.left, b.bottom + 4, listItems(r)); }
  });
  el.addEventListener('contextmenu', e => {
    if (!chainListOn()) return;
    const row = e.target.closest('.clrow'), own = e.target.closest('.clown');
    if (!row && !own) return;
    e.preventDefault();
    hideTip();
    if (own) return listMenu($('[data-clmore]', own).dataset.clmore, e.clientX, e.clientY);
    selectChain(+row.dataset.i, false);
    chainRowMenu(CL.rows[+row.dataset.i], e.clientX, e.clientY);
  });
  // explanations: the title texts of the list, but quicker and readable
  el.addEventListener('mouseover', e => {
    const t = chainListOn() && e.target.closest('[title], [data-tip]');
    if (t && t === tipFor) return;
    hideTip();
    if (!t) return;
    if (t.title) { t.dataset.tip = t.title; t.removeAttribute('title'); }
    tipFor = t;
    tipTimer = setTimeout(() => showTip(t), 350);
  });
  el.addEventListener('mouseleave', hideTip);
  el.addEventListener('mousedown', hideTip);
  el.addEventListener('scroll', hideTip, true);
  el.addEventListener('dblclick', e => { const row = e.target.closest('.clrow'); if (row && !e.target.closest('button')) (docked() ? loadChainRow : openChainRow)(CL.rows[+row.dataset.i]); });
  // the menus of the bar open as a pane with their groups side by side, not as one long list
  $('#chains').addEventListener('mousedown', e => { const s = e.target.closest('#clBar select'); if (s && !e.button) { e.preventDefault(); $('#pickPane')?.for === s.id ? closePick() : openPick(s); } });
  $('#chains').addEventListener('keydown', e => { const s = e.target.closest('#clBar select'); if (s && ['Enter', ' ', 'ArrowDown', 'ArrowUp'].includes(e.key)) { e.preventDefault(); e.stopPropagation(); openPick(s, true); } });
  el.addEventListener('change', e => {
    const k = { clDevice: 'device', clOrigin: 'origin', clGenre: 'genre' }[e.target.id];
    if (!k) return;
    CL[k] = e.target.value;
    e.target.blur();
    $('#clRows').scrollTop = 0;
    renderChainList();
  });
})();
