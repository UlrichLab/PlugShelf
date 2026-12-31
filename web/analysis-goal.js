'use strict';
/* PlugShelf – where a song is going, and the rack that brings it there. The numbers of a service are its own when `own` is set;
   the others are what most people measure or use, and the page says so. */

const GOALS = [
  { id: 'spotify', name: 'Spotify & streaming', lufs: -14, tp: -1, own: true, how: 'Plays everything at −14 LUFS: louder songs are turned down, quieter ones up as far as 1 dB of headroom stays. Asks for true peaks below −1 dBTP, and below −2 when the master is louder than −14.',
    file: ['FLAC (preferred) or WAV, stereo', '24 bit – do not make a 16-bit copy', 'The rate of your project, 44.1 kHz or higher'], src: [['Loudness', 'https://support.spotify.com/us/artists/article/loudness-normalization/'], ['File formats', 'https://support.spotify.com/us/artists/article/audio-file-formats/']] },
  { id: 'apple', name: 'Apple Music', lufs: -16, tp: -1, own: false, how: 'Sound Check evens out the volume; Apple gives no number, measurements say about −16 LUFS. Apple asks for at least 1 dB of headroom, because the conversion to AAC raises the peaks.',
    file: ['WAV, stereo', '24 bit', 'The highest rate the song was really made in – never converted up'], src: [['Apple Digital Masters', 'https://www.apple.com/itunes/docs/apple-digital-masters.pdf']] },
  { id: 'youtube', name: 'YouTube', lufs: -14, tp: -1, own: false, how: 'Turns louder videos down to about −14 LUFS and leaves quieter ones as they are. The number is measured, YouTube does not publish it.',
    file: ['For your video editor: WAV, 24 bit, 48 kHz, stereo', 'In the finished video: AAC-LC, 48 kHz, 384 kbps', 'Upload with uncompressed or FLAC sound where your editor offers it'], src: [['Upload settings', 'https://support.google.com/youtube/answer/1722171?hl=en'], ['Music videos', 'https://support.google.com/youtube/answer/6039860'], ['Measured loudness', 'https://productionadvice.co.uk/stats-for-nerds/']] },
  { id: 'insta', name: 'Instagram & TikTok', lufs: -14, tp: -1, own: false, phone: true, how: 'Neither publishes a loudness target. −14 LUFS and −1 dBTP is what most people use, so a video is neither turned down nor quieter than the next. Most listen on a phone.',
    file: ['For your video editor: WAV, 24 bit, 48 kHz, stereo', 'In the finished video: AAC, 48 kHz, stereo, the highest rate your editor offers', 'Bounce only the part you need, with a short fade at both ends'], src: [['How Meta handles loudness', 'https://engineering.fb.com/2023/04/11/video-engineering/high-quality-audio-xhe-aac-codec-meta/']] },
  { id: 'soundcloud', name: 'SoundCloud', lufs: -14, tp: -1, own: true, how: 'Evens out the volume while playing and recommends about −14 LUFS and at most −1 dBTP, because it converts to lossy formats.',
    file: ['WAV or FLAC, stereo', '24 bit', 'The rate of your project'], src: [['Loudness', 'https://help.soundcloud.com/hc/en-us/articles/360053660014-Will-SoundCloud-play-my-track-at-the-level-it-s-mastered']] },
  { id: 'tv', name: 'TV & radio (EBU R 128)', lufs: -23, tp: -1, own: true, exact: true, how: 'Broadcasters in Europe measure the whole programme: −23 LUFS, and never more than −1 dBTP.',
    file: ['WAV, 24 bit, 48 kHz, stereo', 'Ask the station: some want other channels or a leader'], src: [['EBU R 128', 'https://tech.ebu.ch/publications/r128']] },
  { id: 'club', name: 'Club & DJ', lufs: null, tp: -1, own: false, how: 'Nobody evens out the volume here, the DJ does. Compare with a record that works in your set, and keep the low end in the middle.',
    file: ['WAV or AIFF, 24 bit, stereo', '44.1 kHz plays on every player', 'No MP3 below 320 kbps'], src: [] },
  { id: 'mix', name: 'Mix for a mastering engineer', lufs: null, tp: -3, own: false, raw: true, how: 'Loudness does not matter yet. Leave room above the peaks and take the limiter off the main track.',
    file: ['WAV, 32-bit float or 24 bit, stereo', 'The rate of your project, no conversion', 'No limiter, no Normalize, no dither'], src: [] },
];
const goalSet = () => GOALS.find(g => g.id === settings().songGoal) || GOALS[0];
/** A reference is finished: it has nowhere to go and nothing to reach. */
const GOAL_NONE = { id: 'none', name: '', lufs: null, tp: Infinity };
const songGoal = () => (songIsRef() ? GOAL_NONE : goalSet());
/** The ceiling for this song: Spotify wants more room when a master is louder than its level. */
const goalPeak = (d = SONG.d) => { const g = songGoal(); return g.id === 'spotify' && d?.integrated > g.lufs + .5 ? -2 : g.tp; };

