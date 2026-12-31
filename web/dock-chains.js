'use strict';
/* PlugShelf – Chains over Live's browser. There is no room for a tree on the left and details on the right, so the list gets all of it:
   one line for the source and the filters, a click opens a chain where it stands, with its plugins as pictures, and the arrow loads it. */

CL.open = null; CL.mod = 0; CL.flt = false;
const LOAD_ICON = '<svg viewBox="0 0 24 24"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 20h14"/></svg>';

/** The list of the window, with the plugins of every chain and columns to sort by. */
const dockTable = () => !!settings().dockTable;
/** The names of what is filtered right now. */
function dockFilters() {
  return [CL.full && 'Complete', CL.set && 'With settings', CL.device, CL.origin && ORIGINS.find(o => o[0] === CL.origin)?.[1],
    CL.genre && (CL.genre === 'any' ? 'All-round' : CHAIN_RUBRICS.find(r => r.id === CL.genre)?.name)].filter(Boolean);
}
/** The line on top: the source, a button for the filters, and what is on. */
function dockChainBar(source, filters) {
  // the button itself says what is on, so no second line repeats it
  const on = dockFilters(), name = CL.flt || !on.length ? 'Filter' : on[0] + (on.length > 1 ? ` +${on.length - 1}` : '');
  return `<div class="dcline"><button class="cchip dcico${treeOff() ? '' : ' sel'}" data-dctree aria-expanded="${!treeOff()}" aria-label="Sidebar" title="All sources and your lists as a sidebar (Cmd+Shift+S)">${svg('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/>')}</button>${source}<button class="cchip dcico${dockTable() ? ' sel' : ''}" data-dctable aria-pressed="${dockTable()}" aria-label="Signal path" title="Every chain with its signal path, as in the list of the window">${svg('<path d="M4 6h16M4 12h16M4 18h16"/>')}</button><button class="cchip dcico" data-dcdice aria-label="Random chain" title="Opens a random one of the chains in the list">${DICE}</button><button class="cchip dcico song" data-tosong aria-label="Rack from a song" title="Rack from a song: measures a song and builds a rack for it, with the values set">${svg('<path d="M9 18V6l10-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="16.5" cy="16" r="2.5"/>')}</button><button class="cchip${on.length ? ' on' : ''}" data-dcflt aria-expanded="${CL.flt}" title="${on.length ? esc(on.join(', ')) : 'Only complete chains, with settings, by hardware, origin or genre'}"><span>${esc(name)}</span></button></div>
    ${CL.flt ? `<div class="dcfilters">${bySwitch()}${filters}</div>` : ''}
    <p class="dcprog" id="rackProg" role="status" ${C.building ? '' : 'hidden'}>${esc(C.buildText || 'Building the rack…')}</p>`;
}
/** At the end of a row: how many of the plugins are here, and under the mouse the button that loads. An open row has its text and buttons itself. */
function dockRowEnd(r) {
  const n = r.state.length, can = !C.building && canLoad(r), sub = r.state.filter(s => s === 'sub').length, none = r.state.filter(s => s === 'none').length;
  const why = [sub ? `${sub} replaced by a comparable plugin` : '', none ? `${none} not installed, left out` : ''].filter(Boolean).join(', ');
  return `<span class="meta"></span><span class="rdy${r.ok === n ? ' all' : ''}" title="${esc(r.ok === n ? 'You have every plugin of this chain' : `${r.ok} of ${n} plugins as named: ${why}`)}">${r.ok}/${n}</span>
    <button class="dcload" data-dcload ${can ? '' : 'disabled'} title="Load in Live, on the selected track (Enter)">${LOAD_ICON}<span>Load</span></button><button class="btn dcmore" data-dcmore title="Add to a list, edit, save as rack">⋯</button>`;
}
function dockChainDetail(r) {
  const { t, ch } = r;
  CL.mod = Math.max(0, Math.min(CL.mod, ch.slots.length - 1));
  // parallel paths do not start new lines: a letter on the pictures says which path they are in, with name and level on the first
  const ps = pathsOf(ch), abc = id => String.fromCharCode(65 + ps.findIndex(p => p.id === id)), tiles = [];
  for (const id of ps.length ? pathOrder(ch) : ['']) {
    const p = ps.find(x => x.id === id), own = ch.slots.map((s, i) => [s, i]).filter(([s]) => (s.path || '') === id);
    const tag = first => p ? `<u title="Parallel path ${esc(p.name)}, ${gainText(p.gain)}">${abc(id)}${first ? ` ${esc(p.name)} ${gainText(p.gain)}` : ''}</u>` : first && id ? '<u>All together</u>' : '';
    if (p && !own.length) tiles.push(`<div class="dcmod"><span class="dcpic bare">${tag(true)}<s>untouched</s></span></div>`);
    own.forEach(([s, i], k) => {
      const st = slotState(s), f = S.famBy.get(s.family), name = st === 'none' ? s.label : slotPlugin(s), pic = f ? picsOn() && S.pics.thumbs[f.key] : maxPic(s.file);
      tiles.push(`<button class="dcmod ${st}${i === CL.mod ? ' on' : ''}" data-dcmod="${i}" style="--m:${moduleHue(i)}"${st === 'sub' || st === 'none' ? ` title="${esc(slotWhy(s, st))}"` : ''}>
      <span class="dcpic">${pic ? `<img class="bg" src="${esc(pic)}${pic.includes('?') ? '&' : '?'}s=blur" alt="" decoding="async"><img src="${esc(pic)}${pic.includes('?') ? '&' : '?'}s=tile" alt="" decoding="async">` : `<s>${esc(st === 'none' ? 'missing' : f?.vendor || (s.maker || s.label))}</s>`}<em>${i + 1}</em>${tag(!k)}<b>${esc(name)}</b></span></button>`);
    });
  }
  // as few lines as possible, and within them the largest pictures
  const cols = (max, min) => Math.max(min, Math.ceil(tiles.length / Math.ceil(tiles.length / max)));
  const s = ch.slots[CL.mod] || {}, st = slotState(s), p = slotPlugin(s), was = s.want?.name || s.label;
  const rack = !!t.urack, vals = rack ? '' : Object.entries(s.set || {}).map(([k, v]) => `<span>${esc(setLabel(k, v))}</span>`).join(''), extra = (rack ? rackSlotKnobs(s) : '') + slotNotes(s) + (rack ? rackSwapButton(r, s) : '');
  // the marked picture already says which plugin this is about
  const what = st === 'sub' ? `Instead of ${was}` : p !== s.label ? s.label : '', text = [s.tip, s.preset && `Preset: ${s.preset.name}`].filter(Boolean).join(' ');
  return `<div class="dcmods" style="--c:${cols(4, 3)};--n:${cols(3, 2)}">${tiles.join('')}</div>
    ${what || text || vals || extra ? `<div class="dcinfo" style="--m:${moduleHue(CL.mod)}">${what || text ? `<p>${what ? `<b class="${st}">${esc(what)}</b> ` : ''}${esc(text)}</p>` : ''}${vals ? `<div class="cs-set">${vals}</div>` : ''}${extra}</div>` : ''}
    ${miniRack(ch)}
    ${t.src || !['own', 'rack'].includes(r.proof) ? `<p class="src"><span class="prf ${r.proof}">${esc(CHAIN_PROOF[r.proof][0])}</span> ${esc(t.src || CHAIN_PROOF[r.proof][1])}</p>` : ''}`;
}
/** The open chain stands right below its row; the row itself does not move under the mouse. */
/** By purpose the name stands below, with the instrument where no menu says it. */
const dockNameLine = r => `${esc(r.t.name)}${CL.src === r.src ? '' : ` <i>${esc(sourceName(r.src))}</i>`}`;
function dockShowDetail() {
  const r = selectedChain(), old = $('#clInline'), row = r && CL.open === r.key && $(`#clRows .clrow[data-i="${CL.rows.indexOf(r)}"]`);
  $$('#clRows .clrow.open').forEach(x => x !== row && x.classList.remove('open'));
  if (!row) { old?.remove(); return; }
  const el = old && old.previousElementSibling === row ? old : document.createElement('div');
  if (el !== old) { old?.remove(); el.id = 'clInline'; row.after(el); }
  row.classList.add('open');
  $('.meta', row).innerHTML = `${byUse() && !r.t.urack && !dockTable() ? dockNameLine(r) : esc(chainAim(r.t))}${chainOrigin(r.t) ? ` <i>${esc(chainOrigin(r.t))}</i>` : ''}${r.genres.length ? ` <i>${esc(r.genres.map(g => g.name).join(', '))}</i>` : ''}`;
  el.innerHTML = dockChainDetail(r);
  $$('[data-mod]', el).forEach(x => x.classList.toggle('hl', +x.dataset.mod === CL.mod));     // the macros of the chosen plugin
}
function dockToggle(i) {
  const r = CL.rows[i], box = $('#clRows'), y = () => $(`#clRows .clrow[data-i="${i}"]`).getBoundingClientRect().top, was = y();
  CL.open = CL.open === r.key ? null : r.key; CL.mod = 0;
  selectChain(i, false);
  box.scrollTop += y() - was;
  if (!CL.open) return;
  // a double-click must still find its row, so the view moves only after it
  setTimeout(() => {
    const el = $('#clInline'), row = el?.previousElementSibling;
    if (!el || CL.open !== r.key) return;
    const b = box.getBoundingClientRect(), over = el.getBoundingClientRect().bottom - b.bottom, room = row.getBoundingClientRect().top - b.top;
    if (over > 0 && room > 0) box.scrollBy({ top: Math.min(over + 8, room), behavior: 'smooth' });
  }, 320);
}

