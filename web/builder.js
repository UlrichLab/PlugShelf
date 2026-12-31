'use strict';
/* PlugShelf – Builder: a rack from scratch. The strip with the plus opens the plugins by category; then every parameter of the chosen
   plugin is listed in groups, and those that are marked get a macro. A slot made this way holds `own`: the plugin and its parameters. */

const MACRO_MAX = 16;
const some = o => Object.keys(o).length > 0;
/** The parameters picked for the plugin that is in the slot; null when PlugShelf chooses the macros. */
const ownKnobs = s => (madeFor(s, s.own) ? s.own.list : null);
/** What was set by hand goes with the plugin; from a file, where the plugin only has a name, it is known by that. */
const madeFor = (s, x) => !!(x && s.family && (x.family === s.family || (!x.family && plainName(s.want?.name) === plainName(S.famBy.get(s.family)?.name))));
/** Macros renamed by hand: the knob's label, or its parameter when it was picked by hand, and the new name. */
const knobNames = s => (madeFor(s, s.names) ? s.names.v : {});
const knobKey = (s, k) => (ownKnobs(s)?.length === s._macros?.length ? ownKnobs(s)?.[k]?.name : null) || s._macros?.[k];
function nameKnob(s, key, name) {
  const v = { ...knobNames(s) };
  if (name) v[key] = name; else delete v[key];
  if (some(v)) s.names = { family: s.family, v }; else delete s.names;
}
/** Turns a name into a field; Enter or a click elsewhere takes it, Escape leaves it. An empty field brings the first name back. */
function nameInPlace(el, value, take) {
  const f = Object.assign(document.createElement('input'), { className: 'nameit', value, maxLength: 40 });
  let done = false;
  const end = ok => { if (done) return; done = true; const v = f.value.trim(); f.replaceWith(el); if (ok && v !== value) take(v); };
  f.onkeydown = e => { e.stopPropagation(); if (e.key === 'Enter') end(true); if (e.key === 'Escape') end(false); };
  f.onblur = () => end(true);
  f.onclick = f.ondblclick = e => { e.stopPropagation(); e.preventDefault(); };
  el.replaceWith(f); f.focus(); f.select();
}
/** Macros that are taken already: picked by hand elsewhere, or by the level of a path. */
const macrosTaken = (ch, but) => pathsOf(ch).length + ch.slots.reduce((n, s) => n + (s === but ? 0 : ownKnobs(s)?.length || 0), 0);

function initChain() {
  if (C.chain?.slots?.length) remember();
  delete settings().built;
  C.chain = { template: '', rubric: 'mixbus', also: [], name: 'New rack', desc: '', src: '', slots: [], missing: [], built: true };
  persistChain();
  renderChains();
}
/** Until it gets a name of its own, a rack is called after its plugins. */
function nameBuilt(ch) {
  if (ch.built && !ch.named) ch.name = ch.slots.map(s => S.famBy.get(s.family)?.name).filter(Boolean).slice(0, 3).join(' + ') + (ch.slots.length > 3 ? ' …' : '') || 'New rack';
}
const PLUS_STRIP = '<button class="addslot" data-addown title="Add a plugin and choose its macros" aria-label="Add a plugin"><i>+</i></button>';
function ownInfo(s) {
  const chips = Array.isArray(s._macros) ? s._macros.map((m, k) => `<span data-knob="${C.chain.slots.indexOf(s)}:${k}" title="Macro ${s._numbers?.[k] || ''} in the rack\nDouble-click to rename"><i>${s._numbers?.[k] || ''}</i><b>${esc(knobNames(s)[knobKey(s, k)] || m)}</b></span>`) : (ownKnobs(s) || []).map(k => `<span>${esc(knobNames(s)[k.name] || k.name)}</span>`);
  return `<div class="cs-info"><h6>Macros</h6><div class="cs-set mac">${chips.join('') || '<small>none</small>'}</div>${slotNotes(s)}<button class="btn sm" data-knobs>Choose macros</button></div>`;
}

/* ---------- parameters in groups ---------- */