/** How much gain into the limiter: up to the ceiling for free, and from there the limiter takes no more than 2 dB off the peaks. */
const limitGain = (d, tp, want) => Math.round(Math.max(0, Math.min(want, tp - d.truePeak + 2)) * 10) / 10;
function goalPush(d, tp, want) {
  const up = limitGain(d, tp, want), rest = want - up;
  if (up < .5) return `No more gain: the peaks already reach ${songNum(d.truePeak)} dBTP. Tame the loudest peaks in the mix first, then measure again.`;
  return `${up.toFixed(1)} dB more gain into the limiter, ceiling ${songNum(tp)} dB.${rest >= .5 ? ` The other ${rest.toFixed(1)} dB would cost punch: tame the loudest peaks in the mix first, then measure again.` : ''}`;
}

/** What the goal says about level, as findings. */
function goalFindings(d) {
  const g = songGoal(), tp = goalPeak(d), out = [], off = g.lufs === null ? null : d.integrated - g.lufs, n = v => Math.abs(v).toFixed(1);
  if (d.truePeak > tp + .05) out.push({ kind: 'peak', size: 5 + d.truePeak - tp, title: d.truePeak > 0 ? 'True peak over zero' : `True peak too high for ${g.name}`, why: `${songNum(d.truePeak)} dBTP, the limit is ${songNum(tp)}${d.clips ? `, and in ${d.clips} place${d.clips > 1 ? 's' : ''} the signal is cut off flat` : ''}. The conversion to MP3 or AAC adds distortion from there.`,
    move: g.raw ? `Turn the main track down by ${n(d.truePeak - tp)} dB – no limiter.` : `Limiter at the end with True Peak on, ceiling ${songNum(tp)} dB.`, tip: '', fix: g.raw ? [] : [['limiter', 'Pro-L']], stock: g.raw ? 'Utility' : null, words: g.raw ? null : /limit|loud|ceiling|true peak/i });
  if (off !== null && d.integrated > -60) {
    if (g.exact && Math.abs(off) > .5) out.push({ kind: 'level', size: 4.5, title: off > 0 ? 'Too loud for broadcast' : 'Too quiet for broadcast', why: `${songNum(d.integrated)} LUFS, ${g.lufs.toFixed(0).replace('-', '−')} is asked for.`, move: `Turn the whole song ${off > 0 ? 'down' : 'up'} by ${n(off)} dB.`, tip: '', stock: 'Utility', fix: [], words: null });
    else if (!g.exact && off < -1.5) out.push({ kind: 'level', size: 3, title: `Quieter than ${g.name}`, why: `${songNum(d.integrated)} LUFS, ${n(off)} dB below. ${g.id === 'spotify' ? `It can only be raised by ${n(Math.max(0, Math.min(-off, -1 - d.truePeak)))} dB before its peaks reach the limit.` : g.id === 'youtube' || g.phone ? 'Nobody raises it, so it sounds quieter than what comes before and after.' : ''}`, move: goalPush(d, tp, -off), tip: 'Listen at the same volume: if it gets smaller instead of bigger, stop earlier.', fix: [['limiter', 'Pro-L']], words: /limit|loud/i });
    else if (!g.exact && off > 4) out.push({ kind: 'level', size: 2.6, title: 'Loudness that nobody hears', why: `${songNum(d.integrated)} LUFS is turned down by ${n(off)} dB${g.own ? '' : ' or so'}. What stays is the squashed sound, not the volume.`, move: 'Give the limiter 2–3 dB less and compare at the same volume.', tip: 'A dense sound can be a matter of taste – then leave it.', fix: [['limiter', 'Pro-L']], words: /limit|dynamic|punch/i });
  }
  return out;
}
/** Small speakers play next to nothing below 150 Hz: is there enough of the bass above it? */
function goalPhone(d, c) {
  if (!songGoal().phone) return [];
  const m = (a, b) => { let s = 0, n = 0; for (let f = a; f < b; f *= 1.06) { s += 10 ** (c(f) / 10); n++; } return 10 * Math.log10(s / n); }, v = m(45, 120) - m(180, 700);
  return v < 8 ? [] : [{ kind: 'phone', size: 3.6, title: 'The bass will be missing on a phone', why: `Below 120 Hz the song is ${v.toFixed(0)} dB stronger than between 180 and 700 Hz, and a phone plays almost only the second.`, move: 'Saturate the bass a little, so that it can be heard through its overtones.', tip: 'Check on the phone itself before you upload.', hz: 90, lo: 45, hi: 120, up: true, zone: anZone('punch'), fix: [['exciter', 'bass'], ['sat', 'Saturn']], words: /overtone|harmonic|small speaker|saturat/i }];
}
function goalBox() {
  const g = songGoal(), d = SONG.d, rate = [44100, 48000, 88200, 96000];
  return `<article class="goal"><h3>Bounce for ${esc(g.name)}</h3><p>${esc(g.how)}</p><ul>${g.file.map(x => `<li>${esc(x)}</li>`).join('')}</ul>
    <p class="hint">In Live: File › Export Audio/Video, Rendered Track “Main”, Normalize off${g.raw ? ', Dither “No Dither”' : ', dither only once, at the very last export below 32 bit'}.${d?.done && g.lufs !== null ? ` This song: ${songNum(d.integrated)} LUFS, ${songNum(d.truePeak)} dBTP.` : ''}</p>
    ${g.src.length ? `<p class="src">${g.src.map(([n, u]) => `<a href="${esc(u)}" target="_blank">${esc(n)}</a>`).join(' · ')}</p>` : ''}</article>`;
}

