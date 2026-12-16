'use strict';
/* PlugShelf – chains made of Live's own devices only, so they work without any extra plugin.
   Every slot names the Live device it means (`live`). "Roll plugins" swaps it for another Live device of
   the same kind (STOCK_ROLES). `set` holds the starting values, `raw` switches inside the device (by their
   element in the preset), `base` one of Live's own presets to start from.
   Three of them follow well-known Ableton racks (see `src`), rebuilt with devices and settings of our own. */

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
})();
