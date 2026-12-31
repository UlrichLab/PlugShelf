'use strict';
/* PlugShelf – Live's own seven Collections in the Library, with the names and contents they have in Live.
   Live stays the original: nothing is copied or kept here, the app reads Live's index again when it has changed. */

S.lcolls = [];
// Live's fixed order: red, orange, yellow, green, blue, purple, grey
const LC_COLOURS = ['#ff4d47', '#ff9b2f', '#f3dc3b', '#58c84f', '#3c8dff', '#a45bff', '#9a9a9a'];
const LC_HUES = [2, 32, 53, 115, 215, 268, 220];
const LC_TYPES = { rack: 'Rack', preset: 'Preset', max: 'Max for Live', device: 'Live device', plugin: 'Plugin' };
const lcOf = coll => /^l:/.test(coll || '') ? S.lcolls.find(c => c.n === +coll.slice(2)) : null;

/** Max devices PlugShelf knows are shown as their normal tile, with their picture. */
function lcSort(list) {
  const max = new Map(S.fams.filter(f => f.path).map(f => [f.path.normalize('NFC'), f.key]));
  return list.map(c => {
    const own = c.items.filter(x => x.type === 'max').map(x => [x, max.get(x.path.normalize('NFC'))]).filter(x => x[1]), known = new Set(own.map(x => x[0]));
    return { n: c.n, name: c.name, keys: new Set([...c.families.filter(k => S.famBy.has(k)), ...own.map(x => x[1])]), items: c.items.filter(x => !known.has(x) && LC_TYPES[x.type] && x.type !== 'plugin'), rest: c.items.filter(x => !LC_TYPES[x.type] || x.type === 'plugin') };
  });
}
async function loadLiveColls() {
  let raw;
  try { raw = await api.get('/api/livecolls'); } catch { return; }
  const now = JSON.stringify(raw) + S.fams.length;
  if (!Array.isArray(raw) || !S.lib || now === loadLiveColls.seen) return;
  loadLiveColls.seen = now;
  S.lcolls = lcSort(raw);
  if (S.f.coll && /^l:/.test(S.f.coll) && !lcOf(S.f.coll)) S.f.coll = null;
  if (S.view === 'lib') renderLib();
}

const liveCollSide = () => !S.lcolls.length ? '' : '<h4>Live Collections</h4>' + S.lcolls.map(c =>
  `<button class="item${S.f.coll === 'l:' + c.n ? ' on' : ''}" data-coll="l:${c.n}" data-drop="l:${c.n}"><i class="dot" style="background:${LC_COLOURS[c.n - 1]}"></i><span class="t">${esc(c.name)}</span><span class="n">${c.keys.size + c.items.length}</span></button>`).join('');

/** Racks, presets and devices of the collection, after its plugins. */
function liveCollItems() {
  const c = lcOf(S.f.coll), q = S.f.q.toLowerCase().trim();
  if (!c || S.f.kind !== 'all' || S.f.cat || S.f.maker || S.f.formats.size) return [];
  return c.items.map((x, i) => ({ ...x, i })).filter(x => q.split(/\s+/).every(w => (x.name + ' ' + LC_TYPES[x.type]).toLowerCase().includes(w)));
}
const liveCollCards = l => l.map(x => `<div class="card" data-lc="${x.i}" title="${esc(x.name)}" style="--h:${LC_HUES[lcOf(S.f.coll).n - 1]}"><div class="face"><div class="fv">${LC_TYPES[x.type]}</div><div class="fn">${esc(x.name)}</div><div class="ff"><span class="fc">${esc(lcOf(S.f.coll).name)}</span></div></div></div>`).join('');
/** What PlugShelf only knows by name: Live opens it. */
function liveCollRest() {
  const c = lcOf(S.f.coll), n = {};
  for (const x of c?.rest || []) { const k = x.type === 'plugin' ? 'plugin that is not installed' : x.type; n[k] = (n[k] || 0) + 1; }
  const l = Object.entries(n).map(([k, v]) => `${v} ${v > 1 ? (k.startsWith('plugin') ? 'plugins that are not installed' : k + 's') : k}`);
  return l.length ? `<div class="hint lcrest" title="${esc(c.rest.map(x => x.name).join('\n'))}">In Live also: ${l.join(', ')}</div>` : '';
}

/** Into one of Live's Collections or out of it. Live takes it over within seconds; until then the page shows it already. */
const canLiveColl = f => S.lcolls.length > 0 && (f.path ? f.path.includes('/User Library/') : !f.stock);
const liveCollMenu = f => !canLiveColl(f) ? [] : [{ label: 'Live Collections', sub: S.lcolls.map(c => ({ label: c.name, hint: c.keys.has(f.key) ? '✓' : '', fn: () => setLiveColl(c.n, f.key, !c.keys.has(f.key)) })) }];
async function setLiveColl(n, key, on) {
  const c = S.lcolls.find(x => x.n === n), f = S.famBy.get(key);
  if (!c || !f || c.keys.has(key) === on) return;
  if (!canLiveColl(f)) return toast('Only plugins and devices from the User Library can go into a Live Collection from here', 'err');
  let r;
  try { r = await api.post('/api/livecolls/set', { family: f.path ? '' : f.key, load: (pickItem(f) || f.items[0])?.id || '', path: f.path || '', n, on }); } catch { r = { ok: false, msg: 'PlugShelf is not responding' }; }
  if (!r.ok) return toast(r.msg || 'That did not work', 'err');
  const now = S.lcolls.find(x => x.n === n);
  if (on) now?.keys.add(key); else now?.keys.delete(key);
  toast(on ? `${f.name} → ${c.name}` : `${f.name} removed from ${c.name}`, 'ok');
  if (S.view === 'lib') renderLib();
  setTimeout(loadLiveColls, 10000);
}

async function loadLiveCollItem(i) {
  const c = lcOf(S.f.coll), x = c?.items[i];
  if (!x) return;
  let r;
  try { r = await api.post('/api/livecolls/load', { collection: c.name, n: c.n, file: x.file, instrument: !!x.instrument }); } catch { r = { ok: false, msg: 'PlugShelf is not responding' }; }
  toast(r.ok ? `${x.name} → Live` : (r.msg || 'Loading failed'), r.ok ? 'ok' : 'err', r.offline ? { label: 'Setup', fn: () => show('setup') } : null);
}
$('#grid').addEventListener('click', e => {
  const c = e.target.closest('[data-lc]');
  if (!c || (docked() && e.detail > 1)) return;
  if (!dblOn()) return loadLiveCollItem(+c.dataset.lc);
  $$('#grid [data-lc].sel').forEach(x => x.classList.remove('sel'));
  c.classList.add('sel');
});
$('#grid').addEventListener('dblclick', e => { const c = e.target.closest('[data-lc]'); if (c && dblOn()) loadLiveCollItem(+c.dataset.lc); });

// Something was sorted into a collection in Live: seen when PlugShelf comes to the front, and over Live's browser every few seconds.
addEventListener('focus', loadLiveColls);
setInterval(() => { if (docked() && S.view === 'lib' && !document.hidden) loadLiveColls(); }, 8000);
