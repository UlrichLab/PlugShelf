'use strict';
const plainName = s => (s || '').toLowerCase().normalize('NFKD').replace(/[^a-z0-9]/g, '');
/* PlugShelf – what the search strip over Live finds and loads. The strip itself is a small window of the app (Strip.swift);
   it asks this page, so favourites, usage, categories and replacements are the same everywhere. */

const STRIP_KEY = { on: true, code: 'KeyP', mods: ['ctrl', 'alt'] };
const stripKey = () => ({ ...STRIP_KEY, ...(settings().strip || {}) });
let stripState = null;      // what the app says about the shortcut

/** Up to 8 results for the strip: plugins, then chains – chains first when the text describes a sound. */
function stripSearch(q) {
  if (!S.lib) return [];
  const text = q.trim(), u = S.user;
  const plug = f => ({ id: 'f:' + f.key, title: f.name, sub: [f.vendor, cat(f.category).label].filter(Boolean).join(' · '), tag: f.stock ? 'Live' : FMT_LABEL[pickItem(f)?.format] || '' });
  const chain = r => ({ id: 'c:' + r.key, title: r.t.name, sub: r.ch.slots.map(slotPlugin).join(' › '), tag: 'Chain' });
  const can = f => (f.stock || f.loadable) && !u.hidden.includes(f.key) && (f.stock || pickItem(f));
  if (!text) {
    // nothing typed yet: what was used last, then the favourites
    const last = S.fams.filter(f => u.lastUsed[f.key]).sort((a, b) => u.lastUsed[b.key] - u.lastUsed[a.key]);
    return [...new Set([...last, ...S.fams.filter(f => u.favs.includes(f.key))])].filter(can).slice(0, 8).map(plug);
  }
  // typed in a hurry: "proq4", "valhallaroom"
  const bare = plainName(text), points = f => score(f, text) || (bare.length > 2 && plainName(f.vendor + f.name).includes(bare) ? (plainName(f.name).startsWith(bare) ? 60 : 20) : 0);
  const best = f => points(f) - (f.stock ? 5 : 0) + (u.favs.includes(f.key) ? 8 : 0);
  // versions of one plugin: the newest first
  const line = f => f.name.replace(/\s*\d+$/, ''), no = f => +(f.name.match(/(\d+)$/)?.[1] || 0);
  const fs = S.fams.filter(f => can(f) && points(f) > 0).map(f => [Math.floor(best(f)), f]).sort((a, b) => b[0] - a[0] || line(a[1]).localeCompare(line(b[1])) || no(b[1]) - no(a[1])).map(x => x[1]);
  const words = text.toLowerCase().split(/\s+/), n = r => r.t.name.toLowerCase();
  const usable = r => r.ch.slots.some(s => s.family);
  const named = chainIndex().filter(r => usable(r) && words.every(w => n(r).includes(w))).sort((a, b) => n(a).indexOf(words[0]) - n(b).indexOf(words[0]) || n(a).localeCompare(n(b)));
  const said = findChains(text, 8).filter(x => usable(x.r) && x.share >= .6).map(x => x.r);
  const sound = !fs.length || (words.length > 2 && !fs.some(f => f.name.toLowerCase().includes(text.toLowerCase())));
  // a plugin's name also turns up chains that merely use it: only those named so
  const cs = [...new Map([...named, ...(sound ? said : [])].map(r => [r.key, r])).values()];
  return sound ? [...cs.slice(0, 5).map(chain), ...fs.slice(0, 3).map(plug), ...cs.slice(5).map(chain)].slice(0, 8)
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
  const k = stripKey();
  return `<div class="box" id="stripBox">
      <h2>Search strip ${k.on ? (stripState?.ok ? `<span class="tag ok">${esc(stripState.label)}</span>` : stripState ? '<span class="tag warn">not active</span>' : '') : '<span class="tag">off</span>'}</h2>
      <p>One shortcut opens a slim search over Live. Type, press Return, and the plugin or chain is on the selected track. Live stays in front.</p>
      <div class="btns"><button class="btn" id="stripRec">${stripBox.rec ? 'Press the keys…' : 'Change shortcut'}</button><button class="btn" id="stripShow">Try it</button></div>
      <label class="check" style="margin-top:12px"><input type="checkbox" id="stripOn" ${k.on ? 'checked' : ''}> Use the shortcut while PlugShelf is running</label>
      ${stripBox.msg || (k.on && stripState && !stripState.ok) ? `<p class="hint" style="padding:8px 0 0">${esc(stripBox.msg || stripState.msg)}</p>` : ''}
    </div>`;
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
    if (e.target.id === 'stripShow') return api.post('/api/strip', { show: true });
    if (e.target.id !== 'stripRec') return;
    if (stripBox.rec) return cancel();
    stripBox.rec = true; stripBox.msg = '';
    // while recording, the old shortcut must not open the strip
    await api.post('/api/strip', { on: false }).catch(() => {});
    addEventListener('keydown', key, true); addEventListener('blur', cancel);
    renderSetup();
  });
  el.addEventListener('change', e => { if (e.target.id === 'stripOn') setStripKey({ on: e.target.checked }); });
})();
