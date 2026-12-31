'use strict';
const plainName = s => (s || '').toLowerCase().normalize('NFKD').replace(/[^a-z0-9]/g, '');
/* PlugShelf – what the search strip over Live finds and loads. The strip itself is a small window of the app (Strip.swift);
   it asks this page, so favourites, usage, categories and replacements are the same everywhere. */

const STRIP_KEY = { on: true, code: 'KeyP', mods: ['ctrl', 'alt'] };
const stripKey = () => ({ ...STRIP_KEY, ...(settings().strip || {}) });
let stripState = null;      // what the app says about the shortcut

/* ---------- what it offers (Setup → What the search offers) ---------- */

const STRIP_SHOW = { plugins: true, stock: true, chains: true, from: '', kind: '', chainFrom: '', first: 'recent' };
const stripShow = () => ({ ...STRIP_SHOW, ...(settings().stripShow || {}) });
/** The two questions the search asks: may this plugin, may this chain be offered? A list that was deleted counts as "all". */
function stripFilter(o = stripShow()) {
  const u = S.user, coll = o.from.startsWith('c:') ? u.collections.find(c => c.id === o.from.slice(2)) : null;
  const only = o.from === 'favs' ? new Set(u.favs) : coll ? new Set(coll.items) : null, hidden = new Set(u.hidden);
  const list = o.chainFrom.startsWith('*l:') ? listOf(o.chainFrom) : null, src = o.chainFrom.startsWith('*l:') && !list ? '' : o.chainFrom;
  return {
    fam: f => (f.stock ? o.stock : o.plugins) && (f.stock || f.loadable) && !hidden.has(f.key) && (!only || only.has(f.key)) && (!o.kind || f.kind === o.kind) && !!(f.stock || pickItem(f)),
    chain: r => o.chains && canLoad(r) && (src === 'mine' ? !!r.t.mine : inSource(r, src)),
    narrow: !!src,
  };
}

/** Up to 8 results for the strip: plugins, then chains – chains first when the text describes a sound. */
function stripSearch(q) {
  if (!S.lib) return [];
  const text = q.trim(), u = S.user, o = stripShow(), may = stripFilter(o), can = may.fam, usable = may.chain;
  const plug = f => ({ id: 'f:' + f.key, title: f.name, sub: [f.vendor, f.jobs?.length ? jobLabel(f.jobs[0]) : cat(f.category).label].filter(Boolean).join(' · '), tag: f.stock ? 'Live' : FMT_LABEL[pickItem(f)?.format] || '' });
  const chain = r => ({ id: 'c:' + r.key, title: r.t.name, sub: r.ch.slots.map(slotPlugin).join(' › '), tag: 'Chain' });
  if (!text) {
    // nothing typed yet: what was used last and the favourites, in the order chosen in Setup
    if (o.first === 'none') return [];
    const mix = (last, favs) => [...new Set(o.first === 'favs' ? [...favs, ...last] : [...last, ...favs])];
    const fs = mix(S.fams.filter(f => u.lastUsed[f.key]).sort((a, b) => u.lastUsed[b.key] - u.lastUsed[a.key]), S.fams.filter(f => u.favs.includes(f.key))).filter(can);
    const by = new Map(o.chains ? chainIndex().map(r => [r.key, r]) : []), cs = mix(chainRecent(), chainFavs()).map(k => by.get(k)).filter(r => r && usable(r));
    const n = Math.max(8 - cs.length, 5);
    return [...fs.slice(0, n).map(plug), ...cs.slice(0, 8 - Math.min(fs.length, n)).map(chain)];
  }
  // typed in a hurry: "proq4", "valhallaroom"
  const bare = plainName(text), points = f => score(f, text) || (bare.length > 2 && plainName(f.vendor + f.name).includes(bare) ? (plainName(f.name).startsWith(bare) ? 60 : 20) : 0);
  const best = f => points(f) - (f.stock ? 5 : 0) + (u.favs.includes(f.key) ? 8 : 0);
  // versions of one plugin: the newest first
  const line = f => f.name.replace(/\s*\d+$/, ''), no = f => +(f.name.match(/(\d+)$/)?.[1] || 0);
  const fs = S.fams.filter(f => can(f) && points(f) > 0).map(f => [Math.floor(best(f)), f]).sort((a, b) => b[0] - a[0] || line(a[1]).localeCompare(line(b[1])) || no(b[1]) - no(a[1])).map(x => x[1]);
  const words = text.toLowerCase().split(/\s+/), n = r => r.t.name.toLowerCase();
  const named = chainIndex().filter(r => usable(r) && words.every(w => n(r).includes(w))).sort((a, b) => n(a).indexOf(words[0]) - n(b).indexOf(words[0]) || n(a).localeCompare(n(b)));
  const said = (o.chains ? findChains(text, may.narrow ? 400 : 8) : []).filter(x => usable(x.r) && x.share >= .6).map(x => x.r);
  const sound = !fs.length || (words.length > 2 && !fs.some(f => f.name.toLowerCase().includes(text.toLowerCase())));
  // a plugin's name also turns up chains that merely use it: only those named so
  const cs = [...new Map([...named, ...(sound ? said : [])].map(r => [r.key, r])).values()];
  return sound && cs.length ? [...cs.slice(0, 5).map(chain), ...fs.slice(0, 3).map(plug), ...cs.slice(5).map(chain)].slice(0, 8)
    : [...fs.slice(0, cs.length ? 5 : 8).map(plug), ...cs.map(chain), ...fs.slice(5).map(plug)].slice(0, 8);
}

