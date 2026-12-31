'use strict';
/* PlugShelf – the view inside Live: the same page, narrow, in a panel that lies over Live's browser (Dock.swift).
   One button changes between it and the normal window. Library and Chains are there; everything else opens the window. */

const DOCK_VIEWS = ['lib', 'chains', 'analysis'];
const ICON_DOCK = '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M5.5 7.5h4v9h-4z" fill="currentColor"/>', ICON_WINDOW = '<path d="M14 4h6v6M20 4l-8 8M18 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4"/>';
let dockState = null, dockBack = '';
const dockOn = () => docked();
const dockKeyOn = () => settings().dockKey !== false;

async function dockSend(body) {
  try { dockState = body ? await api.post('/api/dock', body) : await api.get('/api/dock'); } catch { dockState = null; }
  if (S.view === 'setup') renderSetup();
  return dockState;
}
/** The user's choice for now; Setup says how PlugShelf opens. In Live: the panel comes as soon as Live is in front. */
async function setDock(on) {
  if (!window.__plugshelfApp) return;
  const r = await dockSend({ on, front: true });
  if (on && r?.ok && !r.live) toast('Ableton Live is not open. PlugShelf moves over its browser as soon as Live is in front.', '');
  if (on && !r?.ok) toast('PlugShelf could not change the view.', 'err');
}
/** The app has moved the page into the panel, or back into the window. */
function dockChanged(on) {
  songQuiet(); plugTipHide();
  document.body.classList.toggle('docked', on);
  // the keyboard stays with Live until the user clicks into a field
  if (on) document.activeElement?.blur();
  const open = CL.open;
  CL.open = null; CL.drawn = null;      // the rows look different here and there, and a chain unfolded in the list belongs to the narrow view only
  if (on && !DOCK_VIEWS.includes(S.view)) { dockBack = S.view; show('lib'); }
  else if (S.lib) { const v = !on && dockBack && S.view === 'lib' ? dockBack : S.view; if (!on) dockBack = ''; show(v); }
  // the chain unfolded there is the one shown here
  if (!on && open && S.view === 'chains') { const i = CL.rows.findIndex(r => r.key === open); if (i >= 0) selectChain(i); }
  S.bigKey = null; S.bigPos = null;
  if (on && S.drawer) { S.drawer = null; renderDrawer(); }
  applySide();
  $(on ? '#v-lib' : '.bar1').append($('#zoom').parentNode); zoomApply();
  dockButton();
  if (!on) return dockAskBar();
  dockSend().then(dockAskBar);
}
function dockButton() {
  const b = $('#dockBtn'), on = docked();
  b.hidden = !window.__plugshelfApp;
  b.innerHTML = svg(on ? ICON_WINDOW : ICON_DOCK) + `<span>${on ? 'Window' : 'In Live'}</span>`;
  b.title = (on ? 'Back to the normal window' : 'Show PlugShelf over Live’s browser') + (dockKeyOn() && dockState?.key ? ` (${dockState.label})` : '');
}

/** There is no title line over Live's browser: the empty search field says what is shown. */
const dockCount = () => S.list.length + liveCollItems().length;
const dockHint = () => S.f.coll || S.f.cat || S.f.maker || S.f.kind !== 'all' ? `Search in ${$('#title').textContent.replace(/^All plugins · /, '')} (${dockCount()})` : `Search ${S.list.length} plugins`;
const _renderLibDock = renderLib;
renderLib = function (...a) { const r = _renderLibDock(...a); if (docked() && S.view === 'lib') $('#q').placeholder = dockHint(); return r; };

// what needs room opens the window
const _showDock = show;
show = function (v) {
  if (docked() && !DOCK_VIEWS.includes(v)) { dockBack = v; dockSend({ window: true }); return; }
  if (S.view === 'analysis' && v !== 'analysis') songQuiet();
  _showDock(v);
  document.body.classList.toggle('nolib', v !== 'lib');      // the sidebar and the sorting belong to the library
};

/** Without the permission the panel cannot see how wide the browser is: said where it shows, until it is given or waved away. */
let askTimer = 0;
// macOS can forget the permission with an update, so a "no" counts for one version
const askedFor = () => settings().seenVersion || true;
function dockAskBar() {
  const need = docked() && dockState?.ok && !dockState.trusted && settings().dockAskOff !== askedFor();
  $('#dockAskBar').hidden = !need;
  clearTimeout(askTimer);
  if (need) askTimer = setTimeout(async () => { await dockSend(); dockAskBar(); }, 2000);
}

