'use strict';
/* PlugShelf – paths side by side in the chain view: how they are drawn, moved, blended, and what the rack gets. */

const PATH_MAX = 6, PATH_LOW = -40;
const pathsOf = ch => (ch.paths?.length > 1 ? ch.paths : []);
/** Modules stand in the order the signal takes: before the paths, path by path, behind them. */
function normPaths(ch) {
  const ps = pathsOf(ch);
  if (!ps.length) { delete ch.paths; ch.slots.forEach(s => { delete s.path; }); return ch; }
  const at = new Map([['', 0], ...ps.map((p, i) => [p.id, i + 1]), ['>', ps.length + 1]]);
  ch.slots.forEach(s => { if (s.role === 'inst' || !at.has(s.path)) delete s.path; });
  ch.slots.sort((a, b) => at.get(a.path || '') - at.get(b.path || ''));      // stable: the order inside a path stays
  return ch;
}
const pathOrder = ch => ['', ...pathsOf(ch).map(p => p.id), '>'];
function movable(ch, i, by) {
  const s = ch.slots[i], next = ch.slots[i + by], here = s.path || '';
  if (next && (next.path || '') === here) return true;
  const o = pathOrder(ch), g = o.indexOf(here) + by;
  return !!pathsOf(ch).length && s.role !== 'inst' && g >= 0 && g < o.length;
}
/** One step earlier or later; at the end of a path into the next one. Returns the new place. */
function moveSlot(ch, i, by) {
  if (!movable(ch, i, by)) return i;
  const s = ch.slots[i], next = ch.slots[i + by], here = s.path || '';
  if (next && (next.path || '') === here) { ch.slots[i] = next; ch.slots[i + by] = s; return i + by; }
  const o = pathOrder(ch);
  s.path = o[o.indexOf(here) + by];
  if (!s.path) delete s.path;
  normPaths(ch);
  return ch.slots.indexOf(s);
}
/** "+ Path": a chain in one line gets the untouched signal next to its effects; a chain with paths gets one more. */
function addPath(ch) {
  const ps = pathsOf(ch);
  if (!ps.length) {
    ch.paths = [{ id: 'dry', name: 'Dry', gain: 0 }, { id: 'a', name: 'Path A', gain: -6 }];
    ch.slots.forEach(s => { if (s.role !== 'inst') s.path = 'a'; });
  } else {
    const id = [...'abcdefghijkl'].find(c => !ps.some(p => p.id === c));
    ps.push({ id, name: `Path ${id.toUpperCase()}`, gain: -6 });
  }
  return normPaths(ch);
}
/** Takes a path away with its modules; with one path left, that one is the line again. */
function dropPath(ch, id) {
  ch.paths = pathsOf(ch).filter(p => p.id !== id);
  ch.slots = ch.slots.filter(s => s.path !== id);
  return normPaths(ch);
}
/** The paths as the rack builder takes them. A path none of whose plugins is here would be a second dry signal: it is left out. */
const rackPaths = ch => { const l = pathsOf(ch).filter(p => { const own = ch.slots.filter(s => s.path === p.id); return !own.length || own.some(s => s.family); }); return l.length > 1 ? l.map(p => ({ id: p.id, name: p.name, gain: p.gain })) : []; };
const keepPaths = ch => (pathsOf(ch).length ? { paths: pathsOf(ch).map(p => ({ id: p.id, name: p.name, gain: p.gain })) } : {});

/** The level a macro position stands for – Live's fader curve, −70 to +6 dB, in half dB. */
function gainAt(value) {
  const t = [[-70, 0], [-66, .0115], [-50, .0915], [-40, .157], [-36, .187], [-35, .195], [-30, .2384], [-28.01, .2575], [-27.25, .266], [-25, .2905], [-24.26, .2992], [-20, .355], [-18, .4], [6, 1]];
  const n = Math.max(0, Math.min(127, value)) / 127, k = Math.max(1, t.findIndex(x => n <= x[1]));
  return Math.round(2 * (t[k - 1][0] + (n - t[k - 1][1]) / (t[k][1] - t[k - 1][1]) * (t[k][0] - t[k - 1][0]))) / 2;
}
const gainText = g => (g <= -70 ? '−∞ dB' : `${g > 0 ? '+' : g < 0 ? '−' : ''}${Math.abs(g)} dB`);

/* ---------- drawing ---------- */