$('#chains').addEventListener('click', e => {
  if (!docked() || !chainListOn()) return;
  const t = e.target.closest('button'), d = t?.dataset || {}, r = selectedChain();
  if ('dcdice' in d && CL.rows.length) { let i; do i = Math.floor(Math.random() * CL.rows.length); while (CL.rows.length > 1 && CL.rows[i].key === CL.open); CL.open = null; dockToggle(i); $(`#clRows .clrow[data-i="${i}"]`).scrollIntoView({ block: 'start' }); }
  if ('dctree' in d) return toggleTree();
  if ('dctable' in d) { settings().dockTable = !dockTable(); saveUser(); renderChainList(); }
  if ('dcflt' in d) { CL.flt = !CL.flt; renderChainList(); }
  if ('dcmod' in d || 'mod' in d) {
    // a longer or shorter text above the rack must not move the knob away from the mouse
    const y = () => $('#clInline .mrack').getBoundingClientRect().top, was = y();
    CL.mod = +(d.dcmod ?? d.mod); dockShowDetail();
    if ('mod' in d) $('#clRows').scrollTop += y() - was;
  }
  if ('dcmore' in d && r) {
    const b = t.getBoundingClientRect();
    menu(b.left, b.bottom + 4, [
      { label: 'Add to list', sub: listItems(r) },
      ...(r.t.urack ? [] : [{ label: 'Open in the Builder', fn: () => openChainRow(r) }]),
      { label: 'Save as Ableton rack…', disabled: C.building || !canLoad(r), fn: async () => { const name = await ask('Save as Ableton rack', 'Goes to your User Library – with the key knobs on named macros.', r.t.name); if (name) loadChainRow(r, name, false); } },
    ]);
  }
});

/** Opens a chain where it stands in the list, for links from other pages. */
function dockOpenChain(r) {
  settings().chainAlone = false; show('chains');
  const at = () => CL.rows.findIndex(x => x.key === r.key);
  if (at() < 0) { Object.assign(CL, { src: '', q: '', genre: '', origin: '', device: '', full: false, set: false }); $('#q').value = ''; renderChainList(); }
  const i = at();
  if (i < 0) return;
  CL.open = null; dockToggle(i);
  $(`#clRows .clrow[data-i="${i}"]`).scrollIntoView({ block: 'start' });
}

/** Everything a row has to cut off: the whole name, what the chain is for, and its plugins in order. */
function dockChainTip(r) {
  return `<b>${esc(r.t.name)}</b><p>${esc(chainAim(r.t))}</p><small>${r.ch.slots.map(s => esc(slotPlugin(s))).join(' › ')}</small>`;
}