/** Setup: which view, the permission that makes it follow exactly, and the shortcut. */
function dockBox() {
  if (!window.__plugshelfApp) return '';
  const r = dockState || {}, on = !!r.on, key = dockKeyOn();
  return `<div class="box stripbox" id="dockBox">
      <h2>View</h2>
      <div class="ssel" role="group" aria-label="View">${[[0, 'Normal window'], [1, 'Over Live’s browser']].map(([v, l]) => `<button data-dock="${v}" class="${!!v === on ? 'on' : ''}" aria-pressed="${!!v === on}">${l}</button>`).join('')}</div>
      <div class="sbtext"><p>Over Live’s browser, PlugShelf lies on Live’s window like a part of it, as long as that browser is open.</p>${r.ok && !r.trusted ? '<p class="sbbad">For the exact place, macOS has to allow PlugShelf to see Live’s window. Until then, drag its edges once to fit.</p>' : ''}</div>
      <div class="sbdo">${r.ok && !r.trusted ? '<button class="btn sm" id="dockAsk">Allow…</button>' : ''}<label class="check"><input type="checkbox" id="dockOpen" ${opensInLive() ? 'checked' : ''}> Open over Live’s browser</label><label class="check"><input type="checkbox" id="dockKey" ${key ? 'checked' : ''}> Shortcut ${esc(r.label || '⌃⌥B')}</label>${key && r.ok && !r.key ? '<span class="tag warn">taken by another app</span>' : ''}</div>
    </div>`;
}
const opensInLive = () => settings().dockOpen !== false;
/** Called once at the start: the shortcut, and the view. */
async function startDock() {
  if (!window.__plugshelfApp) return;
  const r = await dockSend({ key: dockKeyOn(), ...(opensInLive() ? { on: true, open: true } : {}) });
  // a page that was loaded anew while it lies over the browser
  if (r?.docked) dockChanged(true); else dockButton();
}
(function () {
  $('#dockBtn').onclick = () => setDock(!docked());
  $('#dockAskGo').onclick = () => dockSend({ ask: true });
  $('#dockAskNo').onclick = () => { settings().dockAskOff = askedFor(); saveUser(); dockAskBar(); };
  $('#dockSide').onclick = () => $('#sideToggle').click();
  $('#dockMore').onclick = e => {
    const b = e.currentTarget.getBoundingClientRect();
    menu(b.left, b.bottom + 4, [...SORTS.map(([k, l]) => ({ label: `Sort by ${l.toLowerCase()}`, hint: S.f.sort === k ? '✓' : '', fn: () => { S.f.sort = settings().sort = k; saveUser(); renderLib(); $('#main').scrollTop = 0; } })), '-', { label: 'Pictures on the tiles', hint: picsOn() ? '✓' : '', fn: () => $('#picsToggle').click() }]);
  };
  $('#asideBtn').onclick = () => dockSend({ aside: true });
  $('#setup').addEventListener('click', e => {
    const d = e.target.dataset?.dock;
    if (d !== undefined) return setDock(d === '1');
    if (e.target.id === 'dockAsk') dockSend({ ask: true });
  });
  $('#setup').addEventListener('change', async e => {
    if (e.target.id === 'dockOpen') { settings().dockOpen = e.target.checked; saveUser(); }
    if (e.target.id !== 'dockKey') return;
    settings().dockKey = e.target.checked; saveUser();
    await dockSend({ key: e.target.checked }); dockButton();
  });
  // the permission is given in System Settings: look again when the user comes back
  addEventListener('focus', () => { if (S.view === 'setup' && dockState && !dockState.trusted) dockSend(); });
  // over the browser the categories lie on top of the tiles when there is little room
  $('#side').addEventListener('click', e => { if (docked() && innerWidth < 460 && e.target.closest('[data-coll], [data-cat], [data-maker]')) { settings().dockSide = false; applySide(); } });
  addEventListener('resize', () => { if (docked()) applySide(); });
  $('#chains').addEventListener('change', e => { if (e.target.id === 'clSource') { CL.src = e.target.value; $('#clRows').scrollTop = 0; renderChainList(); } });
})();

/* ---------- what a plugin does: a small window at the three dots ---------- */

const PTIP = { btn: null, show: 0, hide: 0 };
function plugTipHide() { clearTimeout(PTIP.show); clearTimeout(PTIP.hide); PTIP.btn = null; $('#plugTip')?.remove(); }
function plugTipShow(b) {
  const f = S.famBy.get(b.closest('.card')?.dataset.k);
  if (!f || !b.isConnected || !docked() || !$('#menu').hidden || !$('#modal').hidden) return;
  $('#plugTip')?.remove();
  const t = document.createElement('div'), note = S.user.notes[f.key];
  t.id = 'plugTip';
  t.setAttribute('role', 'tooltip');
  t.innerHTML = (note ? `<p class="pnote">${esc(note)}</p>` : '') + infoText(f);
  document.body.append(t);
  // where there is more room, below or above the dots; long texts scroll
  const r = b.getBoundingClientRect(), under = innerHeight - r.bottom - 12, over = r.top - 12, down = t.offsetHeight <= under || under >= over;
  t.style.maxHeight = Math.min(340, down ? under : over) + 'px';
  t.style.left = Math.max(8, Math.min(r.right - t.offsetWidth, innerWidth - t.offsetWidth - 8)) + 'px';
  t.style.top = (down ? r.bottom + 4 : r.top - 4 - t.offsetHeight) + 'px';
}
document.addEventListener('mouseover', e => {
  if (!docked()) return;
  const b = e.target.closest?.('.card [data-act=menu]');
  if (b && b === PTIP.btn || e.target.closest?.('#plugTip')) return clearTimeout(PTIP.hide);      // the mouse may go into the text
  clearTimeout(PTIP.show); clearTimeout(PTIP.hide);
  if (b) {
    if (b.title) { b.setAttribute('aria-label', b.title); b.removeAttribute('title'); }      // or macOS adds its own label
    PTIP.btn = b;
    PTIP.show = setTimeout(plugTipShow, 250, b);
  } else if (PTIP.btn) PTIP.hide = setTimeout(plugTipHide, 250);
});
document.documentElement.addEventListener('mouseleave', plugTipHide);
document.addEventListener('mousedown', e => { if (!e.target.closest?.('#plugTip')) plugTipHide(); }, true);
document.addEventListener('scroll', e => { if (e.target.id !== 'plugTip') plugTipHide(); }, true);
document.addEventListener('keydown', plugTipHide, true);