const KNOB_KINDS = [
  ['Switches', /bypass|on\/off|\bpower\b|\benabled?\b|\bactive\b/i],
  ['Dynamics', /thresh|ratio|attack|release|\bknee|reduction|make-?up|compress|\bgate|\brange\b|\bhold\b|look-?ahead|sustain|ceiling|limit/i],
  ['Drive & colour', /drive|satur|distort|\bheat\b|warm|\btape|\btube|\bbias\b|harmonic|noise|crush|colou?r|charact/i],
  ['Time & space', /\btime|delay|feedback|decay|\bsize\b|reverb|diffus|damp|\broom\b|early|\btail/i],
  ['Movement', /\brate\b|depth|\blfo|speed|\bmod(ulation)?\b|sync|phase/i],
  ['Stereo', /width|stereo|\bpan\b|balance|\bmono\b|\blink|\bspread/i],
  ['EQ & filter', /freq|\bcut\b|shelf|bass|treble|\bhigh|\blow|\bmid\b|\bhf|\blf|\bmf|\bq\b|reso|\btone\b|bright|\bk?hz\b|\bair\b|slope|tilt|presence|pass\b|cutoff/i],
  ['Level & mix', /\bmix\b|\bdry|\bwet|gain|level|output|input|volume|trim|amount|blend/i],
];
const KNOB_COMMON = /^(low|high|mid|input|output|in|out|left|right|l|r|main|master|the|dry|wet|gain|mix|auto|hf|lf|mf)$/i;
/** Every parameter in one group: its band or section ("Band 1", "Osc 2", "Comp"), else what it does. */
function knobGroups(list) {
  const head = t => t.match(/^([^:\d]{1,24}): \S/)?.[1] || (t.match(/^(\D{0,23}[a-z]\D{0,3}\d{1,2})[ :_-]+\D/i)?.[1] || '').trim();
  const first = t => t.split(/[ :_-]/)[0], n = new Map(), add = k => k && n.set(k, (n.get(k) || 0) + 1);
  for (const p of list) { add('#' + head(p.title)); add('w' + first(p.title)); }
  const out = new Map();
  for (const p of list) {
    const h = head(p.title), w = first(p.title), kind = KNOB_KINDS.find(([, re]) => re.test(p.title))?.[0];
    const g = h && n.get('#' + h) > 1 ? h : w.length > 1 && w !== p.title && !KNOB_COMMON.test(w) && n.get('w' + w) > 2 ? w : kind || (p.steps === 1 ? 'Switches' : 'Other');
    if (!out.has(g)) out.set(g, []);
    out.get(g).push(p);
  }
  const last = g => (g === 'Other' ? 2 : g === 'Switches' ? 1 : 0);
  return [...out].sort((a, b) => last(a[0]) - last(b[0]));
}

/** A parameter's name under the heading of its band: “Gain” instead of “Band 1 Gain”. */
const shortIn = (g, t) => (t.length > g.length + 1 && t.startsWith(g) && t.slice(g.length).replace(/^[ :_-]+/, '')) || t;

/** Places in the picture: parameters at the same spot, such as those of one EQ band, share one. Large ones first, so that small ones lie on top. */
function knobSpots(at) {
  const out = [], over = (a, b) => Math.max(0, Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x)) * Math.max(0, Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y));
  for (const k of [...at].sort((a, b) => a.w * a.h - b.w * b.h)) {
    const o = out.find(o => over(o, k) > .5 * (o.w * o.h + k.w * k.h - over(o, k)));
    if (o) o.ps.push(k.i); else out.push({ x: k.x, y: k.y, w: k.w, h: k.h, round: k.round, ps: [k.i] });
  }
  return out.reverse();
}

/** Drum machines and the like show one part at a time, and all parts share its knobs: "P8 Pitch" is where "P1 Pitch" was found. */
function sharePlaces(at, list) {
  const kinds = new Map(), spot = i => at.find(k => k.ps.includes(i));
  list.forEach((p, i) => {
    const [, kind, no, rest] = p.title.match(/^(\D{0,20})(\d{1,2})(\D.*)$/) || []; if (!no) return;
    if (!kinds.has(kind)) kinds.set(kind, new Map());
    const parts = kinds.get(kind); if (!parts.has(no)) parts.set(no, []);
    parts.get(no).push({ i, rest });
  });
  for (const parts of kinds.values()) {
    const shown = [...parts.values()].filter(l => l.some(p => spot(p.i)));
    // several with places of their own, such as the bands of an equalizer, do not share
    if (parts.size < 3 || shown.length !== 1 || shown[0].filter(p => spot(p.i)).length < 3) continue;
    for (const l of parts.values()) if (l !== shown[0]) for (const p of l) { const o = shown[0].find(x => x.rest === p.rest); if (o) spot(o.i)?.ps.push(p.i); }
  }
}

