'use strict';
/* PlugShelf – chains made of Live's own devices only, so they work without any extra plugin.
   Every slot names the Live device it means (`live`). "Roll plugins" swaps it for another Live device of
   the same kind (STOCK_ROLES). `set` holds the starting values, `raw` switches inside the device (by their
   element in the preset), `base` one of Live's own presets to start from.
   Many follow well-known Ableton racks (see `src`), rebuilt with descriptions of our own. */

/** Live's devices by kind of module – only those PlugShelf can put into a rack (see StockDevices.swift). */
const STOCK_ROLES = {
  eq: ['EQ Eight', 'Channel EQ'], comp: ['Compressor', 'Glue Compressor'], multiband: ['Multiband Dynamics'], limiter: ['Limiter'],
  clipper: ['Saturator'], sat: ['Saturator', 'Dynamic Tube', 'Roar'], dist: ['Overdrive', 'Pedal', 'Roar', 'Saturator'], amp: ['Amp', 'Cabinet'],
  transient: ['Drum Buss'], tape: ['Vinyl Distortion'], crush: ['Redux', 'Vinyl Distortion'], reverb: ['Reverb', 'Hybrid Reverb'], delay: ['Delay', 'Echo'],
  chorus: ['Chorus-Ensemble'], mod: ['Chorus-Ensemble', 'Phaser-Flanger', 'Auto Pan-Tremolo'], filter: ['Auto Filter'], tune: ['Auto Shift'], width: ['Utility'],
};
const stockKey = name => 'live:' + name.toLowerCase();
/** Every Live device that can go into a rack. */
const STOCK_RACK = new Set(Object.values(STOCK_ROLES).flat().map(stockKey));
const isStockKey = k => String(k || '').startsWith('live:');
/** The Live devices for a kind of module that this edition of Live has. */
const stockFor = role => (STOCK_ROLES[role] || []).map(stockKey).filter(k => S.famBy.has(k));

