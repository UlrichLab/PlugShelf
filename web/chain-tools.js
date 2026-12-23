'use strict';
/* PlugShelf – tool racks for buses and masters: middle and sides separately, three controlled frequency ranges, width, mono bass,
   level and a mono check on 16 macros. Every knob only covers a useful stretch, because moves of 0.5–2 dB are the rule here.
   `exact`: only the knobs named in `macros` and `set` go on the rack. `range`: the stretch a macro covers. */
(function () {
  const live = (role, device, label, set, macros, tip, more = {}) => ({ role, live: device, label, set, macros, tip, exact: true, ...more });
  const plug = (role, label, device, prefer, set, macros, tip, more = {}) => ({ role, label, device, prefer, set, macros, tip, exact: true, ...more });
  const EQ_MACROS = ['Side Low Cut', 'Side Presence', 'Side Air', 'Mid Low', 'Mid Mud', 'Mid Presence'];
  const EQ_TIP = 'Sides: cut below about 100 Hz, open the air by 0.5–1 dB. Middle: less at 300 Hz clears the mud, 3 kHz brings the voice forward. All gains move ±3 dB.';

  const msEq = () => plug('eq', 'FabFilter Pro-Q – mid/side', /pro-?q ?[2-9]/i, /bx_digital v3(?! mix)|weiss eq/i, { 'Side Low Cut': [100, 'Hz'] }, EQ_MACROS, EQ_TIP);
  const bands = () => plug('multiband', 'FabFilter Pro-MB – three ranges', /pro-?mb/i, /ds5|multiband/i,
    { 'Low Ctrl': [-2, 'dB'], 'LowMid Ctrl': [-1, 'dB'], 'Harsh Ctrl': [-1, 'dB'], Thresh: [-24, 'dB'], Mix: [100, '%'] }, ['Low Ctrl', 'LowMid Ctrl', 'Harsh Ctrl', 'Thresh', 'Mix'],
    'Below 120 Hz, 120–500 Hz and 2–6 kHz. Turn the threshold down until the bands just move on the loud parts; each range says how far a band may turn down.', { range: { Mix: [0, 100, '%'] } });
  const width = () => live('width', 'Utility', 'Width & mono bass', { Width: [100, '%'], BassMono: [100, 'Hz'] }, ['Width', 'BassMono'],
    'Everything below 100 Hz in mono. Width from 70 to 130 %: go up slowly and use the mono check.', { range: { Width: [70, 130, '%'], BassMono: [50, 200, 'Hz'] } });
  const check = () => live('width', 'Utility', 'Mono check', {}, ['Mono Check'], 'Last macro: right half = mono. If something disappears, the sides are too loud or out of phase. Switch it off again.');
  const meter = () => ({ role: 'meter', label: 'bx_meter', device: /bx_meter/i, prefer: /span|metric ?ab|vision/i, exact: true, tip: 'Switch it to M/S to see middle and sides, and solo one of them by ear.' });

  CHAIN_TEMPLATES.push(
    { id: 'ms-001', rubric: 'master', also: ['mixbus'], name: 'M/S & Multiband Master', desc: 'A complete tool for the last steps: middle and sides, three controlled ranges, width, mono bass, limiter and a mono check on 16 macros.', src: '', slots: [
      msEq(), bands(), width(),
      plug('limiter', 'FabFilter Pro-L 2', /pro-?l ?2/i, /pro-?l|limit|maximi/i, { Gain: [0, 'dB'], Ceiling: [-1, 'dB'] }, ['Gain', 'Ceiling'], 'Turn up the gain until the limiter takes 1–3 dB on the peaks, ceiling −1 dB.', { range: { Gain: [0, 12, 'dB'], Ceiling: [-3, 0, 'dB'] } }),
      check(), meter()] },
    { id: 'ms-002', rubric: 'mixbus', also: ['master'], name: 'M/S & Multiband Mix Bus', desc: 'The same tool to mix into: a bus compressor with a parallel share instead of the limiter.', src: '', slots: [
      msEq(),
      plug('comp', 'Bus compressor', /pro-?c ?[23]/i, /bus|glue|vca/i, { Thresh: [-14, 'dB'], Ratio: [2, ''], Attack: [30, 'ms'], Mix: [100, '%'] }, ['Thresh', 'Mix'], 'Ratio 2:1, attack 30 ms, 1–2 dB of glue. Mix below 100 % keeps the punch.', { range: { Mix: [0, 100, '%'] } }),
      bands(), width(), check(), meter()] },
    { id: 'ms-003', rubric: 'stock', also: ['master', 'mixbus'], name: 'M/S & Multiband Master (Live devices)', desc: 'Middle and sides, three ranges, width, mono bass, limiter and mono check – without any extra plugin.', src: '', slots: [
      live('eq', 'EQ Eight', 'Mid/side EQ', { 'Side Low Cut': [100, 'Hz'] }, EQ_MACROS, EQ_TIP),
      live('multiband', 'Multiband Dynamics', 'Three ranges', { LowThresh: [-20, 'dB'], MidThresh: [-18, 'dB'], HighThresh: [-24, 'dB'], LowRatio: [2, ''], MidRatio: [1.5, ''], HighRatio: [2, ''], LowSplit: [120, 'Hz'], HighSplit: [4000, 'Hz'], Depth: [100, '%'], Output: [0, 'dB'] },
        ['LowThresh', 'MidThresh', 'HighThresh', 'Depth', 'Output'], 'Below 120 Hz, the middle, and above 4 kHz. Lower a threshold until its band turns down by 1–2 dB; depth scales all three.', { range: { LowThresh: [-40, 0, 'dB'], MidThresh: [-40, 0, 'dB'], HighThresh: [-40, 0, 'dB'], Output: [-6, 6, 'dB'] } }),
      width(),
      live('limiter', 'Limiter', 'Limiter', { Gain: [0, 'dB'], Ceiling: [-1, 'dB'] }, ['Gain', 'Ceiling'], 'Turn up the gain until the limiter takes 1–3 dB on the peaks, ceiling −1 dB.', { range: { Gain: [0, 12, 'dB'], Ceiling: [-3, 0, 'dB'] } }),
      check()] },
  );
})();