/** The main controls: the largest knobs in the picture, as its maker drew them. Those of about the same size in reading order. */
function mainKnobs(at, list, w, h) {
  const l = at.filter(k => k.ps.length === 1 && list[k.ps[0]].steps !== 1 && !/bypass|unassigned|reserved/i.test(list[k.ps[0]].title))
    .map(k => ({ ...k, a: k.w * w, b: k.h * h })).filter(k => Math.max(k.a, k.b) < 2.2 * Math.min(k.a, k.b)).map(k => ({ ...k, size: Math.sqrt(k.a * k.b) }));
  const big = Math.max(...l.map(k => k.size)), step = k => Math.round(Math.log(big / k.size) / .3);
  return l.filter(k => k.size > .4 * big).sort((a, b) => step(a) - step(b) || Math.round((a.y - b.y) * 6) || a.x - b.x).slice(0, 8).map(k => list[k.ps[0]]);
}

/* ---------- the window: a plugin, then its parameters ---------- */

const BUILD = { cat: '', analog: false };
/** Plugins that can go into a rack; one instrument at most. */
function buildPool(ch, now) {
  const inst = ch.slots.some(s => s !== now && s.role === 'inst' && s.family);
  return S.fams.filter(f => canServe(f.key) && showable(f) && f.kind !== 'midi' && !(inst && f.kind === 'inst') && !S.user.hidden.includes(f.key) && (!isStockKey(f.key) || STOCK_RACK.has(f.key)));
}
const buildRole = f => (f.kind === 'inst' ? 'inst' : rackRole(f.key) || 'suite');

