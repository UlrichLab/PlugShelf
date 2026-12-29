/* PlugShelf – what a chain is for, in one line.
   Most chains say it in their description. Some only name the devices one after the other; there the line is put
   together from the job each module does, in the order of the chain. */

const AIM_JOBS = {
  preamp: [[/\bcs-1\b|channel strip/i, 'EQ and compression'], [/console|desk|\bssl\b|\b88r\b|helios|\bbus\b/i, 'console colour'], [/./, 'preamp colour']],
  comp: [[/\bex-1\b/i, 'EQ and compression'], [/duck/i, 'ducks under the kick'], [/pump/i, 'pumping'], [/listen-mic/i, 'heavy squash'], [/1176|\bfet\b/i, 'fast peak control'], [/la-?[23]a|cl ?1b|opto/i, 'smooth levelling'],
    [/fairchild|\b6[67]0\b|vari(able)?-?mu|ba-?6a/i, 'gentle tube compression'], [/\b160/i, 'punch'], [/2500|33609|\bssl\b|glue|\bbus/i, 'glue'], [/./, 'level control']],
  eq: [[/pultec|eqp/i, 'fuller lows and open highs'], [/air|high boost/i, 'more air'], [/high-?pass|low cut/i, 'less rumble'], [/./, 'tone shaping']],
  dyneq: [[/./, 'fewer resonances']], multiband: [[/./, 'control range by range']],
  limiter: [[/true-?peak/i, 'safe peaks'], [/./, 'loudness']], clipper: [[/./, 'clipped peaks']], gate: [[/./, 'less noise between the notes']], transient: [[/./, 'more attack']], deess: [[/./, 'softer S sounds']],
  sat: [[/./, 'warmth and grit']], tape: [[/vinyl/i, 'vinyl character'], [/./, 'tape warmth']], dist: [[/./, 'distortion']], crush: [[/./, 'old sampler sound']], exciter: [[/./, 'more air']],
  amp: [[/bass/i, 'bass amp tone'], [/./, 'amp tone']],
  reverb: [[/spring/i, 'spring reverb'], [/nonlin/i, 'gated reverb'], [/plate|emt/i, 'plate reverb'], [/hall/i, 'a hall'], [/./, 'reverb']],
  delay: [[/\bdm-1|delay mod/i, 'modulated delay'], [/slap/i, 'slap echo'], [/echo/i, 'echo'], [/./, 'delay']],
  chorus: [[/./, 'chorus']], mod: [[/./, 'movement']], filter: [[/low-?pass/i, 'rolled-off highs'], [/./, 'filter movement']], tune: [[/./, 'pitch correction']], pitch: [[/./, 'thickened by pitch']],
  width: [[/mono/i, 'bass in the middle'], [/./, 'stereo width']], sidechain: [[/./, 'pumping']], glitch: [[/./, 'cut-up effects']], suite: [[/./, 'mastering suite']],
};
const aimBare = t => /→|^UA Console preset/.test(t.desc || '');
/** Where the description talks about something else than what the chain does. */
const AIM_SAID = {
  'Minimal lead vocal': 'Tone, even level, softer S sounds and a little reverb – four modules that almost always work.',
  'M/S & Multiband Mix Bus': 'To mix into: middle and sides, three controlled ranges, width and a bus compressor with a parallel share.',
};

/** One line: what the chain does to the sound. */
function chainAim(t) {
  if (t.urack) return t.aim;
  if (AIM_SAID[t.name]) return AIM_SAID[t.name];
  if (!aimBare(t)) return t.desc || '';
  const jobs = [];
  for (const s of t.slots) { const job = AIM_JOBS[s.role]?.find(([re]) => re.test(s.label))?.[1]; if (job && !jobs.includes(job)) jobs.push(job); }
  return jobs.length ? jobs.join(', ').replace(/^./, c => c.toUpperCase()) + '.' : t.desc;
}
/** The devices and people of the recording, for the open chain; a console preset would only repeat its modules. */
const chainOrigin = t => (aimBare(t) && !/^UA Console preset/.test(t.desc) ? t.desc : '');