/* ---------- a rack for this song ---------- */

const RACK_ROLES = ['eq', 'dyneq', 'multiband', 'comp', 'limiter', 'exciter', 'sat', 'tape', 'deess', 'width'];
/** Which plugins the rack may use: 'all', or a set of 'live' and makers. */
const rackFrom = () => (settings().songRack ||= ['all']);
function rackMakers() {
  const n = new Map(), idx = roleIndex();
  for (const k of new Set(RACK_ROLES.flatMap(r => idx[r] || []))) { const v = S.famBy.get(k)?.vendor; if (v) n.set(v, (n.get(v) || 0) + 1); }
  return [...n].filter(([v, c]) => c > 1 || /universal audio/i.test(v)).sort((a, b) => /universal/i.test(b[0]) - /universal/i.test(a[0]) || b[1] - a[1]).slice(0, 10);
}
function rackPick(slot, used) {
  const from = rackFrom(), all = from.includes('all'), live = slot.live && S.famBy.has(stockKey(slot.live)) ? stockKey(slot.live) : stockStandIn(slot.role);
  const fits = k => !used.has(k) && S.famBy.has(k) && (all || from.includes(S.famBy.get(k).vendor));
  // Live's own are named first when they alone are wanted; otherwise the closest of the chosen makers, then Live's own
  if (from.length === 1 && from[0] === 'live') return live;
  if (slot.keepLive) return live;
  // a unit with every band or with middle and sides first; the same one may be used twice then
  const name = k => S.famBy.get(k).name, able = slot.able ? newestOnly(roleIndex()[slot.role] || []).filter(k => S.famBy.has(k) && slot.able.test(name(k)) && (all || from.includes(S.famBy.get(k).vendor))).sort((a, b) => /pro-?q/i.test(name(b)) - /pro-?q/i.test(name(a)) || used.has(a) - used.has(b)) : [];
  if (able.length) return able.find(k => !used.has(k)) || able[0];
  if (slot.only) return live;
  const byRole = role => [slot.want].flat().flatMap(label => standInTiers({ role, label })[0] || []).concat(standInTiers({ role, label: [slot.want].flat()[0] }).flat()).filter(fits);
  // the DSP ones only when the maker has nothing that runs without the hardware
  let dsp = null;
  for (const role of [slot.role, ...(slot.or || [])]) {
    const l = byRole(role), own = l.find(k => !/^uad /i.test(name(k)));
    if (own) { slot.role = role; return own; }
    if (l[0] && !dsp) dsp = [role, l[0]];
  }
  if (dsp) { slot.role = dsp[0]; return dsp[1]; }
  return live;
}
/** The knob of an equalizer a frequency belongs to. */
const rackBand = hz => (hz < 150 ? ['Low', 'LowFreq'] : hz < 900 ? ['Mud', 'MudFreq'] : hz < 7000 ? ['Presence', 'PresFreq'] : ['High', 'HighFreq']);

