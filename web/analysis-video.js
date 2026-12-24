'use strict';
/* PlugShelf – the Analysis tab: a YouTube video as the source. It plays in YouTube's own player; PlugShelf measures what is played, nothing
   is downloaded. The player is spoken to with messages, so that no script of another site runs in this page. Nothing contacts YouTube
   before a link was entered and Start pressed. */

const YT = { link: '', id: null, stage: null, title: '', msg: '', err: null, t: 0, st: -1, blocked: false };
const YT_FROM = 'https://www.youtube-nocookie.com';

/** The video's number out of any kind of YouTube link. */
function ytId(link) {
  const s = link.trim();
  if (/^[\w-]{11}$/.test(s)) return s;
  let u; try { u = new URL(/^https?:/i.test(s) ? s : 'https://' + s); } catch { return null; }
  const h = u.hostname.replace(/^(www|m|music)\./, ''), id = h === 'youtu.be' ? u.pathname.split('/')[1] : /^youtube(-nocookie)?\.com$/.test(h) ? u.searchParams.get('v') || u.pathname.match(/^\/(?:shorts|embed|live|v)\/([\w-]+)/)?.[1] : null;
  return id && /^[\w-]{11}$/.test(id) ? id : null;
}
const ytSay = (func, ...args) => $('#ytFrame')?.contentWindow?.postMessage(JSON.stringify({ event: 'command', func, args, id: 1, channel: 'widget' }), YT_FROM);
/** One after the other, so that a short stop and the going on cannot overtake each other. */
const ytHold = (on, start = false) => (YT.line = (YT.line || Promise.resolve()).then(() => api.post('/api/listen/hold', { on, start })).catch(() => {}));

/** Without sound: macOS keeps it from the speakers, the measurement hears all of it. */
const ytMuted = () => !!settings().ytMute;
/** The line with the link, and the player once it is needed. Kept apart from the rest, which is drawn again and again. */
function ytBox() {
  const el = $('#sgWeb'), on = SONG.src === 'yt';
  if (!el) return;
  el.hidden = !on;
  if (!on) { if (YT.id) ytEnd(); el.innerHTML = ''; return; }
  if (!$('#ytLink')) el.innerHTML = `<div class="ytl"><input class="field" id="ytLink" type="url" placeholder="Paste a YouTube link" aria-label="YouTube link" value="${esc(YT.link)}" spellcheck="false" autocomplete="off"></div><label class="ytm"><input type="checkbox" id="ytMute" ${ytMuted() ? 'checked' : ''}> Mute the video while measuring</label><div id="ytPlay" hidden></div><p class="hint" id="ytHint"></p>`;
  $('#ytMute').disabled = !!YT.id || songRun();
  ytHint();
}
function ytHint() {
  const el = $('#ytHint'); if (!el) return;
  el.classList.toggle('bad', !!YT.err);
  el.innerHTML = YT.err ? `${esc(YT.err)}${YT.blocked ? ' <button class="linkbtn" id="ytOut">Open it in the browser and listen to this Mac</button>' : ''}` : esc(YT.msg || `The video plays here from start to end and is measured ${ytMuted() ? 'without a sound from the speakers' : 'as you hear it'}; it is loaded from YouTube, nothing is saved. The balance is reliable. YouTube turns loud songs down, so the original can be louder than the number shown, and advertising in the middle would be measured too.`);
}
function ytFail(why, blocked = false) { ytEnd(); if (songRun()) api.post('/api/listen/stop', {}).catch(() => {}); Object.assign(YT, { err: why, blocked }); ytHint(); }
function ytEnd() { clearInterval(YT.timer); clearTimeout(YT.late); const p = $('#ytPlay'); if (p) { p.hidden = true; p.innerHTML = ''; } Object.assign(YT, { id: null, stage: null, msg: '' }); songTools(); }

