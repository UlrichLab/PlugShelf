'use strict';
/* PlugShelf – “What’s new”: after an update a window lists everything that has come since the version used before,
   also when several versions were skipped, sorted by the part of the app: Chains, Library, Setup, Design … The text is CHANGELOG.md, which every app carries with it. */

/** CHANGELOG.md as a list of versions, newest first: [{ version, date, parts: [{ title, items }] }] */
function readChanges(text) {
  const out = [];
  let v = null, part = null;
  for (const line of String(text || '').split(/\r?\n/)) {
    const head = line.match(/^## +v?(\d[\w.]*)(?:\s+[–—-]\s+(.*))?$/);
    if (head) { v = { version: head[1], date: (head[2] || '').trim(), parts: [] }; part = null; out.push(v); continue; }
    if (!v) continue;
    const sub = line.match(/^### +(.*)$/), item = line.match(/^[-*] +(.*)$/);
    if (sub) { part = { title: sub[1].trim(), items: [] }; v.parts.push(part); continue; }
    if (item || line.trim()) {
      if (!part) { part = { title: '', items: [] }; v.parts.push(part); }
      // a line that goes on belongs to the point above it
      if (item) part.items.push(item[1].trim()); else if (/^\s/.test(line) && part.items.length) part.items[part.items.length - 1] += ' ' + line.trim(); else part.items.push(line.trim());
    }
  }
  return out.filter(x => x.parts.some(p => p.items.length));
}

/** 1 when a is newer than b, -1 when older, 0 when the same: "0.10.1" is newer than "0.9.3". */
function versionOrder(a, b) {
  const x = String(a).split('.').map(n => parseInt(n, 10) || 0), y = String(b).split('.').map(n => parseInt(n, 10) || 0);
  for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0) ? 1 : -1;
  return 0;
}

/** Splits the versions up to `to` into those that are new to this user and the earlier ones.
    `from` is the version used before; versions before 0.8.0 did not note it, then `lastDay` (the last day PlugShelf saved something) tells. */
function newSince(list, from, to, lastDay) {
  const upTo = list.filter(v => versionOrder(v.version, to) <= 0);
  const isNew = v => (from ? versionOrder(v.version, from) > 0 : versionOrder(v.version, to) === 0 || (!!lastDay && /^\d{4}-\d\d-\d\d$/.test(v.date) && v.date > lastDay));
  return { fresh: upTo.filter(isNew), older: upTo.filter(v => !isNew(v)) };
}

/** The little Markdown the change list uses, as safe HTML. */
const newsText = s => esc(s)
  .replace(/`([^`]+)`/g, '<span class="code">$1</span>')
  .replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>')
  .replace(/\*([^*]+)\*/g, '<i>$1</i>')
  .replace(/\[([^\]]+)\]\((https:\/\/[^)\s]+)\)/g, '<a href="$2">$1</a>');

const newsDay = d => { const t = /^\d{4}-\d\d-\d\d$/.test(d) ? new Date(d + 'T12:00:00') : null; return t && !isNaN(t) ? t.toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }) : d; };
const newsParts = v => v.parts.map(p => `${p.title ? `<h5>${newsText(p.title)}</h5>` : ''}<ul>${p.items.map(i => `<li>${newsText(i)}</li>`).join('')}</ul>`).join('');
/** The parts of the app in a fixed order, so that each has the same place in every list. */
const NEWS_AREAS = ['Chains', 'Library', 'Kontakt', 'Health', 'Setup', 'Freq Charts', 'Analysis', 'iPad & iPhone', 'Design', 'Stability'];
/** Several versions in one list, sorted by the part of the app that changed: [{ title, items: [{ text, version }] }] */
function newsByArea(list) {
  const m = new Map();
  for (const v of list) for (const p of v.parts) {
    const t = p.title || 'More';
    if (!m.has(t)) m.set(t, []);
    m.get(t).push(...p.items.map(text => ({ text, version: v.version })));
  }
  const at = t => { const i = NEWS_AREAS.indexOf(t); return i < 0 ? NEWS_AREAS.length : i; };
  return [...m].map(([title, items]) => ({ title, items })).filter(a => a.items.length).sort((a, b) => at(a.title) - at(b.title));
}
/** One box per part of the app. With several versions each point says which one brought it. */
const newsAreas = list => newsByArea(list).map(a => `<section class="area"><h4>${newsText(a.title)}<small>${a.items.length}</small></h4>
  <ul>${a.items.map(i => `<li>${newsText(i.text)}${list.length > 1 ? ` <span class="from">${esc(i.version)}</span>` : ''}</li>`).join('')}</ul></section>`).join('');
const newsVersion = v => `<section><h4><span class="ver">${esc(v.version)}</span><small>${esc(newsDay(v.date))}</small></h4>${newsParts(v)}</section>`;

/** The window itself. Resolves when it is closed. */
function newsDlg({ title, intro, fresh, older, install, all }) {
  return new Promise(res => {
    const m = $('#modal');
    m.innerHTML = `<div class="dlg news" role="dialog" aria-label="${esc(title)}"><h3>${esc(title)}</h3><p>${esc(intro)}</p>
      <div class="newslist" tabindex="0">${newsAreas(fresh)}
        ${older.length ? `<details${all ? ' open' : ''}><summary>Earlier versions <span>${older.length}</span></summary>${older.map(newsVersion).join('')}</details>` : ''}</div>
      <div class="btns">${install ? '<button class="btn" data-no>Later</button><button class="btn pri" data-yes>Install &amp; restart</button>' : '<button class="btn pri" data-no>Got it</button>'}</div></div>`;
    m.hidden = false;
    const done = v => { document.removeEventListener('keydown', key, true); m.onclick = null; m.hidden = true; m.innerHTML = ''; res(v); };
    const key = e => { if (e.key === 'Escape') { e.stopPropagation(); done(false); } };
    document.addEventListener('keydown', key, true);
    m.onclick = e => { if (e.target === m) done(false); };
    $('[data-no]', m).onclick = () => done(false);
    if (install) $('[data-yes]', m).onclick = () => done(true);
    $('.btn.pri', m).focus();
  });
}

const newsCount = l => (l.length === 1 ? 'one version' : `${l.length} versions`);

/** Once after an update: everything since the version used before. A new user sees nothing. */
async function newsAfterUpdate() {
  let c;
  try { c = await api.get('/api/changes'); } catch { return; }
  const cur = c.current, seen = settings().seenVersion;
  if (!/^\d/.test(cur || '') || seen === cur) return;
  // where the user came from stays known, so that “What’s new” in Setup can show the same again
  const remember = from => { settings().seenVersion = cur; if (from) settings().cameFrom = from; saveUser(); };
  const newUser = !seen && !c.lastDay && !Object.keys(S.user.usage).length && !S.user.favs.length;
  if (newUser || (seen && versionOrder(cur, seen) < 0)) return remember();
  const { fresh, older } = newSince(readChanges(c.text), seen, cur, c.lastDay);
  if (!fresh.length) return remember();
  if (!$('#modal').hidden) return;      // another window is open: next time
  await newsDlg({
    title: `What’s new in PlugShelf ${cur}`, fresh, older,
    intro: seen ? `You came from ${seen}. ${fresh.length > 1 ? `Everything new since then, in ${newsCount(fresh)}:` : 'This is new since then:'}` : fresh.length > 1 ? `This has changed lately, in ${newsCount(fresh)}:` : 'PlugShelf was updated. This is new:',
  });
  remember(seen || older[0]?.version);
}

/** Any time from Setup: everything since the version before the last update, and below it every version before, opened. */
async function newsShow() {
  let c;
  try { c = await api.get('/api/changes'); } catch { return toast('PlugShelf is not responding', 'err'); }
  const list = readChanges(c.text);
  if (!list.length) return toast('No list of changes in this copy of PlugShelf.', 'err');
  const from = settings().cameFrom, known = !!from && versionOrder(c.current, from) > 0, { fresh, older } = newSince(list, known ? from : '', c.current, '');
  if (!fresh.length) fresh.push(older.shift());
  return newsDlg({ title: `What’s new in PlugShelf ${fresh[0].version}`, fresh, older, all: true,
    intro: known ? `You came from ${from}. ${fresh.length > 1 ? `Everything new since then, in ${newsCount(fresh)}:` : 'This is new since then:'}` : 'What this version brought, and below it every version before.' });
}

/** Before an update: what the new version brings, counted from the installed one. */
async function newsBefore() {
  const u = S.update;
  if (!u?.latest) return;
  let c = null;
  try { c = await api.get('/api/changes?new=1'); } catch { /* shown below */ }
  const { fresh } = newSince(readChanges(c?.text), u.current, u.latest);
  if (!fresh.length) { if (u.page) location.href = u.page; return; }      // no list to be had: the release page in the browser
  const go = await newsDlg({ title: `What’s new in PlugShelf ${u.latest}`, intro: `You have ${u.current}. ${fresh.length > 1 ? `The update brings ${newsCount(fresh)}:` : 'The update brings:'}`, fresh, older: [], install: true });
  if (go) installUpdate();
}