function flowHtml(ch, cards, animate) {
  const cls = `flow${animate ? ' anim' : ''}`, ps = pathsOf(ch), of = id => cards.filter((_, i) => (ch.slots[i].path || '') === id).join('');
  if (!ps.length) return `<div class="${cls}">${cards.join('')}</div>`;
  const line = id => { const c = of(id); return c && `<div class="${cls}">${c}</div>`; };
  return `${line('')}<div class="lanes"><h5>Side by side<span>every path gets the same signal, their outputs are added up</span></h5>${ps.map(p => {
    const own = of(p.id);
    return `<section class="lane" data-path="${esc(p.id)}"><header><button class="ln" data-lane-name title="Rename this path">${esc(p.name)}</button>
      <label title="How loud this path is in the blend – also a macro in the rack"><input type="range" min="${PATH_LOW}" max="6" step="1" value="${Math.max(PATH_LOW, p.gain)}" data-lane-gain aria-label="Level of ${esc(p.name)}"><output>${gainText(p.gain)}</output></label>
      <button class="btn sm" data-lane-add title="Add a module to this path">+ Module</button><button class="lx" data-lane-del title="Remove this path and its modules" aria-label="Remove path ${esc(p.name)}">×</button></header>
      ${own ? `<div class="${cls}">${own}</div>` : '<p class="hint">The untouched signal.</p>'}</section>`;
  }).join('')}</div>${line('>')}`;
}
/** The signal path in one line: A › ( B › C | D ) › E */
function pathLine(ch, one) {
  const ps = pathsOf(ch), of = id => ch.slots.map((s, i) => [s, i]).filter(([s]) => (s.path || '') === id).map(([s, i]) => one(s, i)).join('<i>›</i>');
  if (!ps.length) return ch.slots.map(one).join('<i>›</i>');
  return [of(''), `<i>(</i>${ps.map(p => of(p.id) || `<span>${esc(p.name)}</span>`).join('<i>|</i>')}<i>)</i>`, of('>')].filter(Boolean).join('<i>›</i>');
}
/** A heading in the list's details where a path begins. */
function laneHead(ch, i) {
  const ps = pathsOf(ch), here = ch.slots[i].path || '';
  if (!ps.length || (i ? ch.slots[i - 1].path || '' : '') === here) return '';
  // paths without modules in front of this one are named as well
  const from = i ? pathOrder(ch).indexOf(ch.slots[i - 1].path || '') : 0, to = pathOrder(ch).indexOf(here);
  return pathOrder(ch).slice(from + 1, to + 1).map(id => { const p = ps.find(x => x.id === id); return `<li class="lhead">${p ? `${esc(p.name)}<span>${gainText(p.gain)}</span>` : 'Together again'}</li>`; }).join('');
}

(function () {
  const el = $('#chains'), pathAt = e => { const l = e.target.closest('.lane'); return l && C.chain && pathsOf(C.chain).find(p => p.id === l.dataset.path); };
  el.addEventListener('click', async e => {
    const b = e.target.closest('#addPath, [data-lane-name], [data-lane-add], [data-lane-del]');
    if (!b) return;
    const ch = C.chain, p = pathAt(e);
    if (b.id === 'addPath') { remember(); addPath(ch); persistChain(); return renderChains(); }
    if (!p) return;
    if ('laneAdd' in b.dataset) { const r = b.getBoundingClientRect(); return chainListOn() ? addSlotMenu(r.left, r.bottom + 4, p.id) : openBuild(null, false, p.id); }
    if ('laneDel' in b.dataset) { remember(); dropPath(ch, p.id); persistChain(); renderChains(); return toast(`“${p.name}” is removed.`, 'ok', { label: 'Undo', fn: undoChain }); }
    const name = (await ask('Name of this path', 'Its level macro in the rack is called the same.', p.name))?.trim().slice(0, 24);
    if (name && C.chain === ch) { remember(); p.name = name; persistChain(); renderChains(); }
  });
  let before = null;
  el.addEventListener('input', e => { if (!('laneGain' in e.target.dataset)) return; const p = pathAt(e); if (!p) return; before ??= JSON.stringify(C.chain); p.gain = +e.target.value; e.target.nextElementSibling.textContent = gainText(p.gain); });
  el.addEventListener('change', e => { if (!('laneGain' in e.target.dataset)) return; if (before) C.history.push(before); before = null; persistChain(); planMacros(); const u = $('#undoChain'); if (u) u.disabled = !C.history.length; });
})();
