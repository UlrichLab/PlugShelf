'use strict';
/* PlugShelf – the Live Analyzer in the Analysis tab. The app draws it itself on the graphics chip (AnalyzerWindow.swift) and lays it over
   the page: here is only the switch between Song Analysis and Live Analyzer, the place for it, and the curves it can compare with. */

let azState = null;
const azOn = () => !!window.__plugshelfApp && azState?.able !== false && settings().analysisView !== 'song';
/** The app tells when it listens, or when the window was opened or closed. */
function analyzerChanged(s) { azState = { ...azState, ...s }; azDraw(); }
async function azCall(body) { try { const r = body ? await api.post('/api/analyzer', body) : await api.get('/api/analyzer'); if (r?.ok) analyzerChanged(r); } catch { toast('PlugShelf is not responding', 'err'); } }

/** Another program wants to show something in the Live Analyzer. */
function showAnalyzer() { settings().analysisView = 'live'; show('analysis'); }

/** Every style and every saved reference of a whole song, as 60 levels from 20 Hz to 20 kHz; level is pink noise. */
function azReferences() {
  const l = f => Array.from({ length: 60 }, (_, b) => +f(20 * 2 ** ((b + .5) / 6)).toFixed(2));
  return [...AN_GENRES.map(([id, name]) => ({ name, own: false, db: l(songTarget('mix', id, true)) })), ...refFor('mix').map(r => ({ name: r.name, own: true, db: l(refCurve(r)) }))];
}
function azSend() {
  if (!window.__plugshelfApp) return;
  const references = azReferences(), s = JSON.stringify(references);
  if (azSend.last !== s) { azSend.last = s; azCall({ references }); }
}
function azDraw() {
  if (S.view !== 'analysis') return;
  const s = azState || {}, on = azOn(), bar = $('#azTabs');
  bar.hidden = !window.__plugshelfApp || s.able === false;
  const tab = (id, sel, icon, name, info, live, tip) => `<button role="tab" data-az="${id}" class="${sel ? 'on' : ''}" aria-selected="${sel}" title="${esc(tip)}"><svg viewBox="0 0 24 24" aria-hidden="true">${icon}</svg><b>${name}</b><small class="${live ? 'live' : ''}">${info}</small></button>`;
  const html = tab('live', on, '<path d="M2 18c2 0 2.5-11 4.5-11S9 15 11 15s2-6 4-6 2 5 3.5 5 1.5-2 3.5-2"/>', 'Live Analyzer', s.always && !on ? '● Listening' : 'Master and tracks, live', s.always && !on, 'Every frequency of Live’s master and of single tracks in real time')
    + tab('song', !on, '<path d="M4 20V10M9 20V4M14 20v-8M19 20V7"/>', 'Song Analysis', 'What stands out and what helps', false, 'Listens to a whole song once and says what stands out');
  if (bar.dataset.h !== html) { bar.dataset.h = html; bar.innerHTML = html; }
  $('#analysis').hidden = on; $('#azPlace').hidden = !on;
  $('#azPlace').innerHTML = on && s.open ? '<p>The analyzer is in its own window.</p><button class="btn" data-azback>Bring it back here</button>' : '';
  azFit();
}
/** Tells the app where the analyzer belongs. Whatever opens over it, a window of the page or a message, stays in front. */
function azFit() {
  const el = $('#azPlace'); let r = null;
  if (S.view === 'analysis' && azOn() && !el.hidden) {
    const b = el.getBoundingClientRect(), t = $('#toasts'), low = t.children.length ? Math.min(b.bottom, t.getBoundingClientRect().top - 8) : b.bottom;
    const over = [...$$('#modal, #menu, #pop')].some(x => { if (x.hidden) return false; const m = x.getBoundingClientRect(); return m.width && m.right > b.left && m.left < b.right && m.bottom > b.top && m.top < b.bottom; });
    if (!over && b.width > 40 && low - b.top > 40) r = [b.left, b.top, b.width, low - b.top].map(Math.round);
  }
  const s = JSON.stringify(r);
  if (azFit.last !== s) { azFit.last = s; azCall({ place: r }); }
}
$('#v-analysis').addEventListener('click', e => {
  const t = e.target.closest('[data-az],[data-azback]'); if (!t) return;
  if ('azback' in t.dataset) return azCall({ open: false });
  settings().analysisView = t.dataset.az; saveUser(); renderAnalysis();
});
if (window.__plugshelfApp) {
  let next = 0; const fit = () => { cancelAnimationFrame(next); next = requestAnimationFrame(azFit); };
  new ResizeObserver(fit).observe($('#azPlace')); addEventListener('resize', fit);
  new MutationObserver(fit).observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ['hidden', 'class'] });
}