/** Loads a result. A chain comes back as `rack`: the app builds it, so it does not depend on this page's timers. */
async function stripGo(id) {
  const key = id.slice(2);
  if (id.startsWith('f:')) {
    const f = S.famBy.get(key);
    if (!f) return { ok: false, msg: 'This plugin is no longer in the library.' };
    toast.said = null;
    await loadFam(f);
    return { ok: toast.said?.kind === 'ok', msg: toast.said?.msg || '' };
  }
  const r = chainIndex().find(x => x.key === key);
  if (r?.t.urack) { toast.said = null; await loadUserRack(r.t.urack); return { ok: toast.said?.kind === 'ok', msg: toast.said?.msg || '' }; }
  if (!r) return { ok: false, msg: 'This chain is no longer there.' };
  if (C.building) return { ok: false, msg: 'A rack is already being built.' };
  await fixedPresets(r);
  await planFor(r.ch);
  const rack = rackOrder(r.ch, r.t.name, true);
  if (!rack) return { ok: false, msg: 'None of the plugins in this chain can be opened.' };
  noteRecent(r);
  return { ok: true, rack };
}

/* ---------- the shortcut ---------- */

async function applyStrip() {
  if (!window.__plugshelfApp) return;
  try { stripState = await api.post('/api/strip', stripKey()); } catch { stripState = null; }
  if (S.view === 'setup') renderSetup();
}
function stripBox() {
  if (!window.__plugshelfApp) return '';
  const k = stripKey(), bad = stripBox.msg || (k.on && stripState && !stripState.ok ? stripState.msg || 'The shortcut could not be set.' : '');
  const state = !k.on ? '<span class="tag">off</span>' : stripState?.ok ? '<span class="tag ok">active</span>' : '<span class="tag warn">not active</span>';
  return `<div class="box stripbox${k.on ? '' : ' off'}" id="stripBox">
      <h2>Search inside Live ${state}</h2>
      <div class="sbkeys" aria-label="${esc(stripKeys().map(x => x[1] || x[0]).join(' + '))}">${stripKeys().map(([sign, name]) => `<kbd><b>${esc(sign)}</b>${name ? `<small>${esc(name)}</small>` : ''}</kbd>`).join('<i>+</i>')}</div>
      <div class="sbtext"><p>Press it in Ableton Live, type, Return: the plugin is on the selected track.</p>${bad ? `<p class="sbbad">${esc(bad)}</p>` : ''}</div>
      <div class="sbdo"><label class="check"><input type="checkbox" id="stripOn" ${k.on ? 'checked' : ''}> On</label><div class="btns"><button class="btn sm" id="stripRec">${stripBox.rec ? 'Press the keys…' : 'Change'}</button><button class="btn sm" id="stripShow">Try it</button></div></div>
    </div>`;
}
/** The shortcut key by key: [sign, name]. The letter is the one this keyboard has there, as soon as the app has said so. */
function stripKeys() {
  const k = stripKey(), signs = { ctrl: ['⌃', 'Control'], alt: ['⌥', 'Option'], shift: ['⇧', 'Shift'], cmd: ['⌘', 'Command'] };
  const last = (stripState?.ok && stripState.label || '').replace(/[⌃⌥⇧⌘]/g, '') || k.code.replace(/^(Key|Digit)/, '');
  return [...Object.keys(signs).filter(m => k.mods.includes(m)).map(m => signs[m]), [last, '']];
}
/** The tile in Setup: what the search over Live offers. */
function stripShowBox() {
  if (!window.__plugshelfApp) return '';
  const o = stripShow(), u = S.user, may = stripFilter(o), chains = o.chains ? chainIndex().filter(may.chain).length : 0;
  const n = stock => S.fams.filter(f => !!f.stock === stock && may.fam(f)).length, count = (x, one, many) => `<b>${x}</b> ${x === 1 ? one : many}`;
  const opt = (v, l, now) => `<option value="${esc(v)}"${v === now ? ' selected' : ''}>${esc(l)}</option>`, group = (l, x) => (x ? `<optgroup label="${l}">${x}</optgroup>` : '');
  const got = [o.plugins && count(n(false), 'plugin', 'plugins'), o.stock && count(n(true), 'Live device', 'Live devices'), o.chains && count(chains, 'chain', 'chains')].filter(Boolean).join(', ');
  const fams = o.plugins || o.stock;
  return `<div class="box" id="stripShowBox">
      <h2>What the search offers</h2>
      <p>For the search you open inside Live.</p>
      <div class="ssel" role="group" aria-label="What to offer">${[['plugins', 'Plugins'], ['stock', 'Live devices'], ['chains', 'Chains']].map(([k, l]) => `<button data-sshow="${k}" class="${o[k] ? 'on' : ''}" aria-pressed="${!!o[k]}">${l}</button>`).join('')}</div>
      <div class="sopts">
        <label class="${fams ? '' : 'off'}"><span>Plugins from</span><select id="ssFrom" ${fams ? '' : 'disabled'}>${opt('', 'The whole library', o.from)}${opt('favs', 'My favourites', o.from)}${group('Collections', u.collections.map(c => opt('c:' + c.id, c.name, o.from)).join(''))}</select></label>
        <label class="${fams ? '' : 'off'}"><span>Kind</span><select id="ssKind" ${fams ? '' : 'disabled'}>${opt('', 'Instruments and effects', o.kind)}${opt('inst', 'Instruments only', o.kind)}${opt('fx', 'Effects only', o.kind)}</select></label>
        <label class="${o.chains ? '' : 'off'}"><span>Chains from</span><select id="ssChains" ${o.chains ? '' : 'disabled'}>${opt('', 'All chains', o.chainFrom)}${opt('*fav', 'My favourites', o.chainFrom)}${opt('mine', 'My Chains', o.chainFrom)}${group('My lists', chainLists().map(l => opt('*l:' + l.id, l.name, o.chainFrom)).join(''))}${group('Area', CHAIN_SOURCES.map(s => opt(s.id, s.name, o.chainFrom)).join(''))}</select></label>
        <label><span>Before you type</span><select id="ssFirst">${opt('recent', 'Last used, then favourites', o.first)}${opt('favs', 'Favourites, then last used', o.first)}${opt('none', 'Nothing', o.first)}</select></label>
      </div>
      <p class="hint" style="padding:10px 0 0">Offers ${got}.</p>
    </div>`;
}
function setStripShow(k, v) {
  const o = stripShow();
  // one of the three always stays on, or the search would be empty
  if (k in { plugins: 1, stock: 1, chains: 1 } && !v && ['plugins', 'stock', 'chains'].every(x => x === k || !o[x])) return toast('At least one stays on.', 'warn');
  settings().stripShow = { ...o, [k]: v };
  saveUser(); renderSetup();
}
async function setStripKey(k) {
  const old = settings().strip;
  settings().strip = { ...stripKey(), ...k };
  await applyStrip();
  // a shortcut that is taken does not replace one that works
  if (k.code && stripState && !stripState.ok) { stripBox.msg = stripState.msg; if (old) settings().strip = old; else delete settings().strip; await applyStrip(); } else stripBox.msg = '';
  saveUser();
  if (S.view === 'setup') renderSetup();
}
(function () {
  const el = $('#setup');
  const stop = () => { stripBox.rec = false; removeEventListener('keydown', key, true); removeEventListener('blur', cancel); };
  const cancel = () => { stop(); applyStrip(); };
  function key(e) {
    e.preventDefault(); e.stopPropagation();
    if (e.repeat || /^(Control|Alt|Shift|Meta)/.test(e.key)) return;
    if (e.key === 'Escape' && !e.ctrlKey && !e.altKey && !e.metaKey) return cancel();
    stop();
    setStripKey({ on: true, code: e.code, mods: [e.ctrlKey && 'ctrl', e.altKey && 'alt', e.shiftKey && 'shift', e.metaKey && 'cmd'].filter(Boolean) });
  }
  el.addEventListener('click', async e => {
    const w = e.target.dataset?.sshow;
    if (w) { setStripShow(w, !stripShow()[w]); return $(`[data-sshow="${w}"]`)?.focus(); }
    if (e.target.id === 'stripShow') return api.post('/api/strip', { show: true });
    if (e.target.id !== 'stripRec') return;
    if (stripBox.rec) return cancel();
    stripBox.rec = true; stripBox.msg = '';
    // while recording, the old shortcut must not open the strip
    await api.post('/api/strip', { on: false }).catch(() => {});
    addEventListener('keydown', key, true); addEventListener('blur', cancel);
    renderSetup();
  });
  el.addEventListener('change', e => {
    const id = e.target.id, k = { ssFrom: 'from', ssKind: 'kind', ssChains: 'chainFrom', ssFirst: 'first' }[id];
    if (k) { setStripShow(k, e.target.value); return $('#' + id)?.focus(); }
    if (id === 'stripOn') setStripKey({ on: e.target.checked }); });
})();