function ytStart() {
  YT.link = $('#ytLink').value;
  const id = ytId(YT.link);
  if (!id) { YT.err = 'This is not a link to a YouTube video.'; YT.blocked = false; ytHint(); return $('#ytLink').focus(); }
  if (SONG.sources && !SONG.sources.live.able) { YT.err = 'Listening to a video needs macOS 14.2 or later.'; YT.blocked = false; return ytHint(); }
  ytEnd();
  Object.assign(YT, { id, stage: 'load', title: '', err: null, blocked: false, t: 0, st: -1, msg: 'Loading the video …' });
  const p = $('#ytPlay');
  p.hidden = false;
  p.innerHTML = `<iframe id="ytFrame" title="YouTube video" src="${YT_FROM}/embed/${id}?enablejsapi=1&autoplay=1&rel=0&playsinline=1&origin=${encodeURIComponent(location.origin)}" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin"></iframe>`;
  // WebKit only starts a frame that can be seen
  p.scrollIntoView({ block: 'nearest' });
  // the player answers as soon as somebody says hello
  YT.timer = setInterval(() => $('#ytFrame')?.contentWindow?.postMessage(JSON.stringify({ event: 'listening', id: 1, channel: 'widget' }), YT_FROM), 300);
  YT.late = setTimeout(() => YT.stage === 'load' && ytFail('YouTube does not answer. Is this Mac online?'), 20000);
  songTools(); ytHint();
}
window.addEventListener('message', e => {
  if (e.origin !== YT_FROM || !YT.id || e.source !== $('#ytFrame')?.contentWindow) return;
  let m; try { m = JSON.parse(e.data); } catch { return; }
  if (m.event === 'onError') { const c = +m.info; return ytFail(c === 100 ? 'This video does not exist any more, or it is private.' : c === 101 || c === 150 ? 'The owner of this video does not allow it to play outside of YouTube.' : 'YouTube cannot play this video here.', c !== 100); }
  if (m.event === 'onReady' || m.event === 'initialDelivery') {
    clearInterval(YT.timer);
    if (YT.stage === 'load') { YT.stage = 'play'; YT.msg = 'Waiting for the video. If it does not start by itself, press play in it.'; ytSay('addEventListener', 'onStateChange'); ytSay('addEventListener', 'onError'); ytSay('unMute'); ytSay('setVolume', ytMuted() ? 1 : 100); ytSay('playVideo'); ytHint(); }      // muted: next to nothing is heard until macOS takes over
  }
  const i = m.info;
  if (m.event === 'onStateChange') ytState(+i);
  else if (i && typeof i === 'object') {
    if (i.videoData?.title) YT.title = String(i.videoData.title).slice(0, 120);
    if (typeof i.currentTime === 'number') YT.t = i.currentTime;
    if (typeof i.playerState === 'number') ytState(i.playerState);
  }
  // advertising before the video is over once the video itself moves on
  if (YT.stage === 'play' && YT.st === 1 && YT.t > .3) ytListen();
});
function ytState(s) {
  if (s === YT.st) return;
  YT.st = s;
  if (YT.stage !== 'on') return;
  if (s === 0) { YT.stage = 'end'; setTimeout(() => { api.post('/api/listen/stop', {}).catch(() => {}); ytEnd(); }, 500); }
  else if (s === 1 || s === 2 || s === 3) ytHold(s !== 1);
}
async function ytListen() {
  YT.stage = 'check'; YT.msg = 'Checking the sound …'; ytHint();
  await songStart(null, { kind: 'web', name: YT.title, mute: ytMuted() });
}
/** Called with every new state of the measurement: once sound arrives, the video goes back to its beginning and is measured. */
function ytFollow(r) {
  if (!YT.id) return;
  if (r.state === 'error') return ytFail(r.msg);
  if (YT.stage === 'on' && !['waiting', 'running'].includes(r.state)) return ytEnd();
  if (YT.stage === 'check' && r.kind === 'web') {
    if (!r.sound) { if (r.msg && YT.msg !== r.msg) { YT.msg = r.msg; ytHint(); } return; }
    YT.stage = 'back'; ytSay('pauseVideo');
    setTimeout(async () => { if (YT.stage !== 'back') return; await ytHold(false, true); YT.stage = 'on'; YT.msg = ''; ytSay('setVolume', 100); ytSay('seekTo', 0, true); ytSay('playVideo'); ytHint(); }, 700);
  }
}
/** For videos that only play on YouTube itself. */
function ytOutside() {
  const id = ytId(YT.link); if (!id) return;
  window.open(`https://www.youtube.com/watch?v=${id}`, '_blank', 'noopener');
  YT.err = null; songPick('ref', 'mac'); songStart();
}