/** `now`: the slot to change; without it a new one is added, on the path `path`. `knobs`: straight to the parameters of its plugin. */
function openBuild(now = null, knobs = false, path = '') {
  const ch = C.chain, m = $('#modal'), pool = buildPool(ch, now), analog = f => !!famOriginal(f);
  let q = '', ask = 0;
  const close = () => { ask++; m.hidden = true; m.innerHTML = ''; m.onkeydown = null; };
  const frame = (title, sub, body, btns) => {
    m.innerHTML = `<div class="dlg build" role="dialog" aria-label="${esc(title)}"><header><div><h3>${esc(title)}</h3><p>${sub}</p></div><input class="field" id="bdQ" placeholder="Search" autocomplete="off" value="${esc(q)}"></header>${body}<div class="btns">${btns}</div></div>`;
    m.hidden = false;
    if (!docked()) $('#bdQ').focus();      // there the keyboard stays with Live until a field is clicked
    m.onkeydown = e => { if (e.key === 'Escape') close(); e.stopPropagation(); };
    $('[data-no]', m).onclick = close;
  };

  const choose = () => {
    ask++; q = '';
    const fits = f => (!BUILD.analog || analog(f)) && (!q || f.hay.includes(q.toLowerCase()));
    const draw = () => {
      const l = pool.filter(fits), count = new Map();
      for (const f of l) count.set(f.category, (count.get(f.category) || 0) + 1);
      const cats = Object.keys(CATS).filter(c => count.get(c));
      const own = [...count.keys()].filter(c => !CATS[c]);
      const here = q ? '' : [...cats, ...own].includes(BUILD.cat) ? BUILD.cat : '';
      $('.bdcats', m).innerHTML = [['', 'All', l.length], ...[...cats, ...own].map(c => [c, cat(c).label, count.get(c)])].map(([c, n, k]) => `<button data-c="${esc(c)}" class="${c === here ? 'on' : ''}" style="--h:${c ? cat(c).hue : 220}"><i></i>${esc(n)}<small>${k}</small></button>`).join('');
      // under a category by what the plugins do, in "All" by category
      const groups = new Map();
      for (const f of l.filter(f => !here || f.category === here).sort(mostUsed)) { const g = here ? jobLabel(f.jobs?.[0]) || cat(f.category).label : cat(f.category).label; if (!groups.has(g)) groups.set(g, []); groups.get(g).push(f); }
      const max = here || q ? 400 : 12;
      $('.bdlist', m).innerHTML = [...groups].sort((a, b) => b[1].length - a[1].length).map(([g, x]) => `<h5>${esc(g)}<span>${x.length > max ? `the ${max} you use most of ${x.length}` : x.length}</span></h5><div class="bdgrid">${x.slice(0, max).map(f => `<button data-k="${esc(f.key)}" class="${now?.family === f.key ? 'on' : ''}" title="${esc(f.name)} – ${esc(f.vendor)}${analog(f) ? `\nModels: ${esc(famOriginal(f).title)}` : ''}">${slotFace(f).replaceAll('<img ', '<img loading="lazy" ')}<b>${esc(f.name)}</b><small>${esc(f.vendor)}</small></button>`).join('')}</div>`).join('') || '<p class="hint">Nothing found.</p>';
    };
    frame(now ? 'Another plugin' : 'Add a plugin', 'Next you choose the parameters for its macros.',
      `<div class="bdbody"><nav class="bdcats" aria-label="Categories"></nav><div class="bdlist"></div></div>`,
      `<label class="check"><input type="checkbox" id="bdAnalog" ${BUILD.analog ? 'checked' : ''}> Analog style<small>models of known hardware</small></label><span class="grow"></span><button class="btn" data-no>Close</button>`);
    draw();
    $('#bdQ').oninput = e => { q = e.target.value.trim(); draw(); $('.bdlist', m).scrollTop = 0; };
    $('#bdAnalog').onchange = e => { BUILD.analog = e.target.checked; draw(); };
    $('.bdcats', m).onclick = e => { const b = e.target.closest('button'); if (!b) return; BUILD.cat = b.dataset.c; q = $('#bdQ').value = ''; draw(); $('.bdlist', m).scrollTop = 0; };
    $('.bdlist', m).onclick = e => { const b = e.target.closest('[data-k]'); if (b) params(S.famBy.get(b.dataset.k)); };
  };

  const params = async f => {
    const mine = ++ask, had = now?.family === f.key && ownKnobs(now);
    q = '';
    frame(f.name, 'Reading the parameters …', '<div class="bdknobs"><p class="hint">The plugin is opened once in the background. The first time this can take a few seconds.</p></div>', '<button class="btn" data-back>‹ Another plugin</button><span class="grow"></span><button class="btn" data-no>Close</button>');
    $('[data-back]', m).onclick = choose;
    let r;
    try { r = await api.post('/api/params', { family: f.key }); } catch { r = null; }
    if (mine !== ask) return;
    if (!r?.ok) { $('.bdknobs', m).innerHTML = `<p class="hint">${esc(f.name)} cannot be opened here, so it cannot go into a rack. The reason is often a missing licence.</p>`; $('header p', m).textContent = ''; return; }
    let groups = knobGroups(r.params);
    const room = MACRO_MAX - macrosTaken(ch, now), before = ch.slots.slice(0, now ? ch.slots.indexOf(now) : undefined).reduce((n, s) => n + (ownKnobs(s)?.length || 0), 0), same = (a, b) => a.id === b.id && a.name === b.title;
    // a new version of the plugin may have numbered them anew
    const picked = (had || []).map(k => r.params.find(p => same(k, p)) || r.params.find(p => p.title === k.name)).filter(Boolean);
    const names = had ? { ...knobNames(now) } : {}, spots = new Map();
    const draw = () => {
      const ql = q.toLowerCase(), hit = p => !ql || p.title.toLowerCase().includes(ql);
      $('header p', m).textContent = `${picked.length} chosen, ${room - picked.length} of ${MACRO_MAX} macros free in this rack`;
      $('.bdpicked', m).innerHTML = picked.map((p, i) => `<span title="${esc(p.title)}\nDouble-click to rename"><i>${before + i + 1}</i><b data-as="${r.params.indexOf(p)}">${esc(names[p.title] || p.title)}</b><button data-p="${r.params.indexOf(p)}" title="Remove" aria-label="Remove ${esc(p.title)}">×</button></span>`).join('') || `<small>To choose the macros, click ${spots.size ? 'a knob in the picture above or a parameter in the list below' : 'the parameters in the list below'}. The order is the order of the macros.</small>`;
      new Set(spots.values()).forEach(b => { const n = b.dataset.ps.split(',').map(i => picked.indexOf(r.params[i])).filter(k => k >= 0).map(k => before + k + 1); b.classList.toggle('on', n.length > 0); b.innerHTML = n.length ? `<span>${n.map(x => `<i>${x}</i>`).join('')}</span>` : ''; });
      const shut = new Set($$('.bdknobs details', m).filter(d => !d.open).map(d => d.dataset.g)), fresh = !$('.bdknobs details', m);
      $('.bdknobs', m).innerHTML = groups.map(([g, l], i) => [g, l.filter(hit), i]).filter(([, l]) => l.length).map(([g, l, i]) => {
        const open = ql || (fresh ? r.params.length <= 90 || i < 4 || l.some(p => picked.includes(p)) : !shut.has(g));
        return `<details data-g="${esc(g)}" ${open ? 'open' : ''}><summary>${esc(g)}<span>${l.length}</span></summary><div>${l.map(p => { const at = picked.indexOf(p); return `<button data-p="${r.params.indexOf(p)}" aria-pressed="${at >= 0}" title="${esc(p.title)}"><b>${esc(shortIn(g, p.title))}</b><small>${esc((p.text || '').trim())}</small></button>`; }).join('')}</div></details>`;
      }).join('') || `<p class="hint">${r.params.length ? 'Nothing found.' : 'This plugin has no parameters for macros. It can go into the rack without any.'}</p>`;
    };
    $('.bdknobs', m).insertAdjacentHTML('beforebegin', `${isStockKey(f.key) ? '' : `<div class="bdpic wait">${S.pics.thumbs[f.key] ? `<img src="${esc(S.pics.thumbs[f.key])}" alt="">` : ''}<p>Looking for its knobs in the picture …</p></div>`}<div class="bdpicked"></div>`);
    $('.bdknobs', m).innerHTML = '';
    $('.btns', m).insertAdjacentHTML('beforeend', `<button class="btn pri" data-yes>${now ? 'Apply' : 'Add to the rack'}</button>`);
    draw();
    if (!isStockKey(f.key)) api.post('/api/knobmap', { family: f.key }).catch(() => null).then(map => {
      if (mine !== ask) return;
      const pic = $('.bdpic', m), at = knobSpots((map?.knobs || []).map(k => ({ ...k, i: r.params.findIndex(p => p.id === k.id) })).filter(k => k.i >= 0));
      const main = mainKnobs(at, r.params, map?.w, map?.h), box = $('.bdknobs', m);
      sharePlaces(at, r.params);
      const text = k => (k.ps.length > 3 ? `${r.params[k.ps[0]].title} and ${k.ps.length - 1} more` : k.ps.map(i => r.params[i].title).join(', '));
      if (!at.length) { $('p', pic).textContent = map?.asleep ? 'Its knobs are looked up once your UAD hardware is connected. Until then, choose them in the list.' : 'Its knobs could not be found in the picture. Choose them in the list.'; return; }
      pic.classList.remove('wait');
      pic.innerHTML = `<div><img src="data:image/jpeg;base64,${map.image}" alt="">${at.map(k => `<button data-ps="${k.ps}" tabindex="-1" aria-hidden="true" data-n="${esc(text(k))}" class="${k.x > .8 ? 'l' : k.x + k.w < .2 ? 'r' : ''}${k.y < .12 ? ' u' : ''}${k.round ? ' round' : ''}" style="left:${k.x * 100}%;top:${k.y * 100}%;width:${k.w * 100}%;height:${k.h * 100}%"></button>`).join('')}</div>`;
      $$('button', pic).forEach(b => b.dataset.ps.split(',').forEach(i => spots.set(+i, b)));
      // not under the hand of somebody who is reading further down already
      if (main.length > 1 && main.length < r.params.length && !box.scrollTop) { groups = [['Main controls', main], ...knobGroups(r.params.filter(p => !main.includes(p)))]; box.innerHTML = ''; }
      draw();
    });
    // the same parameter in the picture and in the list
    const point = e => {
      const b = e.target.closest?.('[data-p], [data-as], [data-ps]'), l = b ? (b.dataset.ps ?? b.dataset.p ?? b.dataset.as).split(',') : [];
      $$('.hot', m).forEach(x => x.classList.remove('hot'));
      if (!b) return;
      l.forEach(i => { $$(`[data-p="${i}"]`, m).forEach(x => x.classList.add('hot')); spots.get(+i)?.classList.add('hot'); });
      if (!b.closest('.bdpic')) return;
      const row = $(`.bdknobs [data-p="${l[0]}"]`, m), d = row?.closest('details');
      if (!row) return;
      d.open = true; row.scrollIntoView({ block: 'nearest' });
    };
    m.querySelector('.dlg').onmouseover = m.querySelector('.dlg').onfocusin = point;
    m.querySelector('.dlg').ondblclick = e => {
      const b = e.target.closest('[data-as]'); if (!b) return;
      const p = r.params[+b.dataset.as];
      nameInPlace(b, names[p.title] || p.title, v => { if (v && v !== p.title) names[p.title] = v; else delete names[p.title]; draw(); });
    };
    $('#bdQ').oninput = e => { const was = q; q = e.target.value.trim(); if (was && !q) $('.bdknobs', m).innerHTML = ''; draw(); };
    m.querySelector('.dlg').onclick = e => {
      const b = e.target.closest('[data-p], [data-ps]'), l = b && (b.dataset.p ?? b.dataset.ps).split(',').map(Number); if (!b) return;
      // several at one place: which one?
      if (l.length > 1) { e.stopPropagation(); return menu(e.clientX, e.clientY, l.map(i => ({ label: r.params[i].title, hint: picked.includes(r.params[i]) ? '✓' : (r.params[i].text || '').trim(), fn: () => toggle(r.params[i]) }))); }
      toggle(r.params[l[0]]);
    };
    const toggle = p => {
      const at = picked.indexOf(p);
      if (at >= 0) picked.splice(at, 1); else if (picked.length >= room) return toast(`A rack has ${MACRO_MAX} macros, and all of them are taken.`, 'warn'); else picked.push(p);
      draw();
    };
    $('[data-yes]', m).onclick = () => {
      if (C.chain !== ch) return close();
      remember();
      const s = now || { tip: '', prefer: '', locked: false, ...(path ? { path } : {}) };
      if (s.family !== f.key) { for (const k of Object.keys(s)) if (!['path', 'locked'].includes(k)) delete s[k]; s.tip = s.prefer = ''; }
      Object.assign(s, { role: buildRole(f), label: jobLabel(f.jobs?.[0]) || cat(f.category).label, family: f.key, own: { family: f.key, list: picked.map(p => ({ id: p.id, name: p.title })) } });
      s.names = { family: f.key, v: Object.fromEntries(Object.entries(names).filter(([k]) => picked.some(p => p.title === k))) };
      if (!some(s.names.v)) delete s.names;
      if (!now) ch.slots.splice(s.role === 'inst' ? 0 : ch.slots.length, 0, s);
      normPaths(ch);
      persistChain(); close(); renderChains();
      flashSlot(ch.slots.indexOf(s));
    };
  };
  if (knobs && now) params(S.famBy.get(now.family)); else choose();
  m.onclick = e => { if (e.target === m) close(); };
}