(function () {
  const d = (role, live, label, set, tip, more = {}) => ({ role, live, label, set, tip, ...more });
  const rest = ({ set, ...more }) => more;      // the extra values are merged into the slot's own `set`
  const eq = (label, set, tip, more) => d('eq', 'EQ Eight', label, set, tip, more);
  const comp = (label, th, ratio, at, rel, tip, more = {}) => d('comp', 'Compressor', label, { Thresh: [th, 'dB'], Ratio: [ratio, ''], Attack: [at, 'ms'], Release: [rel, 'ms'], ...(more.set || {}) }, tip, { macros: ['Thresh', 'Ratio'], ...rest(more) });
  const glue = (label, th, ratio, at, rel, makeup, tip, more = {}) => d('comp', 'Glue Compressor', label, { Thresh: [th, 'dB'], Ratio: [ratio, ''], Attack: [at, 'ms'], Release: [rel, 'ms'], Output: [makeup, 'dB'], ...(more.set || {}) }, tip, { macros: ['Thresh', 'Output'], ...rest(more) });
  const util = (label, set, tip, more) => d('width', 'Utility', label, set, tip, more);
  const sat = (label, drive, mix, tip, more) => d('sat', 'Saturator', label, { Drive: [drive, 'dB'], Mix: [mix, '%'] }, tip, { macros: ['Drive', 'Mix'], ...more });
  const clip = (label, drive, tip) => d('clipper', 'Saturator', label, { Drive: [drive, 'dB'] }, tip, { macros: ['Drive', 'Output'], raw: { Type: 6, ColorOn: 0 } });
  const limit = (gain, ceiling, tip) => d('limiter', 'Limiter', 'Limiter', { Gain: [gain, 'dB'], Ceiling: [ceiling, 'dB'] }, tip, { macros: ['Gain', 'Ceiling'] });
  const drum = (label, set, tip) => d('transient', 'Drum Buss', label, set, tip, { macros: Object.keys(set).slice(0, 4) });
  const verb = (label, decay, mix, tip, more = {}) => d('reverb', 'Reverb', label, { Decay: [decay, 's'], Mix: [mix, '%'], ...(more.set || {}) }, tip, { macros: ['Mix', 'Decay'], ...rest(more) });
  const hybrid = (label, base, mix, tip) => d('reverb', 'Hybrid Reverb', label, { Mix: [mix, '%'] }, tip, { macros: ['Mix', 'Size'], base });
  const delay = (label, sixteenth, fb, mix, tip, raw = {}) => d('delay', 'Delay', label, { Feedback: [fb, '%'], Mix: [mix, '%'] }, tip, { macros: ['Mix', 'Feedback', 'Tone'], raw: { DelayLine_SyncedSixteenthL: sixteenth, DelayLine_SyncedSixteenthR: sixteenth, ...raw } });
  const echo = (label, set, tip, raw = {}) => d('delay', 'Echo', label, set, tip, { macros: ['Mix', 'Feedback'], raw });
  const chorus = (label, rate, mix, tip, raw = {}) => d('chorus', 'Chorus-Ensemble', label, { Rate: [rate, 'Hz'], Mix: [mix, '%'] }, tip, { macros: ['Mix', 'Rate'], raw });
  const mod = (live, label, set, tip, more) => d('mod', live, label, set, tip, { macros: Object.keys(set), ...more });
  const filt = (label, hz, tip, raw = {}, set = {}) => d('filter', 'Auto Filter', label, { Cutoff: [hz, 'Hz'], ...set }, tip, { macros: ['Cutoff', 'Reso'], raw });
  // a gentle three-band setting for buses and masters
  const mbGentle = { AboveThresholdLow: -20, AboveThresholdMid: -20, AboveThresholdHigh: -24, AboveRatioLow: -0.5, AboveRatioMid: -0.33, AboveRatioHigh: -0.33 };

  let n = 0;
  const add = (also, name, desc, slots, src = '') => CHAIN_TEMPLATES.push({ id: 'stock-' + String(++n).padStart(3, '0'), rubric: 'stock', also, name, desc, src, slots });

  /* ----- after well-known Ableton racks ----- */
  add(['master', 'electronic'], 'Basic Loud Master', 'High-pass, light three-band upward/downward compression, a controller for the low end, a loudness curve, then gain into a hard clip. Work from left to right.', [
    eq('Input high-pass', { HPF: [20, 'Hz'] }, 'High-pass at 20 Hz: removes rumble that only costs headroom.', { macros: ['HPF', 'Low'] }),
    d('multiband', 'Multiband Dynamics', 'OTT, very light', { Depth: [12, '%'], Time: [150, '%'] }, 'Depth about 12 %, time 150 %. More than 20 % quickly sounds flat on a whole mix.', { macros: ['Depth', 'Output'], base: 'OTT' }),
    d('multiband', 'Multiband Dynamics', 'Low end controller', { LowThresh: [-25, 'dB'], LowRatio: [2.5, ''], LowSplit: [200, 'Hz'], Time: [200, '%'] }, 'Only the band below 200 Hz works. Set the low threshold to the average level of the sub; ratio 2:1 to 3:1 until the kick no longer distorts.', { macros: ['LowThresh', 'Low'], raw: { ActiveMid: 0, ActiveHigh: 0, AttackLow: 20, ReleaseLow: 60 } }),
    eq('Loudness curve', { Presence: [-0.7, 'dB'], PresFreq: [3700, 'Hz'], High: [-0.3, 'dB'] }, 'A small dip around 3–4 kHz, where the ear is most sensitive, so the master can go louder without getting harsh. Have a resonance suppressor? This is the place for it.', { macros: ['Presence', 'High'] }),
    util('Gain into the clip', { Gain: [4, 'dB'] }, 'Raise the gain until the track is loud and still clean.', { macros: ['Gain', 'Width'] }),
    clip('Hard clip', 0, 'Digital clip: cuts the peaks the gain pushes over 0 dB. Match the level with the output.'),
    limit(0, -0.5, 'Safety at the end. Ceiling −1 dB for streaming; a little extra gain only as the very last step.')],
    'the free CRANKDAT Basic Master Chain, rebuilt with Live’s devices (its free and paid third-party plugins are replaced by stock devices)');
  add(['master', 'mixbus'], 'Parallel Glue Master', 'Headroom and a mono low end, parallel compression and saturation, light three-band compression, drum punch, bus glue and a limiter.', [
    util('Headroom & mono bass', { Gain: [-3, 'dB'], BassMono: [100, 'Hz'] }, 'Takes 3 dB off for headroom and makes everything below 100 Hz mono.', { macros: ['Gain', 'Width'] }),
    comp('Parallel compressor', -24, 9, 30, 120, 'Hard compression, mixed in at about 25 %: body without losing the transients.', { set: { Mix: [25, '%'] }, macros: ['Thresh', 'Mix'] }),
    sat('Parallel saturation', 8, 25, 'Drive 8 dB, only a quarter of it in the mix.'),
    d('multiband', 'Multiband Dynamics', 'OTT, light', { Depth: [15, '%'] }, 'Depth about 15 %: lifts quiet detail in all three bands.', { macros: ['Depth', 'Output'], base: 'OTT' }),
    eq('Low shelf', { Low: [-2, 'dB'], LowFreq: [40, 'Hz'] }, 'Takes 2 dB off the very bottom.', { macros: ['Low', 'High'] }),
    drum('Transient lift', { Transients: [60, '%'], Mix: [5, '%'] }, 'Strong transients, but only about 5 % of it: brings the attack back.'),
    glue('Bus glue', -12, 2, 30, 200, 2, 'Ratio 2:1, 1–3 dB of gain reduction, soft clip on.', { raw: { PeakClipIn: 1 } }),
    limit(2, -0.3, 'Gain until the loudness fits. Ceiling −1 dB for streaming.')],
    'the MyMixLab master chain for Ableton Live 11; its parallel branches are done with the devices’ Dry/Wet');
  add(['vocals', 'pop'], 'Advanced Vocal Chain', 'Cleaning EQ, level control, parallel compression, saturation, then chorus, echo and a vocal hall, held together by a bus compressor.', [
    eq('Cleaning EQ', { HPF: [75, 'Hz'], Mud: [-3, 'dB'], MudFreq: [450, 'Hz'], High: [3, 'dB'], HighFreq: [5000, 'Hz'] }, 'High-pass around 75 Hz, 3 dB less at 400–550 Hz, a 3 dB high shelf for presence.', { macros: ['HPF', 'High'] }),
    comp('Level control', -26, 3, 1, 30, 'Fast, about 3:1: evens out every word. 4–6 dB of gain reduction.'),
    comp('Parallel “smash”', -45, 4, 5, 80, 'Very low threshold, mixed in at about 15 %: density without sounding squashed.', { set: { Mix: [15, '%'] }, macros: ['Thresh', 'Mix'] }),
    sat('Distort', 12, 12, 'Plenty of drive, little mix: grit that helps the vocal cut through.'),
    chorus('Chorus', 0.9, 15, 'A little width. Less in the verse, more in the chorus.'),
    echo('Echo', { Feedback: [30, '%'], Mix: [10, '%'], HPF: [300, 'Hz'], Tone: [5000, 'Hz'] }, 'Filtered eighth-note echo, low in the mix.'),
    verb('Vocal hall', 3, 10, 'About 3 s, low in the mix.', { set: { PreDly: [30, 'ms'] } }),
    glue('Vocal glue', -15, 2, 10, 200, 2.6, 'Holds the vocal and its effects together, 1–3 dB.', { raw: { PeakClipIn: 1 } })],
    'the Ableton Live 12 Advanced Vocal Chain rack, rebuilt as one line of devices');

  /* ----- mastering and mix bus ----- */
  add(['master'], 'Transparent Stock Master', 'Corrective EQ, slow glue, width control and a clean limiter.', [
    eq('Corrective EQ', { HPF: [25, 'Hz'], Mud: [-1, 'dB'], MudFreq: [300, 'Hz'], High: [1, 'dB'] }, 'Small moves of 0.5–1.5 dB: a little less low mid, a little more air.', { macros: ['Low', 'High', 'Mud'] }),
    glue('Slow glue', -14, 2, 30, 400, 1, 'Ratio 2:1, slow attack, 1–2 dB of gain reduction.'),
    util('Width & mono bass', { Width: [105, '%'], BassMono: [120, 'Hz'] }, 'Barely wider, mono below 120 Hz. Check in mono.', { macros: ['Width', 'Gain'] }),
    limit(3, -1, 'Raise the gain until the limiter takes 1–3 dB. Ceiling −1 dB.')]);
  add(['master', 'electronic'], 'Club Master', 'A tight mono low end, three-band control, soft clipping and a loud limiter.', [
    eq('Low-end cleanup', { HPF: [28, 'Hz'], Low: [1, 'dB'], LowFreq: [60, 'Hz'] }, 'High-pass at 28 Hz, a slight lift at 60 Hz.', { macros: ['HPF', 'Low', 'High'] }),
    util('Mono bass', { BassMono: [150, 'Hz'], Gain: [0, 'dB'] }, 'Mono below 150 Hz for club systems.', { macros: ['Width', 'Gain'] }),
    d('multiband', 'Multiband Dynamics', 'Three-band control', { Depth: [60, '%'] }, '1–2 dB per band, mostly on the lows.', { macros: ['Depth', 'Low', 'High'], raw: mbGentle }),
    clip('Clipper', 3, 'Shaves 1–2 dB off the kick peaks so the limiter works less.'),
    limit(3, -0.5, 'Gain for the loudness you need, at most 3 dB of gain reduction.')]);
  add(['master', 'indie'], 'Warm Stock Master', 'Tube and tape-like colour with gentle EQ for acoustic and band material.', [
    d('sat', 'Dynamic Tube', 'Tube colour', { Drive: [-3, 'dB'], Mix: [30, '%'] }, 'Just enough drive to thicken; match the level.', { macros: ['Drive', 'Mix'] }),
    d('eq', 'Channel EQ', 'Broad EQ', { Low: [1, 'dB'], High: [1.5, 'dB'] }, 'Broad shelves, about 1 dB each.', { macros: ['Low', 'High', 'Presence'] }),
    glue('Glue', -12, 2, 10, 600, 1, 'Breathes with the song, 1–2 dB.'),
    limit(2, -1, 'Only the peaks: 1–2 dB.')]);
  add(['mixbus'], 'Mix Bus Glue', 'The classic bus: glue compressor, broad EQ, a touch of saturation.', [
    glue('Bus compressor', -12, 4, 30, 200, 2, 'Ratio 4:1, slow attack, 2–3 dB of gain reduction.'),
    d('eq', 'Channel EQ', 'Tone', { Low: [1, 'dB'], High: [1, 'dB'] }, 'A small lift at both ends.', { macros: ['Low', 'High'] }),
    sat('Harmonics', 2, 40, 'A little drive, match the level.')]);
  add(['mixbus', 'electronic'], 'Roar Mix Bus', 'Roar as a bus colour between EQ and glue (Suite).', [
    eq('Clean-up', { HPF: [25, 'Hz'], Mud: [-1, 'dB'] }, 'High-pass at 25 Hz, slightly less low mid.', { macros: ['HPF', 'Mud'] }),
    d('sat', 'Roar', 'Bus colour', { Mix: [35, '%'] }, 'Live’s own “Mix Glue” setting, blended with the dry mix.', { macros: ['Drive', 'Mix', 'Tone'], base: 'Mix Glue' }),
    glue('Glue', -10, 2, 10, 200, 1, '1–2 dB of gain reduction.'),
    util('Output', { Gain: [0, 'dB'], Width: [100, '%'] }, 'Match the level with the bypassed chain.', { macros: ['Gain', 'Width'] })]);

  /* ----- vocals ----- */
  add(['vocals', 'pop'], 'Clean Pop Vocal', 'EQ, two compressors in a row, air, plate and an eighth-note delay.', [
    eq('Clean-up', { HPF: [90, 'Hz'], Mud: [-2.5, 'dB'], MudFreq: [300, 'Hz'] }, 'High-pass at 80–120 Hz, less mud at 250–350 Hz.', { macros: ['HPF', 'Mud'] }),
    comp('Fast peaks', -18, 4, 2, 60, 'Catches the loudest words, 3–5 dB.'),
    glue('Slow leveller', -16, 2, 10, 400, 3, 'Evens out the rest, 2–3 dB.'),
    eq('Air', { Presence: [1.5, 'dB'], PresFreq: [4000, 'Hz'], High: [3, 'dB'] }, 'Presence at 4 kHz and an air shelf above 10 kHz.', { macros: ['High', 'Presence'] }),
    delay('Eighth-note delay', 1, 20, 10, 'Low in the mix; filter the repeats.'),
    verb('Short plate', 1.6, 12, '1.5–2 s with a pre-delay of 30 ms.', { set: { PreDly: [30, 'ms'] } })]);
  add(['vocals', 'hiphop'], 'Tuned Rap Vocal', 'Pitch correction, hard levelling, saturation and a dotted echo.', [
    d('tune', 'Auto Shift', 'Pitch correction', { Amount: [100, '%'], Mix: [100, '%'] }, 'Set key and scale in the device first.', { macros: ['Amount', 'Formant'], base: 'Tune Hard' }),
    eq('Cut & presence', { HPF: [100, 'Hz'], Presence: [2, 'dB'], PresFreq: [3500, 'Hz'] }, 'High-pass at 100 Hz, 2 dB at 3–4 kHz for words.', { macros: ['HPF', 'Presence'] }),
    comp('Hard levelling', -24, 6, 1, 50, 'Up front and even: 6–8 dB of gain reduction.'),
    sat('Edge', 6, 35, 'Until it adds edge, then back off.'),
    echo('Dotted echo', { Feedback: [25, '%'], Mix: [8, '%'], HPF: [400, 'Hz'], Tone: [3500, 'Hz'] }, 'Dotted eighths behind the words.', { Delay_SyncModeL: 2, Delay_SyncModeR: 2 })]);
  add(['vocals', 'indie'], 'Lo-Fi Vocal', 'Band-limited, driven and wobbly.', [
    eq('Telephone band', { HPF: [350, 'Hz'], Tone: [4500, 'Hz'], Presence: [4, 'dB'], PresFreq: [1800, 'Hz'] }, 'High-pass at 350 Hz, low-pass at 4.5 kHz, a bump in the middle.', { macros: ['HPF', 'Tone', 'Presence'] }),
    d('dist', 'Overdrive', 'Drive', { Drive: [35, '%'], Mix: [40, '%'] }, 'Drive to taste.', { macros: ['Drive', 'Mix'] }),
    d('crush', 'Redux', 'Sampler grit', { Rate: [12000, 'Hz'], Mix: [30, '%'] }, 'A lower sample rate, blended in.', { macros: ['Rate', 'Mix'] }),
    verb('Small room', 0.7, 15, 'Short and dark.')]);

  /* ----- drums and percussion ----- */
  add(['drums'], 'Punchy Drum Bus', 'Drum Buss for punch and weight, glue, and a clip for the peaks.', [
    drum('Punch & boom', { Drive: [15, '%'], Transients: [30, '%'], Boom: [20, '%'], Crunch: [10, '%'] }, 'Transients up for punch; tune the boom to the kick (50–60 Hz).'),
    glue('Drum glue', -14, 4, 10, 100, 2, 'Fast release, 2–4 dB.'),
    eq('Tone', { Mud: [-2, 'dB'], MudFreq: [350, 'Hz'], High: [1.5, 'dB'] }, 'Less boxiness at 350 Hz, some shine on top.', { macros: ['Mud', 'High', 'Low'] }),
    clip('Peak clip', 2, 'Takes 1–2 dB off the loudest hits.')]);
  add(['drums', 'indie'], 'Parallel Drum Crush', 'New York style: crushed drums underneath the clean ones, all with Dry/Wet.', [
    comp('Crushed layer', -40, 10, 1, 80, 'Flattened completely, blended in at 30 %.', { set: { Mix: [30, '%'] }, macros: ['Thresh', 'Mix'] }),
    d('dist', 'Pedal', 'Dirt', { Drive: [30, '%'], Mix: [15, '%'] }, 'Just enough grit to hear it on small speakers.', { macros: ['Drive', 'Mix'] }),
    eq('Low & top', { Low: [2, 'dB'], LowFreq: [90, 'Hz'], High: [2, 'dB'] }, 'Lifts both ends.', { macros: ['Low', 'High'] }),
    verb('Room', 0.5, 10, 'A short room, about half a second.')]);
  add(['drums', 'electronic'], 'Techno Kick', 'Drive, sub weight and a clipped top for four-on-the-floor.', [
    drum('Boom', { Drive: [25, '%'], Boom: [35, '%'], BoomFreq: [50, 'Hz'], Transients: [20, '%'] }, 'Tune the boom frequency to the key of the track.'),
    sat('Body', 6, 60, 'Harmonics make the kick audible on small speakers.'),
    eq('Shape', { HPF: [28, 'Hz'], Mud: [-3, 'dB'], MudFreq: [280, 'Hz'], Presence: [2, 'dB'], PresFreq: [3500, 'Hz'] }, 'Less at 250–300 Hz, click at 3–4 kHz.', { macros: ['HPF', 'Mud', 'Presence'] }),
    clip('Clip', 3, 'Shaves the peak, keeps the weight.')]);
  add(['perc', 'shakers'], 'Moving Percussion', 'Thin, moving and in space: filter, auto pan, dotted delay.', [
    eq('Low cut', { HPF: [250, 'Hz'], High: [2, 'dB'] }, 'High-pass at 200–300 Hz so the kick stays clear.', { macros: ['HPF', 'High'] }),
    mod('Auto Pan-Tremolo', 'Auto pan', { Depth: [40, '%'] }, 'Slow movement between the speakers.', { base: 'Pan Subtle Panning' }),
    delay('Dotted delay', 2, 35, 18, 'Dotted eighths; keep the repeats dark.'),
    verb('Short room', 0.8, 10, 'Depth, not wash.')]);

  /* ----- bass and instruments ----- */
  add(['bass'], 'Solid Bass', 'Even level, harmonics for small speakers, mono at the bottom.', [
    comp('Leveller', -22, 4, 15, 80, 'Even level: 4–6 dB of gain reduction.'),
    sat('Harmonics', 7, 40, 'Until the bass is heard on a phone, then back off a little.'),
    eq('Shape', { HPF: [30, 'Hz'], Low: [1.5, 'dB'], LowFreq: [80, 'Hz'], Mud: [-2, 'dB'], MudFreq: [250, 'Hz'] }, 'Weight at 80 Hz, less at 250 Hz.', { macros: ['Low', 'Mud', 'HPF'] }),
    util('Mono bottom', { BassMono: [120, 'Hz'], Gain: [0, 'dB'] }, 'Mono below 120 Hz.', { macros: ['Gain', 'Width'] })]);
  add(['bass', 'indie'], 'Bass Guitar Amp', 'Amp and cabinet with a compressor in front (Suite).', [
    comp('Finger leveller', -20, 4, 20, 100, '3–5 dB on the loud notes.'),
    d('amp', 'Amp', 'Bass amp', { Gain: [4, ''], Mix: [70, '%'] }, 'Live’s bass amp with some clean signal left in.', { macros: ['Gain', 'Low', 'Mix'], base: 'Bass Roundup' }),
    d('amp', 'Cabinet', '4×10 cabinet', { Mix: [80, '%'] }, 'Takes the fizz off.', { macros: ['Mix', 'Mic'], base: '4x10 Bass Cab' }),
    eq('Fit', { HPF: [40, 'Hz'], Mud: [-2, 'dB'], MudFreq: [200, 'Hz'] }, 'High-pass at 40 Hz, less at 200 Hz.', { macros: ['HPF', 'Mud', 'Low'] })]);
  add(['instr', 'indie'], 'Clean Guitar Space', 'Compression, chorus, dotted delay and a plate.', [
    comp('Sustain', -20, 3, 20, 150, 'Evens out the picking, 3 dB.'),
    chorus('Chorus', 0.6, 30, 'Slow and wide.'),
    delay('Dotted delay', 2, 30, 20, 'Dotted eighths in time with the song.'),
    hybrid('Plate', 'Medium Dark Plate', 18, 'A dark plate behind the guitar.')]);
  add(['instr', 'lead', 'electronic'], 'Wide Trance Lead', 'Bright, wide and in time.', [
    eq('Room for the bass', { HPF: [180, 'Hz'], Presence: [-1.5, 'dB'], PresFreq: [3000, 'Hz'], High: [2, 'dB'] }, 'High-pass at 180 Hz; tame 3 kHz before adding air.', { macros: ['HPF', 'Presence', 'High'] }),
    sat('Density', 4, 50, 'Thickens the lead without distortion.'),
    d('chorus', 'Chorus-Ensemble', 'Ensemble', { Mix: [35, '%'], Width: [140, '%'] }, 'Width from the ensemble mode.', { macros: ['Mix', 'Width'], raw: { Mode: 1 } }),
    delay('Ping-pong delay', 2, 40, 22, 'Dotted eighths from side to side.', { DelayLine_PingPong: 1 }),
    verb('Big hall', 3.5, 18, 'Long, but low enough that the line stays clear.', { set: { PreDly: [40, 'ms'] } })]);
  add(['instr'], 'Warm Keys', 'Tube colour, gentle tremolo and a small hall.', [
    d('sat', 'Dynamic Tube', 'Tube', { Drive: [2, 'dB'], Mix: [45, '%'] }, 'Warm, not distorted.', { macros: ['Drive', 'Mix', 'Tone'] }),
    mod('Auto Pan-Tremolo', 'Tremolo', { Depth: [30, '%'] }, 'Soft eighths, like an old electric piano.', { base: 'Trem Vintage Eights' }),
    d('eq', 'Channel EQ', 'Tone', { Low: [-1.5, 'dB'], High: [2, 'dB'] }, 'Less low end, a little shine.', { macros: ['Low', 'High'] }),
    verb('Small hall', 1.8, 15, 'About 2 s.')]);

  /* ----- effects and sends ----- */
  add(['returns'], 'Reverb Send', 'A filtered long hall for a return track.', [
    eq('Filter before', { HPF: [250, 'Hz'], Tone: [7000, 'Hz'] }, 'High-pass at 250 Hz, low-pass at 7 kHz: the reverb stays out of the way.', { macros: ['HPF', 'Tone'] }),
    d('reverb', 'Reverb', 'Long hall', { Decay: [3.2, 's'], PreDly: [35, 'ms'], Mix: [100, '%'] }, '3 s at 100 % wet; the send sets the amount.', { macros: ['Decay', 'PreDly', 'Size'] }),
    comp('Tame', -28, 3, 5, 200, 'Holds the tail back while the track is loud. For ducking, switch the sidechain on in the device.'),
    util('Wide', { Width: [130, '%'], Gain: [0, 'dB'] }, 'A little wider than the source.', { macros: ['Width', 'Gain'] })]);
  add(['returns', 'dubtechno', 'electronic'], 'Dub Echo Send', 'Filtered echo into a dark reverb – turn the feedback by hand.', [
    echo('Dub echo', { Feedback: [60, '%'], HPF: [350, 'Hz'], Tone: [2500, 'Hz'], Space: [30, '%'], Mix: [100, '%'] }, 'Dotted eighths. Ride the feedback, above 90 % it starts to run away.', { Delay_SyncModeL: 2, Delay_SyncModeR: 2 }),
    mod('Phaser-Flanger', 'Slow phaser', { Rate: [0.1, 'Hz'], Mix: [30, '%'] }, 'Slow movement in the repeats.'),
    d('reverb', 'Reverb', 'Dark room', { Decay: [4, 's'], Mix: [35, '%'] }, 'Long and dark behind the echo.', { macros: ['Mix', 'Decay'] }),
    comp('Catch the feedback', -15, 8, 1, 100, 'Keeps runaway repeats under control.')]);
  add(['mod', 'electronic'], 'Filter Sweep FX', 'A resonant filter with phaser, echo and a safety limiter for build-ups.', [
    filt('Sweep filter', 800, 'Automate the cutoff over 8 or 16 bars.', {}, { Reso: [40, '%'], Drive: [20, '%'] }),
    mod('Phaser-Flanger', 'Phaser', { Rate: [0.25, 'Hz'], Feedback: [40, '%'], Mix: [50, '%'] }, 'More feedback for a sharper sweep.'),
    echo('Tail', { Feedback: [55, '%'], Mix: [25, '%'] }, 'Lets the sweep ring on after the drop.'),
    limit(0, -1, 'Catches resonance peaks.')]);
  add(['mod'], 'Shimmer Pad Space', 'A slow ensemble into a long, shimmering reverb (Suite).', [
    filt('Soften', 6000, 'Low-pass around 6 kHz; open it for the chorus.', {}, { LFO: [10, '%'] }),
    d('chorus', 'Chorus-Ensemble', 'Ensemble', { Mix: [45, '%'], Depth: [60, '%'] }, 'Slow and wide.', { macros: ['Mix', 'Depth'], raw: { Mode: 1 } }),
    hybrid('Shimmer hall', 'Cathedral Huge', 45, 'Very long. Lower the mix when the part gets busy.'),
    util('Width', { Width: [120, '%'] }, 'A little wider; check in mono.', { macros: ['Width', 'Gain'] })]);
  add(['mod', 'hiphop'], 'Dusty Sampler', 'Sample-rate reduction, vinyl noise and a dark filter for loops.', [
    d('crush', 'Redux', 'Old sampler', { Rate: [22000, 'Hz'], Bits: [12, 'bit'], Mix: [80, '%'] }, '12 bit at about 22 kHz, like a late-80s sampler.', { macros: ['Rate', 'Bits', 'Mix'] }),
    d('tape', 'Vinyl Distortion', 'Vinyl', { Drive: [25, '%'], Noise: [15, '%'], Density: [8, ''] }, 'Crackle low enough that you miss it when it is gone.', { macros: ['Drive', 'Noise'] }),
    filt('Dark filter', 5000, 'Low-pass at 4–6 kHz.'),
    glue('Pump', -18, 4, 3, 200, 3, 'A fast attack makes the loop pump.')]);

  /* ----- after racks in Ableton's Core Library: same order of devices, values read from the rack, macros on what
     matters in it. Devices PlugShelf cannot put into a rack yet (Gate, Clipper, Transient Shaper …) are replaced
     or left out. `sig` files the chain under its signal in the list. ----- */
  const lib = (sig, also, name, desc, rack, slots, note = '', live = 12) => {
    add(also, name, desc, slots, `the Ableton Live ${live} Core Library rack “${rack}”, rebuilt as one line of devices${note ? '; ' + note : ''}`);
    Object.assign(CHAIN_TEMPLATES[CHAIN_TEMPLATES.length - 1], { sig, proof: 'doc' });
  };
  const auto = (label, set, macros, tip) => d('tune', 'Auto Shift', label, { Mix: [100, '%'], ...set }, tip, { macros });
  const tube = (label, set, tip) => d('sat', 'Dynamic Tube', label, set, tip, { macros: Object.keys(set).slice(0, 3) });
  const roar = (label, drive, set, tip) => d('sat', 'Roar', label, { Drive: [drive, '%'], Mix: [100, '%'], ...set }, tip, { macros: ['Drive', 'Tone', 'Mix'] });
  const pedal = (label, type, set, tip) => d('dist', 'Pedal', label, set, tip, { macros: ['Drive', 'Mix', 'High'], raw: { Type: type } });
  const amp = (label, type, [gain, low, high, presence, volume], tip) => d('amp', 'Amp', label, { Gain: [gain, ''], Low: [low, ''], High: [high, ''], Presence: [presence, ''], Volume: [volume, ''], Mix: [100, '%'] }, tip, { macros: ['Gain', 'Low', 'High'], raw: { AmpType: type } });
  const cab = (label, type, tip) => d('amp', 'Cabinet', label, { Mix: [100, '%'] }, tip, { macros: ['Mix', 'Mic'], raw: { CabinetType: type } });
  const ott = (label, depth, set, tip) => d('multiband', 'Multiband Dynamics', label, { Depth: [depth, '%'], ...set }, tip, { macros: ['Depth', 'Output'], base: 'OTT' });
  /** Three bands: thresholds in dB and ratios (2 = 2:1) for low, mid, high; nothing is lifted from below. */
  const three = (label, depth, th, ratio, set, tip, macros = ['Depth', 'Low', 'High'], up = null) => {
    const raw = {};
    ['Low', 'Mid', 'High'].forEach((b, i) => { raw['AboveThreshold' + b] = th[i]; raw['AboveRatio' + b] = -(1 - 1 / ratio[i]); raw['BelowThreshold' + b] = up ? up[0] : -80; raw['BelowRatio' + b] = up ? up[1] : 0; });
    return d('multiband', 'Multiband Dynamics', label, { Depth: [depth, '%'], ...set }, tip, { macros, raw });
  };
  const wide = (label, width, tip, set = {}) => util(label, { Width: [width, '%'], ...set }, tip, { macros: ['Width', 'Gain'] });

  // vocals
  lib('vox.lead', ['vocals', 'pop'], 'Full Vocal Strip', 'Everything a lead vocal needs in one rack: tuning, clean-up, two compressors, a tilt towards the highs, three-band control and a reverb.', 'Vocal Strip Complete', [
    auto('Tuning', { Amount: [100, '%'] }, ['Amount', 'Formant'], 'Set the key first. Less amount keeps the natural slides.'),
    eq('Clean-up', { HPF: [180, 'Hz'], Presence: [-6, 'dB'], PresFreq: [4000, 'Hz'], High: [4, 'dB'], HighFreq: [12000, 'Hz'] }, 'High-pass at 180 Hz, 6 dB less at 4 kHz where it bites, air from 12 kHz.', { macros: ['HPF', 'Presence', 'High'] }),
    comp('Leveller', -14, 4, 5, 20, 'Ratio 4:1, attack 5 ms: evens out the phrases.', { set: { Output: [-1.3, 'dB'] } }),
    eq('Tilt', { Low: [-6, 'dB'], LowFreq: [300, 'Hz'], High: [6, 'dB'], HighFreq: [3000, 'Hz'] }, 'Turns the balance towards the highs around 300 Hz and 3 kHz; use both knobs together.', { macros: ['Low', 'High'] }),
    comp('Peak catcher', -21.7, 4, 0.01, 1, 'Attack and release as fast as they go: only the peaks the EQ brought up.'),
    three('Three-band control', 53, [-32, -21, -28], [4, 4, 4], { Output: [2, 'dB'] }, 'Half depth, 4:1 in all bands: a steady tone from quiet to loud.', ['Depth', 'Output']),
    verb('Vocal reverb', 2.5, 26, '2.5 s with 20 ms of pre-delay. Less mix in a dense song.', { set: { PreDly: [20, 'ms'] } }),
    comp('Glue', -24, 4, 0.08, 54, 'Compresses voice and reverb together, mixed in at 26 %.', { set: { Mix: [26, '%'], Output: [-8, 'dB'] }, macros: ['Thresh', 'Mix'] })]);
  lib('vox.lead', ['vocals', 'electronic', 'pop'], 'Airy Electronic Vocal', 'Light tuning, strong three-band levelling and a wide, short space around the voice.', 'Vocal Chain KUCKA Lead', [
    auto('Light tuning', { Amount: [35, '%'] }, ['Amount', 'Formant'], 'Only 35 %: holds the note without the robot effect.'),
    eq('Air', { HPF: [65, 'Hz'], High: [3, 'dB'], HighFreq: [5000, 'Hz'] }, 'High-pass at 65 Hz, 3 dB more from 5 kHz.', { macros: ['HPF', 'High'] }),
    three('Dense levelling', 100, [-60, -30, -53], [21, 9, 6], {}, 'Very low thresholds: all three bands work all the time. Pull the depth back if the voice gets flat.', ['Depth', 'High']),
    comp('Up front', -30, 4.7, 1, 30, 'Another 4.7:1 with 12 dB of make-up: the voice stays in your face.', { set: { Output: [12, 'dB'] }, macros: ['Thresh', 'Output'] }),
    chorus('Chorus width', 0.9, 25, 'A quarter of chorus for width.'),
    d('reverb', 'Hybrid Reverb', 'Wide short space', { Mix: [18, '%'], Size: [48, '%'], Blend: [71, '%'], Width: [141, '%'] }, 'Under a second and wider than the voice.', { macros: ['Mix', 'Size', 'Width'] }),
    echo('Echo', { Feedback: [16, '%'], Mix: [8, '%'], Tone: [5000, 'Hz'] }, 'Bring it up at the ends of lines.')], 'the echo, off in the original, starts at 8 %', 13);
  lib('vox.lead', ['vocals', 'mod', 'electronic'], 'Textural Pitch Vocal', 'Hard-tuned voice dissolved in phaser, chorus and echo – more an instrument than a singer.', 'Vocal Pitch Textural', [
    auto('Hard tuning', { Amount: [100, '%'] }, ['Amount', 'Formant'], 'Full amount; move the formant for a smaller or bigger voice.'),
    mod('Phaser-Flanger', 'Slow phaser', { Mix: [44, '%'], Feedback: [33, '%'], Rate: [0.2, 'Hz'], Depth: [100, '%'] }, 'One turn takes 5 seconds.', { macros: ['Mix', 'Feedback'] }),
    chorus('Deep chorus', 0.31, 58, 'Full depth, slow.', {}),
    echo('Washed echo', { Mix: [88, '%'], Feedback: [18, '%'], Tone: [2900, 'Hz'], HPF: [200, 'Hz'] }, 'Almost only echo, band-limited from 200 Hz to 3 kHz. Less mix brings the words back.'),
    ott('Bring up the detail', 37, { Time: [10, '%'] }, 'Upward and downward compression with very short times pulls the tails up.')], '', 13);
  lib('vox.lead', ['vocals'], 'Speech and Vocal Clarity', 'For spoken word and quiet singers: a compressor only on the mids, two gentle ones in a row, then body and shine.', 'Voice Enhancer', [
    d('multiband', 'Multiband Dynamics', 'Mids only', { Low: [2, 'dB'], LowSplit: [3000, 'Hz'], Depth: [100, '%'] }, 'Works only above 3 kHz, where consonants jump out; the part below is lifted by 2 dB.', { macros: ['Depth', 'Low'], raw: { AboveThresholdLow: 0, AboveRatioLow: 0, AboveThresholdMid: -12, AboveRatioMid: -0.84, AboveThresholdHigh: 0, AboveRatioHigh: 0, BelowRatioLow: 0, BelowRatioMid: 0, BelowRatioHigh: 0 } }),
    comp('Fast level', -13.5, 5.5, 4, 40, 'Ratio 5.5:1, attack 4 ms: catches loud syllables.'),
    comp('Slow level', -12.8, 3.8, 40, 100, 'Attack 40 ms: evens out whole sentences.'),
    eq('Body and shine', { Mud: [2, 'dB'], MudFreq: [250, 'Hz'], Presence: [-2, 'dB'], PresFreq: [1900, 'Hz'], High: [2.9, 'dB'], HighFreq: [8000, 'Hz'] }, '2 dB of body at 250 Hz, less at 1.9 kHz, a shelf from 8 kHz.', { macros: ['Mud', 'Presence', 'High'] })]);

  // drums
  lib('drm.bus', ['drums', 'electronic'], 'Dense Drum Shaper', 'Fast peak control, a hint of upward compression, punch and colour in a row.', 'Drums Shaper', [
    comp('Peak control', -9, 4.8, 0.055, 2, 'Very fast in and out: shaves the hits without pumping.', { set: { Output: [-3, 'dB'] }, macros: ['Thresh', 'Ratio'] }),
    ott('A touch of OTT', 3, {}, 'Only 3 %! That already lifts tails and room. Above 10 % it gets obvious.'),
    drum('Punch', { Transients: [17, '%'], Tone: [9200, 'Hz'], Output: [-1.5, 'dB'] }, 'Transients up a little; the tone knob softens the top.'),
    three('Hold the ends', 100, [-22, -20, -22], [1.8, 1, 1.8], { LowSplit: [98, 'Hz'] }, 'Gentle 1.8:1 below 100 Hz and on top, the mids stay free.', ['Low', 'High']),
    roar('Colour', 13, { Tone: [-15, '%'], Output: [-4.3, 'dB'] }, 'Low drive, slightly dark. Match the level with the output.'),
    util('Level', { Gain: [-0.7, 'dB'], Width: [100, '%'] }, 'Compare with the chain off at the same level.', { macros: ['Gain', 'Width'] })], 'its reverb is left out', 13);
  lib('drm.bus', ['drums', 'hiphop'], 'Hyped Drum Loop', 'Makes a flat loop big: crunch and boom, a smile curve, a tiny room, a little width and a limiter.', 'Drums Extra', [
    d('transient', 'Drum Buss', 'Crunch and boom', { Drive: [43, '%'], Crunch: [45, '%'], Boom: [27, '%'], Transients: [-40, '%'], Output: [-4, 'dB'] }, 'Transients down 40 % on purpose: the drive fills the tails instead.', { macros: ['Drive', 'Crunch', 'Boom', 'Transients'], raw: { DriveType: 2 } }),
    eq('Smile', { HPF: [17, 'Hz'], Presence: [2.4, 'dB'], PresFreq: [1470, 'Hz'], High: [2.4, 'dB'], HighFreq: [8250, 'Hz'] }, '2.4 dB at 1.5 kHz for the snare and as much from 8 kHz.', { macros: ['Presence', 'High'] }),
    sat('Density', 4.6, 100, 'Rounds the peaks before the room.'),
    verb('Tiny room', 0.57, 8, 'Half a second, with a pre-delay of 67 ms that acts like a short slap.', { set: { PreDly: [67, 'ms'], Size: [1, ''] } }),
    wide('Width', 113, 'A little wider; check the kick in mono.'),
    comp('Glue', -12, 2.3, 16.6, 50, 'Ratio 2.3:1 with a slow attack: 2–3 dB.'),
    limit(3.3, -0.3, 'Gain for loudness, 1–3 dB of gain reduction.')]);
  lib('drm.snare', ['drums'], 'Snare Channel', 'Snap, a fat body around 200 Hz, hard compression and a short slap.', 'Channel Snare', [
    drum('Snap', { Transients: [57, '%'], Drive: [21, '%'], Crunch: [21, '%'], Output: [1.3, 'dB'] }, 'Transients first: they decide how the snare cuts through.'),
    eq('Body', { Low: [-8, 'dB'], LowFreq: [107, 'Hz'], Mud: [12, 'dB'], MudFreq: [206, 'Hz'], Presence: [1.9, 'dB'], PresFreq: [5050, 'Hz'] }, 'A big boost at 206 Hz – move it to the note of your snare. Less below 100 Hz, crack at 5 kHz.', { macros: ['Mud', 'Low', 'Presence'] }),
    comp('Squeeze', -31, 5.5, 0.01, 12, 'Fast and hard at 80 % mix, about 21 dB of make-up.', { set: { Mix: [80, '%'], Output: [21.5, 'dB'], Knee: [0, 'dB'] }, macros: ['Thresh', 'Mix', 'Output'] }),
    d('delay', 'Delay', 'Short slap', { Mix: [14, '%'], Feedback: [0, '%'], Tone: [1000, 'Hz'] }, 'One dark repeat, no feedback: thickens instead of echoing.', { macros: ['Mix', 'Tone'] }),
    verb('Snare room', 1.2, 8, 'Bring it up for ballads.'),
    limit(0, -3, 'Ceiling at −3 dB leaves room on the drum bus.')], 'the reverb, off in the original, starts at 8 %');
  lib('drm.kick', ['drums', 'electronic'], 'Kick Enhancer', 'Click, a tuned low boost and a firm grip on the sub.', 'Drums Kick Enhancer', [
    drum('Click and boom', { Transients: [20, '%'], Boom: [27, '%'], BoomFreq: [49, 'Hz'], Drive: [7, '%'] }, 'Tune the boom to the kick, 49 Hz is a G.'),
    eq('Make room', { Low: [-8.6, 'dB'], LowFreq: [44, 'Hz'], Mud: [2, 'dB'], MudFreq: [98, 'Hz'], Presence: [-1.4, 'dB'], PresFreq: [516, 'Hz'], High: [-5.3, 'dB'], HighFreq: [11400, 'Hz'] }, 'Less at 44 Hz and on top, 2 dB more at 98 Hz: the punch sits above the sub.', { macros: ['Low', 'Mud', 'High'] }),
    three('Firm grip', 100, [-14, -14, -25], [10.7, 100, 4], { LowSplit: [74, 'Hz'] }, 'Limits each band on its own, so sub and click stay equally loud on every hit.', ['Depth', 'Low', 'High']),
    limit(0, -0.3, 'Only a safety net.')], 'its Transient Shaper is done with Drum Buss', 13);
  lib('drm.bus', ['drums', 'indie'], 'Punch and Crunch Drums', 'Three broad boosts into a glue compressor, attack back up, peaks clipped.', 'Drums Punch & Crunch', [
    eq('Three boosts', { HPF: [38, 'Hz'], Mud: [4.6, 'dB'], MudFreq: [70, 'Hz'], Presence: [4.1, 'dB'], PresFreq: [1980, 'Hz'], High: [4.4, 'dB'], HighFreq: [8000, 'Hz'] }, 'More than 4 dB each at 70 Hz, 2 kHz and 8 kHz – the compressor behind it evens that out.', { macros: ['Mud', 'Presence', 'High'] }),
    glue('Hard glue', -26, 2, 10, 200, 5.7, 'Ratio 2:1 but a very low threshold: 5 dB and more.'),
    drum('Attack back', { Transients: [35, '%'], Mix: [100, '%'] }, 'Returns the stick sound the compressor took away.'),
    clip('Peak clip', 1, 'Cuts the tallest peaks. More drive for more crunch.')], 'its Transient Shaper and Clipper are done with Drum Buss and Saturator', 13);
  lib('drm.bus', ['drums', 'indie'], 'Dry Studio Drums', 'Tight and natural: less attack and ring, a flat EQ ready for tone, slow glue.', 'Drums Studio', [
    drum('Damp', { Transients: [-48, '%'], Mix: [53, '%'] }, 'Transients down, half mixed in: brings the drums closer together.'),
    eq('Tone', { Low: [0, 'dB'], LowFreq: [85, 'Hz'], High: [0, 'dB'], HighFreq: [2850, 'Hz'] }, 'Starts flat: weight at 85 Hz, sticks and cymbals from 2.9 kHz.', { macros: ['Low', 'High'] }),
    glue('Soft glue', -7, 2, 10, 200, 2.8, 'High threshold: only the loud hits, 1–2 dB.'),
    verb('Short room', 0.2, 5, 'Barely there; more mix for a live room.')], 'the reverb, off in the original, starts at 5 %');
  lib('drm.perc', ['perc'], 'Snappy Percussion', 'Slow compression, strong transients and a little echo and room for congas, claps and loops.', 'Percussion Effects Basic', [
    comp('Let the hit through', -10, 3.7, 45, 113, 'Attack 45 ms: the hit passes, the ring is held.', { set: { Output: [1.8, 'dB'] } }),
    eq('Lift', { HPF: [80, 'Hz'], High: [1.2, 'dB'], HighFreq: [2500, 'Hz'] }, 'A gentle shelf from 2.5 kHz.', { macros: ['HPF', 'High'] }),
    echo('Groove echo', { Mix: [5, '%'], Feedback: [22, '%'], HPF: [200, 'Hz'], Noise: [9, '%'] }, 'Very low: felt more than heard.'),
    drum('Snap', { Transients: [81, '%'], Drive: [0, '%'] }, 'A strong lift of the attack, after the echo on purpose.'),
    verb('Room', 1.2, 20, 'About a second.'),
    limit(0, -3, 'The transients are tall now – catch them here.')]);

  // bass
  lib('bas.syn', ['bass', 'electronic'], 'Bass Shaper', 'Two stages of colour, a fast limiter-like compressor and a mono sum: a synth bass that holds its place.', 'Bass Shaper Channel Strip', [
    eq('Weight and lid', { Low: [1, 'dB'], LowFreq: [60, 'Hz'], Tone: [2500, 'Hz'] }, '1 dB at 60 Hz, low-pass at 2.5 kHz. Open it for more bite.', { macros: ['Low', 'Tone'] }),
    roar('Growl', 20, { Tone: [-12, '%'], Output: [-7.4, 'dB'] }, 'Harmonics for small speakers; the output is already pulled down.'),
    tube('Tube', { Drive: [2.5, 'dB'], Tone: [37, '%'], Mix: [100, '%'] }, 'A second, softer stage on top.'),
    comp('Hold', -12.5, 8, 0.15, 3, 'Ratio 8:1 and very fast: a constant level.', { set: { Output: [-5.7, 'dB'], Knee: [0.8, 'dB'] } }),
    ott('A touch of OTT', 2, {}, 'Only 2 %: brings the upper harmonics forward.'),
    wide('Mono', 0, 'Width at 0: fully mono. Open it only for basses with a separate sub.')], '', 13);
  lib('bas.gtr', ['bass', 'indie'], 'Chorus Bass DI', 'Direct bass with a big, wide chorus – post-punk and new wave.', 'Bass Amp-DI Chorus', [
    comp('Finger control', -13.3, 4.8, 25, 50, 'Attack 25 ms keeps the pluck.', { set: { Output: [2, 'dB'], Knee: [3, 'dB'] } }),
    eq('Amp-like curve', { HPF: [35, 'Hz'], Low: [6, 'dB'], LowFreq: [71, 'Hz'], Mud: [3, 'dB'], MudFreq: [284, 'Hz'], Presence: [-3.4, 'dB'], PresFreq: [1700, 'Hz'], High: [3, 'dB'] }, 'Low end and 284 Hz up, 1.7 kHz down, some string noise on top.', { macros: ['Low', 'Mud', 'Presence'] }),
    d('chorus', 'Chorus-Ensemble', 'Big chorus', { Mix: [73, '%'], Depth: [50, '%'], Rate: [0.9, 'Hz'] }, 'Loud and proud. For more low end reduce the mix.', { macros: ['Mix', 'Depth', 'Rate'] }),
    util('Mono bottom', { BassMono: [120, 'Hz'], Width: [100, '%'] }, 'Keeps the chorus out of the sub: mono below 120 Hz.', { macros: ['Gain', 'Width'] })], '', 13);

  // guitars
  lib('ins.egt', ['instr', 'indie'], 'Smooth Blues Amp', 'A warm, singing amp at the edge of breaking up, with a small space.', 'Guitar Amp Smooth', [
    eq('Pedalboard filter', { HPF: [50, 'Hz'], Mud: [-3, 'dB'], MudFreq: [500, 'Hz'], Tone: [16000, 'Hz'] }, 'High-pass at 50 Hz, 3 dB less at 500 Hz against a boxy tone.', { macros: ['HPF', 'Mud'] }),
    tube('Tube push', { Drive: [3, 'dB'], Tone: [0, '%'], Mix: [100, '%'] }, 'Pushes the amp a little; back off for cleaner chords.'),
    roar('Soft clip', 10, {}, 'Only 10 % of drive – adds sustain.'),
    amp('Blues amp', 2, [8, 5, 5, 4, 5], 'Gain 8: clean when you play softly, breaking up when you dig in.'),
    d('reverb', 'Hybrid Reverb', 'Small space', { Mix: [12, '%'], Size: [50, '%'] }, 'Low in the mix.', { macros: ['Mix', 'Size'] }),
    cab('1×12 cabinet', 0, 'The microphone position changes the tone more than any EQ.')], 'the chorus and tremolo that are off in it are left out', 13);
  lib('ins.egt', ['instr'], 'Jazz Chorus Clean', 'Glassy clean amp with the famous wide chorus.', 'Basic Stereo Chorus Jazz Amp', [
    comp('Even picking', -44, 1.3, 4, 50, 'A very low threshold with only 1.3:1: always on, never heard.', { set: { Output: [12, 'dB'] } }),
    amp('Clean amp', 0, [5.7, 6.6, 7.2, 5.2, 8.2], 'Clean with plenty of treble; the level comes from the volume, not the gain.'),
    d('chorus', 'Chorus-Ensemble', 'Stereo chorus', { Mix: [100, '%'], Depth: [30, '%'], Rate: [0.98, 'Hz'], Width: [50, '%'] }, 'Fully wet at 30 % depth – that is the sound.', { macros: ['Mix', 'Depth', 'Rate'] }),
    d('reverb', 'Hybrid Reverb', 'Wide reverb', { Mix: [30, '%'], Size: [75, '%'], Blend: [100, '%'], Width: [151, '%'] }, 'Big and wide behind the amp.', { macros: ['Mix', 'Size', 'Width'] }),
    cab('2×12 cabinet', 1, 'Mic position for more or less bite.'),
    limit(0, -0.3, 'Safety for hard strumming.')], 'its gate is left out');
  lib('ins.egt', ['instr', 'indie'], 'Thick Rock Guitar', 'A dark, thick rhythm tone: pedal into a rock amp, weight from Drum Buss, a short echo.', 'Thick Trick', [
    pedal('Distortion pedal', 1, { Drive: [35, '%'], Mix: [54, '%'], Low: [-76, '%'], High: [-75, '%'], Output: [5.7, 'dB'] }, 'Bass and treble far down: only thick mids hit the amp.'),
    amp('Rock amp', 3, [5, 2.4, 0.7, 6.9, 5.7], 'Treble almost off, presence up. Turn the treble up if the mix hides the guitar.'),
    d('transient', 'Drum Buss', 'Weight', { Drive: [24, '%'], Boom: [10, '%'], Crunch: [13, '%'], Transients: [13, '%'], Tone: [3160, 'Hz'] }, 'Made for drums, great on guitar: thump on palm mutes.', { macros: ['Drive', 'Boom', 'Tone'], raw: { DriveType: 1 } }),
    echo('Short echo', { Mix: [13, '%'], Feedback: [8, '%'], Mod: [16, '%'], Wow: [14, '%'], Tone: [3160, 'Hz'] }, 'One soft, slightly wobbling repeat.'),
    cab('4×10 cabinet', 4, 'A bass cabinet for even more low mids.'),
    limit(0, -0.3, 'Catches the thump.')], 'its gate is left out');
  lib('ins.egt', ['instr', 'indie'], 'Tweed Crunch Amp', 'Classic crunch: a light pedal into a boosted amp and a 4×12.', 'Basic Tolex Crunch Guitar Amp', [
    pedal('Light pedal', 2, { Drive: [19, '%'], Mix: [40, '%'], Low: [-54, '%'], High: [24, '%'], Output: [1.6, 'dB'] }, 'Tightens the low end before the amp.'),
    drum('Edge', { Drive: [12, '%'], Transients: [10, '%'], Mix: [14, '%'] }, 'A dash of pick attack, only 14 % mixed in.'),
    amp('Boosted amp', 1, [6, 6, 5.4, 6, 6.7], 'All around the middle. The gain decides between crunch and lead.'),
    cab('4×12 cabinet', 2, 'Close and dry; add your own room.')], 'its gate is left out');
  lib('ins.egt', ['instr', 'lead'], 'Echo Lead Guitar', 'Echo in front of a lead amp, so the repeats distort and blur into the notes.', 'Frontal Lobe', [
    pedal('Clean boost', 0, { Drive: [5, '%'], Mix: [28, '%'], Low: [-55, '%'], High: [48, '%'] }, 'Hardly any drive, more treble: focus for the lead.'),
    echo('Echo before the amp', { Mix: [27, '%'], Feedback: [24, '%'], Mod: [18, '%'], Wow: [38, '%'], Tone: [5700, 'Hz'] }, 'Because it comes before the amp, more mix also means more distortion.'),
    amp('Lead amp', 4, [4.8, 2.4, 3.5, 9.9, 9.5], 'Moderate gain, presence almost full.'),
    cab('4×10 cabinet', 3, 'Mic position for smoother or sharper leads.')], 'its gate and an unused Drum Buss are left out');
  lib('ins.egt', ['instr', 'indie'], 'Dreamy Amp Space', 'Bluesy amp in deep chorus, delay and a small bright reverb.', 'Dreamy Amp Space', [
    amp('Soft amp', 2, [3.7, 4.3, 4, 3.8, 8.8], 'Low gain, everything mellow.'),
    d('chorus', 'Chorus-Ensemble', 'Deep chorus', { Mix: [68, '%'], Depth: [88, '%'], Rate: [0.58, 'Hz'] }, 'Slow and very deep.', { macros: ['Mix', 'Depth'] }),
    delay('Dotted delay', 2, 33, 31, 'Dotted eighths; loud enough to play with.'),
    d('reverb', 'Hybrid Reverb', 'Bright space', { Mix: [17, '%'], Size: [40, '%'], Blend: [100, '%'] }, 'Short, only the algorithm.', { macros: ['Mix', 'Size'] }),
    glue('Glue', -13, 4, 10, 200, 3.2, 'Binds guitar and effects together, 2–4 dB.')]);
  lib('ins.egt', ['instr', 'mod'], 'Ducked Dream Guitar', 'Compression, then a cloud of echo, phaser and reverb with movement between the speakers.', 'Guitar FX Dreamy Ducker', [
    comp('Even level', -15.5, 4, 1, 30, 'Feeds the effects an even signal.', { set: { Output: [-6.7, 'dB'] } }),
    chorus('Soft chorus', 0.9, 10, 'A little at first – more for the 80s.'),
    echo('Reverberant echo', { Mix: [17, '%'], Feedback: [50, '%'], Space: [36, '%'] }, 'The echo has its own reverb: raise the space for a pad behind the guitar.'),
    mod('Phaser-Flanger', 'Resonant phaser', { Mix: [36, '%'], Feedback: [81, '%'], Rate: [0.2, 'Hz'], Depth: [79, '%'] }, 'Strong feedback sings; lower it for chords.', { macros: ['Mix', 'Feedback'] }),
    verb('Hall', 3.3, 12, '3.3 s with 50 ms of pre-delay.', { set: { PreDly: [50, 'ms'] } }),
    mod('Auto Pan-Tremolo', 'Movement', { Depth: [30, '%'] }, 'Slow drift between the speakers.', { base: 'Pan Subtle Panning' })], 'its Beat Repeat is left out, the reverb starts at 12 %', 13);
  lib('ins.egt', ['instr'], 'Shoreline Pedal Reverb', 'Reverb first, chorus and compression after it – a swelling ambience for clean guitar.', 'Guitar Pedal Reverb Shoreline', [
    d('reverb', 'Hybrid Reverb', 'Pedal reverb', { Mix: [39, '%'], Size: [56, '%'], Blend: [76, '%'] }, 'About 2 s, first in the chain like a pedal.', { macros: ['Mix', 'Size', 'Blend'] }),
    chorus('Shimmering chorus', 0.88, 23, 'Moves the reverb, not just the guitar.'),
    eq('Clear the low end', { HPF: [120, 'Hz'], Presence: [1, 'dB'], PresFreq: [958, 'Hz'], Tone: [18000, 'Hz'] }, 'High-pass at 120 Hz so the reverb does not cover the bass.', { macros: ['HPF', 'Presence', 'Tone'] }),
    comp('Swell', -6, 4, 1, 100, 'Lets the tail rise after each chord, 79 % mix.', { set: { Mix: [79, '%'] }, macros: ['Thresh', 'Mix'] })], '', 13);
  lib('ins.egt', ['instr', 'drums'], 'Chunky Rhythm Crunch', 'Amp first, then drum-style crunch and a pedal behind it: percussive rhythm guitar.', 'Rhythm Chunks', [
    amp('Rock amp', 3, [5.7, 3.7, 3, 8.5, 4], 'Presence high, bass and treble moderate.'),
    d('transient', 'Drum Buss', 'Chunk', { Crunch: [58, '%'], Boom: [43, '%'], BoomFreq: [65, 'Hz'], Drive: [21, '%'], Transients: [-19, '%'] }, 'The boom at 65 Hz adds the thump of a cabinet.', { macros: ['Crunch', 'Boom', 'Transients'], raw: { DriveType: 1 } }),
    eq('Three-band tone', { Low: [0, 'dB'], Presence: [0, 'dB'], High: [0, 'dB'] }, 'Flat to start: take low end out when the bass comes in.', { macros: ['Low', 'Presence', 'High'] }),
    pedal('Pedal last', 0, { Drive: [8, '%'], Mix: [91, '%'], Low: [-24, '%'], High: [40, '%'], Output: [3.5, 'dB'] }, 'Light overdrive after the amp: rough and direct.'),
    limit(0, -0.3, 'Keeps the chunks in line.')], 'its gate is left out, EQ Three is replaced by EQ Eight');

  // synths and effects
  lib('ins.syn', ['instr', 'electronic', 'mod'], 'Moving Synth Bus', 'Filter, wide chorus and pan movement glued into one synth group.', 'Creative Synth Buss', [
    filt('Breathing filter', 9000, 'A slow LFO opens and closes the top.', {}, { LFO: [15, '%'] }),
    d('chorus', 'Chorus-Ensemble', 'Slow ensemble', { Mix: [90, '%'], Depth: [65, '%'], Rate: [0.18, 'Hz'] }, 'Almost fully wet and very slow.', { macros: ['Mix', 'Depth'] }),
    tube('Dark tube', { Drive: [6.4, 'dB'], Tone: [-100, '%'], Mix: [91, '%'] }, 'Warmth with the tone fully dark; open it for leads.'),
    glue('Group glue', -15, 4, 10, 200, 10, 'Strong, but only 63 % mixed in.', { set: { Mix: [63, '%'] }, macros: ['Thresh', 'Mix'] }),
    mod('Auto Pan-Tremolo', 'Drift', { Depth: [35, '%'] }, 'Slow movement between the speakers.', { base: 'Pan Subtle Panning' }),
    limit(0, -0.3, 'Safety for resonances.')]);
  lib('fxi.any', ['mod', 'electronic'], 'Dirty Echo Space', 'A noisy echo that gets distorted, filtered and squeezed.', 'Mid-Side Echo Distort', [
    echo('Noisy echo', { Mix: [42, '%'], Feedback: [35, '%'], Noise: [81, '%'], Space: [10, '%'] }, 'Lots of noise rides on the repeats; turn it down for clean echoes.', {}),
    pedal('Dirt', 1, { Drive: [7, '%'], Mix: [13, '%'], High: [0, '%'] }, 'Little drive, blended in: roughens the repeats.'),
    filt('Close the top', 8000, 'Low-pass; play it like a DJ filter.'),
    glue('Squeeze', -7, 4, 3, 100, 1, 'Pulls the repeats up between the notes.'),
    limit(0, -0.3, 'Holds back long feedback.')], 'its mid/side split is not rebuilt');
  lib('fxi.any', ['mod', 'electronic'], 'Digital Destruction', 'Three kinds of damage in a row: Roar, sample-rate reduction and a folding saturator.', 'Digital Destruction', [
    roar('Overload', 25, {}, 'More drive makes everything after it nastier.'),
    d('crush', 'Redux', 'Fewer samples', { Rate: [9000, 'Hz'], Bits: [8, 'bit'], Mix: [60, '%'] }, 'Sweep the rate slowly for robot tones.', { macros: ['Rate', 'Bits', 'Mix'] }),
    d('sat', 'Saturator', 'Fold', { Drive: [6, 'dB'], Mix: [70, '%'], Output: [-5, 'dB'] }, 'Folds the wave back instead of clipping it.', { macros: ['Drive', 'Mix'], raw: { Type: 5 } }),
    glue('Keep it together', -12, 4, 0.1, 100, 0, 'Evens out the jumps in level.')], 'its knobs start turned down, here they start audible', 13);
  lib('ins.syn', ['mod', 'instr', 'dubtechno'], 'Worn Tape Channel', 'Old tape machine for synths, keys and loops: rounded ends, wobble and crushed harmonics.', 'Vintage Tape Channel', [
    eq('Tape ends', { Mud: [-0.4, 'dB'], MudFreq: [255, 'Hz'], High: [-6, 'dB'], HighFreq: [16000, 'Hz'], Low: [-4, 'dB'], LowFreq: [40, 'Hz'] }, 'Takes the extremes off, like an old machine.', { macros: ['Low', 'High'] }),
    tube('Tape amp', { Drive: [13, 'dB'], Mix: [39, '%'], Tone: [100, '%'] }, 'A lot of drive, 39 % mixed in.'),
    echo('Wobble', { Wow: [100, '%'], Mix: [15, '%'], Feedback: [0, '%'] }, 'The echo is only there for its wobble; more mix, more seasick.', {}),
    glue('Squash in parallel', -37, 4, 3, 200, 18, 'Flattened completely, 28 % mixed in.', { set: { Mix: [28, '%'] }, macros: ['Thresh', 'Mix'] }),
    sat('Hot harmonics', 21, 10, 'Extreme drive, only 10 % of it.', { set: { Drive: [21, 'dB'], Mix: [10, '%'], Output: [-12.9, 'dB'] } }),
    d('dist', 'Overdrive', 'Mid bite', { Drive: [32, '%'], Mix: [22, '%'], Freq: [1800, 'Hz'] }, 'Around 1.8 kHz – move it to where the sound needs an edge.', { macros: ['Drive', 'Mix', 'Freq'] }),
    limit(0, -0.3, 'Safety.')], 'the echo, at 0 in the original, starts at 15 %');

  // mix bus and master
  lib('bus', ['mixbus'], 'Compander Mix Bus', 'Tilts the mix bright, compresses it, and tilts it back: the highs are compressed more, the lows left alone.', 'Mix Compander', [
    eq('Tilt up', { Low: [-12, 'dB'], LowFreq: [600, 'Hz'], High: [12, 'dB'], HighFreq: [600, 'Hz'] }, 'Must mirror “Tilt back” at the end: change both by the same amount.', { macros: ['Low', 'High'] }),
    comp('Fast stage', -21, 2, 0.65, 43, 'Ratio 2:1, hears mostly highs now.', { set: { Knee: [0, 'dB'] } }),
    eq('Tone', { HPF: [20, 'Hz'], Mud: [-4, 'dB'], MudFreq: [160, 'Hz'], Presence: [-2, 'dB'], PresFreq: [2500, 'Hz'] }, 'Less at 160 Hz and 2.5 kHz.', { macros: ['Mud', 'Presence'] }),
    tube('Tube', { Drive: [0, 'dB'], Mix: [69, '%'] }, 'Neutral drive, only its colour.'),
    comp('Peak stage', -21, 8, 0.65, 190, 'Ratio 8:1 with a slow release for what is left.', { set: { Knee: [0, 'dB'] } }),
    glue('Glue', -12, 4, 10, 200, 1.4, '1–3 dB at 69 % mix.', { set: { Mix: [69, '%'] }, macros: ['Thresh', 'Mix'] }),
    eq('Tilt back', { Low: [12, 'dB'], LowFreq: [600, 'Hz'], High: [-12, 'dB'], HighFreq: [600, 'Hz'] }, 'The mirror of the first EQ.', { macros: ['Low', 'High'] }),
    util('Level', { Gain: [-2.7, 'dB'], Width: [100, '%'] }, 'Match the level with the chain off.', { macros: ['Gain', 'Width'] })], 'the tilt is 12 instead of 15 dB', 13);
  lib('bus', ['mixbus'], 'Warm Tilt Mix Bus', 'A soft tilt, a quick compressor and a hold on both ends.', 'Mix Bus Warm', [
    sat('Soft colour', 1, 100, 'Almost nothing: just rounds the peaks.'),
    eq('Tilt', { Low: [-1.8, 'dB'], LowFreq: [650, 'Hz'], High: [1.8, 'dB'], HighFreq: [650, 'Hz'] }, '1.8 dB each way around 650 Hz. Swap the signs for a darker mix.', { macros: ['Low', 'High'] }),
    comp('Peaks', -11, 4.7, 0.045, 65, 'Fast attack: 1–2 dB on the loudest hits.', { set: { Knee: [0.2, 'dB'] } }),
    three('Hold the ends', 100, [-22, -20, -22], [1.8, 1, 1.8], { LowSplit: [98, 'Hz'] }, 'Only the lows below 100 Hz and the highs, 1.8:1.', ['Depth', 'Low', 'High']),
    util('Output', { Gain: [0, 'dB'], Width: [100, '%'] }, 'Match the level.', { macros: ['Gain', 'Width'] })], '', 13);
  lib('mst', ['master', 'electronic'], 'Loudness Maximizer', 'Loud in many small steps: three bands, parallel glue, saturation, clip, limiter.', 'Master Loudness Maximizer', [
    eq('Headroom', { HPF: [29, 'Hz'], Low: [-1.2, 'dB'], LowFreq: [50, 'Hz'], High: [1.2, 'dB'], HighFreq: [3830, 'Hz'] }, 'High-pass at 29 Hz and 1.2 dB less sub make room for level.', { macros: ['HPF', 'Low', 'High'] }),
    three('Three bands', 40, [-34, -28, -37], [3.2, 2, 2], { High: [2, 'dB'], Output: [6, 'dB'], LowSplit: [50, 'Hz'] }, '40 % depth; make-up is already in.', ['Depth', 'Output']),
    glue('Parallel glue', -18.7, 4, 10, 200, 4.5, '40 % mixed in: density without losing the punch.', { set: { Mix: [40, '%'] }, macros: ['Thresh', 'Mix'] }),
    sat('Saturation', 1, 80, '1 dB of drive.'),
    clip('Clip', 1, '1–2 dB off the peaks.'),
    limit(1, -0.3, 'The rest: 1–2 dB. Ceiling −1 dB for streaming.')], 'its Clipper is done with Saturator', 13);
  lib('mst', ['master', 'indie'], 'Meaty Analog Master', 'Weight at 70 Hz, two kinds of saturation around a gentle glue.', 'Master Meaty Analog', [
    eq('Weight and air', { Mud: [2, 'dB'], MudFreq: [70, 'Hz'], High: [1, 'dB'], HighFreq: [8000, 'Hz'] }, '2 dB at 70 Hz, 1 dB from 8 kHz.', { macros: ['Mud', 'High'] }),
    sat('Soft saturation', 1, 50, 'Half mixed in.'),
    glue('Glue', -12, 2, 10, 400, 0.8, 'Ratio 2:1, 1–2 dB.'),
    roar('Meat', 17, { Output: [-2, 'dB'] }, 'The character of the rack. 10–20 %.'),
    limit(1, -0.3, 'Peaks only, 1–2 dB.')], 'its Clipper is left out', 13);
  lib('mst', ['master', 'indie'], 'Vintage Converter Master', 'Saturation at the input, slow glue and the sound of early converters before clip and limiter.', 'Master Vintage', [
    d('sat', 'Saturator', 'Input stage', { Drive: [3, 'dB'], Output: [-3, 'dB'], Mix: [100, '%'] }, 'Drive up, output down by the same amount.', { macros: ['Drive', 'Output'] }),
    eq('Curve', { HPF: [20, 'Hz'], Mud: [-0.5, 'dB'], MudFreq: [700, 'Hz'], High: [0.4, 'dB'], HighFreq: [8000, 'Hz'], Tone: [18000, 'Hz'] }, 'High-pass at 20 Hz, low-pass at 18 kHz, tiny moves between.', { macros: ['Mud', 'High', 'Tone'] }),
    glue('Slow glue', -6, 2, 30, 400, 2.3, 'High threshold: only the loud parts.'),
    d('crush', 'Redux', 'Old converter', { Rate: [40000, 'Hz'], Bits: [16, 'bit'], Mix: [100, '%'] }, '16 bit at 40 kHz. Lower the rate for more age.', { macros: ['Rate', 'Bits'] }),
    clip('Clip', 1, 'Shaves 1 dB.'),
    limit(4, -0.1, 'Gain for loudness, at most 3 dB of gain reduction.')], 'its Clipper is done with Saturator', 13);
  lib('mst', ['master', 'pop'], 'Clean Tilt Master', 'Corrections, a 3 dB tilt, even three-band compression and glue – clear and modern.', 'Master Clean', [
    eq('Corrections', { Mud: [-3, 'dB'], MudFreq: [300, 'Hz'], Presence: [-1.5, 'dB'], PresFreq: [3000, 'Hz'], High: [0.9, 'dB'], HighFreq: [8000, 'Hz'] }, '3 dB less at 300 Hz clears the mix, 1.5 dB less at 3 kHz softens it.', { macros: ['Mud', 'Presence', 'High'] }),
    eq('Tilt', { Low: [-3, 'dB'], LowFreq: [700, 'Hz'], High: [3, 'dB'], HighFreq: [700, 'Hz'] }, 'Turns the whole balance around 700 Hz. Halve it on bright mixes.', { macros: ['Low', 'High'] }),
    three('Even bands', 48, [-24, -24, -24], [2, 2, 2], { LowSplit: [161, 'Hz'] }, '2:1 in all bands at half depth.', ['Depth', 'Low', 'High']),
    glue('Glue', -13, 2, 10, 200, 2.7, '2–3 dB.'),
    limit(4, -0.2, 'Gain until it is loud enough and still clean.')], '', 13);
  lib('mst', ['master', 'experimental'], 'Worn Vinyl Master', 'Turns a mix into an old record: no low end, distortion and crackle.', 'Master Worn Out Vinyl', [
    eq('Small speaker', { HPF: [128, 'Hz'], Presence: [1.6, 'dB'], PresFreq: [2900, 'Hz'], Tone: [14000, 'Hz'] }, 'High-pass at 128 Hz. For intros and breaks raise it further.', { macros: ['HPF', 'Presence', 'Tone'] }),
    d('tape', 'Vinyl Distortion', 'Record', { Drive: [100, '%'], Noise: [50, '%'], Density: [16, ''] }, 'Fully worn. Less noise for a well-kept record.', { macros: ['Drive', 'Noise', 'Density'] }),
    tube('Old amplifier', { Drive: [12, 'dB'], Mix: [10, '%'], Tone: [100, '%'] }, 'Hard drive, 10 % mixed in.'),
    limit(0, -0.3, 'Safety.')]);
  lib('mst', ['master', 'pop', 'indie'], 'Bright and Edgy Master', 'Shine at 8 kHz, light compression and overdriven mids underneath.', 'Master Bright & Edgy', [
    eq('Shine', { Low: [1, 'dB'], LowFreq: [100, 'Hz'], High: [3, 'dB'], HighFreq: [8000, 'Hz'] }, '3 dB from 8 kHz is a lot: compare with a reference.', { macros: ['Low', 'High'] }),
    comp('Light level', -15, 1.5, 10, 100, 'Ratio only 1.5:1.', { set: { Output: [1, 'dB'], Knee: [0, 'dB'] } }),
    d('dist', 'Overdrive', 'Edge', { Drive: [30, '%'], Mix: [12, '%'], Tone: [60, '%'], Freq: [557, 'Hz'] }, 'Overdrive around 560 Hz makes a mix rough and present. 5–20 % mix.', { macros: ['Drive', 'Mix', 'Tone'] }),
    limit(1, -0.3, 'Peaks only.')], 'the overdrive starts at 12 instead of 23 %');
})();
