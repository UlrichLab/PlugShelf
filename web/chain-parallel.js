'use strict';
/* PlugShelf – chains with paths side by side. Every path gets the same signal, their outputs are added up, and each
   path has its level on a macro. A path without modules is the untouched signal.
   `paths` on a chain: [{ id, name, gain in dB }]; `path` on a module: '' before the paths, '>' behind them, else the path's id.
   Loaded after all other chain files: the documented chains whose original runs in parallel are laid out here. */
(function () {
  const { D, K } = globalThis.CHAIN_KIT;
  const p = (id, name, gain = 0) => ({ id, name, gain });
  /** Lays an existing chain out in paths; `at`: where each module goes. A blend by the Mix knob becomes the path's level. */
  const split = (id, paths, at, { desc, src, edit = {} } = {}) => {
    const t = CHAIN_TEMPLATES.find(x => x.id === id);
    if (!t || t.slots.length !== at.length) { console.error('PlugShelf: parallel layout does not fit', id); return; }
    t.paths = paths;
    if (desc) t.desc = desc;
    if (src) t.src = t.src.replace(...src);
    t.slots = t.slots.map((s, i) => {
      const o = { ...s, path: at[i], ...edit[i] };
      if (at[i] && at[i] !== '>' && o.set?.Mix) o.set = { ...o.set, Mix: [100, '%'] };
      if (at[i] && at[i] !== '>' && o.macros) o.macros = o.macros.filter(m => m !== 'Mix');
      return o;
    });
  };

  split('int-089', [p('main', 'Insert'), p('fair', 'Fairchild', -7), p('fet', '1176', -10), p('nuke', 'Nuke', -15)], ['', '', '', 'fair', 'fet', 'nuke'], {
    desc: 'Three de-essers and a Distressor on the insert, then five compressors on parallel channels, blended by ear. Here three of the five run next to the insert (Michael Brauer).',
    edit: { 3: { label: 'Fairchild 666', tip: 'Its own colour, 4–6 dB. Blend it in with its level.' }, 4: { label: '1176', tip: '6–8 dB of gain reduction, blended by ear.' }, 5: { label: 'Distressor – “Nuke”', tip: 'The aggressive part: crushed and kept low in the blend.' } } });
  split('int-094', [p('opto', 'LA-2A'), p('fet', '1176'), p('dirt', 'Leveller', -9)], ['', '', '', 'opto', 'fet', 'dirt'], {
    edit: { 3: { tip: 'First channel: levelling, 3–4 dB; match the output.' }, 4: { label: '1176 Blackface', tip: 'Second channel: 5 dB of gain reduction.' }, 5: { label: 'Standard Audio leveller', tip: 'Third channel: warmth and distortion, kept lower.' } } });
  split('int-086', [p('clean', 'Clean'), p('dirt', 'Dirty', -5)], ['dirt', 'dirt', 'dirt', 'dirt', 'dirt'], {
    edit: { 4: { tip: 'Compression and distortion in one: overdrive it. The level of this path says how dirty the voice gets.' } } });
  split('int-040', [p('deep', 'Depth'), p('mids', 'Mids', -4), p('send', 'Warmth', -12)], ['deep', 'deep', 'deep', 'mids', 'send', '>', '>'], {
    desc: 'The same bass on two channels: one for the depth, one squashed for mids and punch, plus a warm overdriven send (Michael Brauer).',
    edit: { 3: { label: 'dbx 160', tip: 'Second channel: punch, 8–10 dB of gain reduction. Take the lows out of it if the low end gets blurred.' }, 4: { tip: 'A send in the original: warm distortion, kept low. A Culture Vulture does the same job.' } } });
  split('int-020', [p('kit', 'Kit'), p('crush', 'Crush', -7)], ['', '', 'crush'], {
    edit: { 2: { tip: 'The whole kit in parallel: very slow attack, very fast release. More of this path in the chorus, less in the verse.' } } });
  split('int-035', [p('di', 'Clean DI'), p('comp', '1176')], ['comp', '>', '>'], { edit: { 0: { label: '1176', tip: 'The compressed copy: harmonics and density, 6–8 dB.' } } });
  split('int-073', [p('plate', 'Plate'), p('hall', 'Hall', -4)], ['plate', 'plate', 'hall', '>', '>'], {
    desc: 'Plate and hall side by side, filtered to the middle, then widened and filtered once more together (TMS).',
    edit: { 0: { tip: 'On a send: fully wet, decay 2.5 s.', macros: ['Decay', 'PreDly'] }, 2: { tip: 'The second colour next to the plate: fully wet, decay 2 s.', macros: ['Decay', 'PreDly'] } } });
  split('int-080', [p('dirt', 'Dirty echo'), p('eighth', '1/8 echo', -7), p('quarter', '1/4 echo', -12)], ['dirt', 'dirt', 'eighth', 'quarter'], {
    edit: { 1: { tip: 'The distorted echo, fully wet on a send; feedback automated per section.' }, 2: { label: '1/8 echo', tip: 'Clean, set to 1/8, fully wet.' }, 3: { label: '1/4 echo', tip: 'Clean, set to 1/4, fully wet.' } } });
  split('int-077', [p('gate', 'Non-linear'), p('room', 'Room', -6), p('tape', 'Tape echo', -8), p('hall', 'Hall', -6)], ['gate', 'room', 'tape', 'hall'], {
    edit: { 0: { tip: 'Gated and short, fully wet.', macros: ['Decay'] }, 1: { tip: 'The basic room of the voice: decay 0.8 s, fully wet.', macros: ['Decay'] }, 2: { tip: 'Short tape echo, few repeats, fully wet.' }, 3: { tip: 'The larger room at the back: decay 2.5 s, fully wet.', macros: ['Decay'] } } });
  split('int-074', [p('env', 'Filter'), p('flange', 'Flanger', -4), p('phase', 'Phaser', -7)], ['env', 'flange', 'phase'], {
    edit: { 1: { tip: 'Slow rate. In the original two copies, panned 50 % left and right.' }, 2: { tip: 'On its own track: slow rate.' } } });
  split('int-075', [p('neve', '33609'), p('fet', '1176', -4)], ['neve', 'fet', '>']);
  split('fam-080', [p('a', 'Bus A'), p('b', 'Bus B'), p('c', 'Bus C', -3), p('d', 'Bus D', -6)], ['a', 'a', 'b', 'b', 'c', 'd'], {
    desc: 'Four parallel stereo buses, split by instruments: Neve 33609 into Pultec for keys, Distressor into Avalon for bass and drums, one tube limiter for guitars and one for backing vocals (Coldplay – Violet Hill). In one rack on the mix bus every path gets the whole mix; the levels set the blend.',
    edit: { 0: { label: 'Neve 33609', tip: 'For keys and backing vocals in the original: 2–3 dB of gain reduction.' }, 1: { label: 'Pultec EQ' }, 2: { label: 'Distressor', tip: 'For bass and drums in the original: 3–5 dB of gain reduction.' }, 3: { label: 'Avalon E55' }, 4: { label: 'Pendulum ES-8', tip: 'Tube limiter, for the guitars in the original: 2–3 dB.' }, 5: { label: 'Stereo tube limiter', tip: 'Extra density, for the backing vocals in the original; keep it low.' } } });
  split('fam-004', [p('main', 'Main'), p('dbx', 'dbx 160', -5)], ['', '', 'dbx'], { edit: { 2: { label: 'dbx 160', tip: 'Squashed hard next to the main voice; its level sets the blend.' } } });
  split('fam-018', [p('main', 'Main'), p('amp', 'SansAmp', -7)], ['', '', 'amp'], { edit: { 2: { label: 'SansAmp PSA-1', tip: 'On its own bus for mid-range grit; its level blends it in.' } } });
  split('fam-046', [p('main', 'Main'), p('amp', 'SansAmp', -5)], ['', '', 'amp'], { edit: { 2: { label: 'SansAmp', tip: 'Next to the dry break; its level blends the dirt in.' } } });
  split('stock-013', [p('dry', 'Dry'), p('crush', 'Crush', -7), p('dirt', 'Dirt', -15)], ['crush', 'dirt', '>', '>'], {
    desc: 'New York style: crushed and dirty copies of the drums underneath the clean ones.',
    edit: { 0: { tip: 'Flattened completely. Its level says how much of it goes under the clean drums.' } } });
  split('pcx-027', [p('dry', 'Dry'), p('crush', 'Crush', -4)], ['crush', '>'], { edit: { 0: { label: '1176 – all buttons', tip: 'All buttons in: crushed. Blend it under the snare with its level.' } } });
  split('mbx-097', [p('dry', 'Mix'), p('crush', 'Crushed', -5)], ['crush'], { edit: { 0: { tip: 'Ratio 4:1, 6–8 dB of gain reduction. Blend it in with its level.' } } });

  split('fam-070', [p('dry', 'Dry'), p('tuned', 'Tuned', -3), p('harm', 'Harmonizer', -5)], ['tuned', 'harm', 'harm'], {
    src: ['here they run in one line', 'here three of them run side by side'],
    edit: { 2: { tip: 'Up to four notes played by MIDI, with a little randomness, fully wet. Most harmonizers need MIDI notes.' } } });

  // the clean lows and the distorted mids really need two paths
  const bass = CHAIN_TEMPLATES.find(t => t.id === 'bsx-073');
  const eq = (label, tip, set, path) => ({ role: 'eq', label, prefer: K.cleanEq, tip, set, macros: Object.keys(set), path });
  // cutting a path to its range is a job for Live's own EQ: any frequency, no latency
  const cut = (label, tip, set, path, range) => ({ role: 'eq', live: 'EQ Eight', label, tip, set, macros: Object.keys(set), exact: true, path, ...(range ? { range } : {}) });
  bass.desc = 'Clean lows and distorted mids, each on its own path.';
  bass.paths = [p('low', 'Lows'), p('grit', 'Grit', -8)];
  bass.slots = [cut('Low path EQ', 'Only the lows: low-pass around 180 Hz. They stay clean and in the middle.', { Tone: [180, 'Hz'] }, 'low', { Tone: [80, 500, 'Hz'] }),
    cut('Grit path EQ', 'Without the lows: high-pass around 180 Hz, so the distortion does not blur them.', { HPF: [180, 'Hz'] }, 'grit', { HPF: [80, 500, 'Hz'] }),
    { role: 'dist', label: 'Distortion', prefer: /decapitator|distort|devil-?loc|saturn|opamp-?21|fuzz/i, tip: 'Plenty of drive: only the mids get it.', set: { Mix: [100, '%'] }, macros: ['Drive', 'Tone'], path: 'grit' },
    { role: 'comp', label: 'Bass compressor', prefer: K.fast, tip: 'Holds both paths together: 3–5 dB of gain reduction.', set: { Ratio: [4, ''] }, macros: ['Thresh', 'Ratio'], path: '>' }];

  CHAIN_TEMPLATES.push(
    { id: 'par-001', rubric: 'drums', also: [], name: 'New York Drums – three paths', desc: 'The clean kit, a crushed copy with lifted ends and a dirty copy of the mids. Built with real paths, so nothing of the clean hits is lost.', src: '',
      paths: [p('dry', 'Dry'), p('crush', 'Crush', -8), p('dirt', 'Dirt', -14)], slots: [
        { role: 'comp', label: 'Crush compressor', prefer: K.fast, tip: 'High ratio, fast attack and release: 10–15 dB of gain reduction.', set: { Ratio: [10, ''], Attack: [1, 'ms'], Thresh: [-30, 'dB'] }, macros: ['Thresh', 'Release'], path: 'crush' },
        { role: 'eq', label: 'Low and high lift', prefer: K.colorEq, tip: 'Low end and high end up after the crush: the known smile.', set: { Low: [3, 'dB'], High: [3, 'dB'] }, macros: ['Low', 'High'], path: 'crush' },
        cut('Mids only', 'High-pass at 250 Hz and low-pass at 6 kHz, so only the mids get dirty.', { HPF: [250, 'Hz'], Tone: [6000, 'Hz'] }, 'dirt'),
        { role: 'dist', label: 'Drive', prefer: /decapitator|distort|devil-?loc|saturn|opamp-?21|fuzz/i, tip: 'A lot of drive. You should miss it when it is gone, not hear it.', set: { Mix: [100, '%'] }, macros: ['Drive', 'Tone'], path: 'dirt' }] },
    { id: 'par-002', rubric: 'vocals', also: [], name: 'Vocal Layers – body, edge and air', desc: 'One voice on three paths: smooth levelling for the body, a fast crushed copy for the edge, and only the top for air.', src: '',
      paths: [p('body', 'Body'), p('edge', 'Edge', -10), p('air', 'Air', -14)], slots: [
        eq('Clean-up EQ', 'High-pass below the voice, a little less mud.', { HPF: [80, 'Hz'] }, ''),
        { role: 'deess', label: 'De-esser', prefer: K.deess, tip: 'Before the split, or the edge and air paths bring every “s” forward: 2–4 dB.', macros: ['Thresh', 'Freq'], path: '' },
        { role: 'comp', label: 'Opto compressor', prefer: K.opto, tip: 'Slow and smooth, 3–5 dB of gain reduction; match the output.', macros: ['Thresh', 'Output'], path: 'body' },
        { role: 'comp', label: 'Fast compressor', prefer: K.fast, tip: 'High ratio, fast release, 8–12 dB: every syllable stays in front.', set: { Ratio: [8, ''], Thresh: [-28, 'dB'] }, macros: ['Thresh'], path: 'edge' },
        { role: 'sat', label: 'Saturation', prefer: K.sat, tip: 'Some drive for bite on small speakers.', set: { Mix: [100, '%'] }, macros: ['Drive'], path: 'edge' },
        cut('Air only', 'High-pass around 6 kHz: only breath and shine pass.', { HPF: [6000, 'Hz'] }, 'air', { HPF: [2000, 12000, 'Hz'] }),
        { role: 'exciter', label: 'Exciter', prefer: /exciter|fresh ?air|aural|vitamin|spectre/i, tip: 'New harmonics above the voice: moderate amount.', set: { Amount: [30, '%'], Mix: [100, '%'] }, macros: ['Amount'], path: 'air' }] },
    { id: 'par-003', rubric: 'lead', also: ['instr'], name: 'Centre, Width and Space', desc: 'The dry sound stays firm in the middle; width and space come from their own paths and never wash it out.', src: '',
      paths: [p('dry', 'Centre'), p('wide', 'Width', -6), p('space', 'Space', -10)], slots: [
        { role: 'chorus', label: 'Widener', prefer: /microshift|dimension|chorus|doubler/i, tip: 'Fully wet: only the wide copy, the dry sound has its own path.', set: { Mix: [100, '%'] }, macros: ['Depth', 'Rate'], path: 'wide' },
        { role: 'delay', label: 'Echo', prefer: K.delay, tip: 'Fully wet, 1/8 dotted, few repeats; it feeds the reverb.', set: { Mix: [100, '%'], Feedback: [25, '%'] }, macros: ['Feedback', 'Time'], path: 'space' },
        { role: 'reverb', label: 'Hall', prefer: K.hall, tip: 'Half wet, so echo and hall both stay audible: decay 2.5 s.', set: { Mix: [50, '%'], Decay: [2.5, 's'] }, macros: ['Decay', 'Mix'], path: 'space' }] });
})();