/** The modules for what was found, with their start values. The important ones are on macros. */
function rackSlotsFor(d) {
  const mix = d.what === 'mix', g = songGoal(), tp = goalPeak(d), F = SONG.found || [], out = [], r1 = v => Math.round(v * 10) / 10, th = v => Math.max(-36, Math.min(-6, Math.round(v)));
  const add = (role, live, want, label, set, tip, more = {}) => out.push({ role, live, want, label, set, tip, macros: Object.keys(set).slice(0, 4), ...more });
  // 1. what is too much or too little, in one equalizer
  const set = { HPF: [mix ? 25 : ['bass', 'drums'].includes(anInst(d.what)?.g) ? 30 : Math.max(30, Math.round((anInst(d.what)?.keys[0][0] || 60) * .7)), 'Hz'] }, said = [];
  for (const f of F.filter(f => f.kind === 'range')) {
    if (f.zone.id === 'rumble') { set.HPF = [35, 'Hz']; said.push('less rumble'); continue; }
    if (f.zone.id === 'sibilance' && f.up) continue;
    const [k, hz] = rackBand(f.hz); if (set[k]) continue;
    set[k] = [r1(f.gain), 'dB']; set[hz] = [Math.round(k === 'High' ? Math.min(14000, Math.max(6000, f.lo)) : f.hz), 'Hz']; said.push(`${anDb(f.gain)} at ${anHz(f.hz)} (${f.zone.name.toLowerCase()})`);
    if (k === 'Mud') set.MudQ = [r1(f.q), '']; if (k === 'Presence') set.PresQ = [r1(f.q), ''];
  }
  // the knobs that correct something come first, then the others
  const bands = Object.keys(set).filter(k => k !== 'HPF' && !/(Freq|Q)$/.test(k));
  for (const k of ['Low', 'Presence', 'High']) if (Object.keys(set).filter(x => /^(Low|Mud|Presence|High)$/.test(x)).length < 3 && !set[k]) { set[k] = [0, 'dB']; bands.push(k); }
  bands.push('HPF');
  add('eq', 'EQ Eight', ['SSL', 'Massive Passive', 'Neve', 'Pultec'], 'Corrective EQ', set, said.length ? `From the analysis: ${said.join(', ')}. Half of what was measured – go on by ear.` : 'Nothing stood out: flat, with a low cut. The knobs are ready.', { macros: bands, able: /pro-?q \d|bx_digital v3(?! mix)|weiss eq/i, only: said.length > 0 });
  // 2. resonances and sharp sounds
  const res = F.find(f => f.kind === 'res'), hard = F.find(f => f.up && ['harsh', 'presence'].includes(f.zone?.id)), ess = F.find(f => f.up && f.zone?.id === 'sibilance');
  if ((res || hard) && !F.some(f=>f.kind==='range'&&Math.abs(Math.log2(f.hz/(res||hard).hz))<.4)) { const hz = Math.round((res || hard).hz), k = hz < 900 ? 'Mud' : 'Presence', n = k === 'Mud' ? 2 : 3;
    add('dyneq', 'EQ Eight', 'Soothe', res ? `Resonance at ${anHz(hz)}` : 'Tame the harshness', { [k]: [-2, 'dB'], [k === 'Mud' ? 'MudFreq' : 'PresFreq']: [hz, 'Hz'] }, `${res ? `A narrow place at ${anHz(hz)}` : `Hard around ${anHz(hz)}`}. With a dynamic EQ or resonance suppressor: 2–3 dB there, only when it sticks out.`, { macros: [k, 'Depth', 'Mix'], raw: { [`Bands.${n}/ParameterA/Q`]: res ? 8 : 1.5 } }); }
  if (ess) add('deess', 'Multiband Dynamics', 'De-esser', 'De-esser', { High: [-1, 'dB'], HighThresh: [-30, 'dB'], HighSplit: [5500, 'Hz'] }, `Sharp around ${anHz(ess.hz)}: 2–4 dB on the “s” and the hi-hats.`, { macros: ['Thresh', 'HighThresh', 'High', 'Freq'], raw: { ActiveLow: 0, ActiveMid: 0 } });
  // 3. the ranges against each other, then the whole
  const loud = d.shortMax ?? d.integrated;
  if (mix && F.filter(f=>f.kind==='range'&&f.up).length>=3 && d.seconds>45) add('multiband', 'Multiband Dynamics', 'Pro-MB', 'Three ranges, gently', { Depth: [40, '%'], Low: [0, 'dB'], High: [0, 'dB'] }, 'Holds low, middle and high steady, 1–2 dB each. Depth is how much of it you hear.', { macros: ['Depth', 'Low', 'High'], raw: { AboveThresholdLow: th(loud - 4), AboveThresholdMid: th(loud - 5), AboveThresholdHigh: th(loud - 12), AboveRatioLow: -.5, AboveRatioMid: -.33, AboveRatioHigh: -.33 } });
  if (mix && d.lra>10 && d.seconds>45 && !F.some(f => f.kind === 'dyn')) add('comp', 'Glue Compressor', 'SSL bus', 'Bus glue', { Thresh: [th(loud - 1), 'dB'], Ratio: [2, ''], Attack: [30, 'ms'], Release: [200, 'ms'], Output: [0, 'dB'] }, 'Turn the threshold until the needle moves 1–2 dB on the loudest part.', { macros: ['Thresh', 'Output'] });
  if (!mix) { const v = anInst(d.what).g === 'voice', dr = ['drums', 'bass'].includes(anInst(d.what).g); add('comp', 'Compressor', v ? 'LA-2A' : '1176', v ? 'Even level' : dr ? 'Punch' : 'Hold together', { Thresh: [th(loud - 3), 'dB'], Ratio: [v ? 3 : 4, ''], Attack: [v ? 10 : dr ? 30 : 15, 'ms'], Release: [v ? 80 : 100, 'ms'] }, '3–5 dB of gain reduction on the loud notes.', { macros: ['Thresh', 'Ratio', 'Attack', 'Release'] }); }
  // 4. colour, only when something is missing
  const thin = F.find(f => !f.up && ['punch', 'warmth', 'mud'].includes(f.zone?.id)), dull = F.find(f => !f.up && ['presence', 'sibilance', 'brilliance', 'air'].includes(f.zone?.id)), phone = F.find(f => f.kind === 'phone');
  if (phone || thin) add('sat', 'Saturator', phone ? 'Saturn' : 'console', phone ? 'Overtones for small speakers' : 'Body', { Drive: [phone ? 4 : 3, 'dB'], Mix: [35, '%'] }, phone ? 'Makes the bass audible where a phone has no lows.' : 'A little saturation fills what an EQ can only lift.', { macros: ['Drive', 'Mix'], or: ['tape', 'exciter'] });
  else if (dull) add('exciter', 'Saturator', 'Aphex', 'Sheen', { Drive: [3, 'dB'], Mix: [20, '%'], Amount: [20, '%'] }, 'Adds highs that are not there yet. Turn the mix up until you hear it, then a little back.', { macros: ['Amount', 'Drive', 'Mix'], able: /exciter/i, or: ['tape', 'sat'] });
  // 5. middle and sides, 6. the end
  if (mix && F.some(f=>f.kind==='mono')) add('eq', 'EQ Eight', '', 'Middle and sides', { 'Side Low Cut': [F.some(f => f.kind === 'mono') ? 140 : 90, 'Hz'], 'Side Air': [0, 'dB'], 'Mid Presence': [0, 'dB'] }, `Lows only in the middle${F.some(f => f.kind === 'mono') ? ' – they were too wide' : ''}. Side Air opens the width, Mid Presence brings the voice forward.`, { macros: ['Side Low Cut', 'Side Air', 'Mid Presence'], able: /pro-?q \d|bx_digital v3(?! mix)|weiss eq/i, only: true });
  if (F.some(f => f.kind === 'phase' || f.kind === 'mono') || g.raw || !mix) add('width', 'Utility', '', mix ? 'Mono low end and level' : 'Level', { ...(mix ? { BassMono: [120, 'Hz'] } : {}), Gain: [mix && g.raw && d.truePeak > tp ? r1(tp - d.truePeak) : 0, 'dB'], Width: [100, '%'] }, 'The last look: level, width and a bass in the middle.', { keepLive: true, macros: ['Gain', 'Width', 'BassMono'] });
  if (mix && !g.raw) { const need = g.lufs === null ? 0 : limitGain(d, tp, g.lufs - d.integrated);
    add('limiter', 'Limiter', 'Pro-L', 'Limiter', { Gain: [need, 'dB'], Thresh: [-need, 'dB'], Ceiling: [tp, 'dB'] }, `Ceiling ${songNum(tp)} dB for ${g.name}${need ? `, ${need.toFixed(1)} dB of gain towards ${songNum(g.lufs)} LUFS` : ''}. Check that the plugin shows this ceiling, then measure again.`, { macros: ['Gain', 'Thresh', 'Ceiling'] }); }
  return out;
}
function songRack() {
  const d = SONG.d, g = songGoal(), mix = d.what === 'mix', key = JSON.stringify([d.run, d.what, SONG.genre, SONG.ref, g.id, rackFrom(), [...rackBad()].length, S.fams.length]);
  if (SONG.rack?.key === key) return SONG.rack.ch;
  const used = new Set(), t = { id: 'song-rack', rubric: mix ? 'master' : SONG_CHAINS[anInst(d.what).g], also: [], name: `${(d.label || 'My song').slice(0, 40)} – ${mix ? g.name.split(' (')[0] : anInst(d.what).name}`, desc: `Built from the analysis: ${(SONG.found || []).filter(f => f.id).slice(0, 4).map(f => f.title.toLowerCase()).join(', ') || 'nothing stood out'}.`, src: '' };
  const slots = rackSlotsFor(d).map(s => {
    const fam = rackPick(s, used); if (fam && !isStockKey(fam)) used.add(fam);
    const own = isStockKey(fam), name = S.famBy.get(fam)?.name, not = k => { delete s.set[k]; s.macros = s.macros.filter(m => m !== k); };
    // Live's Limiter has a gain, the others a threshold or an input that does the same; only an exciter has an amount
    if (s.role === 'limiter') not(own ? 'Thresh' : 'Gain');
    if (own || s.role !== 'exciter') not('Amount');
    return { ...slotFrom({ role: s.role, label: s.label, set: s.set, macros: s.macros, tip: s.tip, ...(own ? { live: name, raw: name === s.live ? s.raw : null } : { exact: true }) }), family: fam };
  }).filter(s => s.family);
  const ch = chainFrom(t, slots);
  SONG.rack = { key, ch };
  return ch;
}
/** The chain of the library that answers most of the findings at once. */
function songBestChain(d) {
  const F = (SONG.found || []).filter(f => f.words); if (!F.length) return null;
  const g = d.what === 'mix' ? ['master', 'mixbus'] : [SONG_CHAINS[anInst(d.what).g]];
  const l = chainIndex().filter(r => r.ok === r.state.length && g.some(x => chainInRubric(r.t, x)) && !/speech|podcast/i.test(r.t.name)).map(r => { const text = [r.t.name, r.t.desc, ...r.t.slots.map(s => s.label + ' ' + (s.tip || ''))].join(' '), roles = new Set(r.ch.slots.map(s => s.role)); const hit = F.filter(f => f.words.test(text) && f.fix.some(x => roles.has(x[0]))); return { r, hit, w: hit.reduce((a, f) => a + f.size, 0) - r.state.length * .15 }; }).sort((a, b) => b.w - a.w)[0];
  return l && l.hit.length >= Math.min(2, F.length) ? l : null;
}
function rackBox() {
  const d = SONG.d, ch = songRack(), best = songBestChain(d), from = rackFrom(), chip = (id, n) => `<button class="ichip set${from.includes(id) ? ' on' : ''}" data-rackfrom="${esc(id)}" aria-pressed="${from.includes(id)}">${esc(n)}</button>`;
  const vals = s => Object.entries(s.set || {}).map(([k, v]) => `<span>${esc(setLabel(k, v))}</span>`).join('');
  return `<article class="srack"><h3>A rack for ${d.what === 'mix' ? 'this song' : esc(anInst(d.what).name.toLowerCase())}</h3>
    ${best ? `<div class="fr"><span>Ready-made</span><div><div class="fch"><b>${esc(best.r.t.name)}</b><small>answers ${best.hit.length} of ${(SONG.found || []).filter(f => f.words).length}: ${best.hit.map(f => esc(f.title.toLowerCase())).join(', ')}</small><button class="btn sm" data-loadc="${best.r.n}">${docked() ? "Load" : "Load in Live"}</button><button class="btn sm" data-openc="${best.r.n}">Open</button></div></div></div>` : ''}
    <div class="fr"><span>Built new</span><div class="nr"><div class="rfrom"><small>From</small>${chip('all', 'All my plugins')}${chip('live', 'Live’s own')}${rackMakers().map(([v, n]) => chip(v, `${/universal audio/i.test(v) ? 'UAD' : v} ${n}`)).join('')}</div>
      <ol>${ch.slots.map(s => `<li><b>${esc(s.label)}</b><em>${esc(slotPlugin(s))}${isStockKey(s.family) && !from.includes('all') && !from.includes('live') ? ' <small>Live’s own – nothing of your choice fits</small>' : ''}</em><div>${vals(s)}</div><p>${esc(s.tip)}</p></li>`).join('')}</ol>
      <div class="btns"><button class="btn pri" id="rkLoad" ${C.building ? 'disabled' : ''}>${C.building ? 'Building…' : 'Build and load in Live'}</button><button class="btn" id="rkOpen">Open in Chains</button><button class="btn" id="rkSave" ${C.building ? 'disabled' : ''}>Only save the rack</button></div>
      <p class="hint">The values are starting points from the measurement and lie on the rack’s macros where the plugin allows it. In Chains you can swap every module and keep the rack in My Chains.</p></div></div></article>`;
}
async function rackBuild(load) {
  const ch = JSON.parse(JSON.stringify(songRack())), p = buildRack(ch.name, load, ch);
  toast(load ? 'Building the rack for Live…' : 'Building the rack…', 'ok'); songList();
  await p; const wait = setInterval(() => { if (!C.building) { clearInterval(wait); if (S.view === 'analysis' && $('#sgFind')) songList(); } }, 500);
}
function rackOpen() { remember(); C.chain = JSON.parse(JSON.stringify(songRack())); C.chain.missing = []; choiceFits(C.chain); persistChain(); show('chains'); setChainView('chain', true); }