$('#chains').addEventListener('click', e => {
  const b = e.target.closest('#initChain, [data-addown], [data-knobs], [data-tobuilder]');
  if (!b) return;
  if (b.id === 'initChain') return initChain();
  if ('tobuilder' in b.dataset) return setChainView('chain', true);
  if ('addown' in b.dataset) return openBuild(null, false, pathsOf(C.chain).length ? '>' : '');
  if ('knobs' in b.dataset) return openBuild(C.chain.slots[+b.closest('.cslot').dataset.i], true);
});
$('#chains').addEventListener('dblclick', e => {
  const ch = C.chain, title = e.target.closest('[data-rackname]'), b = e.target.closest('[data-knob]');
  if (title) return nameInPlace(title, ch.name, v => { remember(); if (v) { ch.name = v; ch.named = true; } else delete ch.named; persistChain(); renderChains(); });
  if (!b || !ch) return;
  const [i, k] = b.dataset.knob.split(':').map(Number), s = ch.slots[i], el = $('b', b), key = s && knobKey(s, k);
  if (!key) return;
  nameInPlace(el, knobNames(s)[key] || s._macros[k], v => { if (C.chain !== ch) return; remember(); nameKnob(s, key, v === s._macros[k] ? '' : v); persistChain(); renderChains(); });
});
