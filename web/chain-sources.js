'use strict';
/* PlugShelf – what the Chains list sorts by: the signal a chain is made for, and how well it is documented.
   The categories above the chain view mix purpose, genre and origin; the list keeps them apart.
   Rules are tried from the top, the first hit counts; the last entry of a category has no pattern. */

/** Signal sources in the order of a session. `id: name` below each group. */
const CHAIN_SOURCES = [
  { id: 'vox', name: 'Vocals', subs: { lead: 'Lead vocal', rap: 'Rap', bv: 'Backing vocals' } },
  { id: 'drm', name: 'Drums', subs: { kick: 'Kick', snare: 'Snare & clap', hats: 'Hats & shakers', perc: 'Toms & percussion', oh: 'Overheads & rooms', bus: 'Drum bus' } },
  { id: 'bas', name: 'Bass', subs: { gtr: 'Bass guitar', syn: 'Synth bass', sub: '808 & sub', any: 'Any bass' } },
  { id: 'ins', name: 'Instruments', subs: { egt: 'Electric guitar', agt: 'Acoustic guitar', keys: 'Keys & organ', str: 'Strings & brass', syn: 'Synths' } },
  { id: 'fxi', name: 'Creative effects', subs: { any: 'Insert effects', des: 'Transitions & textures' } },
  { id: 'snd', name: 'Sends', subs: { rev: 'Reverb', dly: 'Delay', mod: 'Modulation & width', par: 'Parallel' } },
  { id: 'bus', name: 'Mix bus', subs: {} },
  { id: 'mst', name: 'Master', subs: {} },
  { id: 'syn', name: 'With instrument', subs: { bass: 'Bass sounds', lead: 'Leads', pad: 'Pads, chords & strings', keys: 'Keys & bells', arp: 'Arps & plucks', etc: 'Drums, textures & FX' } },
];

const SOURCE_RULES = {
  vocals: [[/backing/i, 'vox.bv'], [/^(eminem|kendrick|tupac|travis scott|kanye|jay-z|post malone|drake)/i, 'vox.rap'], ['vox.lead']],
  drums: [[/parallel smash/i, 'snd.par'], [/trap 808|808s/i, 'bas.sub'], [/kick|rumble/i, 'drm.kick'], [/snare/i, 'drm.snare'], ['drm.bus']],
  bass: [[/808|sub control|techno rumble|trap/i, 'bas.sub'], [/\bdi\b|amp$|rock|motown|slap|e-bass|reggae|upright|fretless/i, 'bas.gtr'],
    [/^(octave|lo-fi|parallel|bass de-mud|sidechained)/i, 'bas.any'], ['bas.syn']],
  perc: [[/hat/i, 'drm.hats'], [/snare|clap|rimshot/i, 'drm.snare'], ['drm.perc']],
  shakers: [['drm.hats']],
  instr: [[/acoustic/i, 'ins.agt'], [/guitar/i, 'ins.egt'], [/key|piano|rhodes|organ|superstition/i, 'ins.keys'], [/string|brass/i, 'ins.str'], ['ins.syn']],
  lead: [['ins.syn']],
  mod: [['fxi.any']],
  returns: [[/distortion|compression/i, 'snd.par'], [/chorus|width|granular|octave/i, 'snd.mod'], [/^plate|^hall|tape-saturated reverb|swell/i, 'snd.rev'], [/delay|echo|ping-pong|throw|slapback/i, 'snd.dly'], ['snd.rev']],
  mixbus: [['bus']],
  master: [['mst']],
  sounddesign: [['fxi.des']],
  experimental: [['fxi.any']],
  synth: [[/drumazon|electribe|kaoss|texture|sci-fi|yangtze|glitch pad|motion/i, 'syn.etc'], [/bass|acid/i, 'syn.bass'], [/arp\b(?! 2600)|arpeggio|sequence|pluck/i, 'syn.arp'], [/lead|squeal|hook|melody|synth guitar|moog with flanger/i, 'syn.lead'],
    [/rhodes|wurl|piano|b-3|clav|bell keys|vaporwave keys/i, 'syn.keys'], ['syn.pad']],
  stock: [[/master/i, 'mst'], [/mix bus/i, 'bus'], [/rap vocal/i, 'vox.rap'], [/vocal/i, 'vox.lead'], [/kick/i, 'drm.kick'], [/percussion/i, 'drm.perc'], [/drum/i, 'drm.bus'], [/bass guitar/i, 'bas.gtr'], [/bass/i, 'bas.any'],
    [/guitar/i, 'ins.egt'], [/keys/i, 'ins.keys'], [/lead/i, 'ins.syn'], [/reverb send/i, 'snd.rev'], [/echo send/i, 'snd.dly'], ['fxi.any']],
  uad: [[/vocal/i, 'vox.lead'], [/drum/i, 'drm.bus'], [/bass/i, 'bas.gtr'], [/guitar/i, 'ins.egt'], [/keys/i, 'ins.keys'], [/mix bus/i, 'bus'], [/mastering/i, 'mst'], [/reverb/i, 'snd.rev'], [/synth/i, 'ins.syn'], ['fxi.any']],
  // the user's UA Console presets: "<folder>/<engineer> - <source>"
  ua: [[/master/i, 'mst'], [/mix ?bus|2-?bus|\bbus\b/i, 'bus'], [/kick|bass drum/i, 'drm.kick'], [/snare|clap/i, 'drm.snare'], [/hi-?hat|\bhats?\b|shaker/i, 'drm.hats'], [/overhead|\bohs?\b|drums\/.*room/i, 'drm.oh'],
    [/\btoms?\b|percussion|conga|bongo/i, 'drm.perc'], [/^drum/i, 'drm.bus'], [/\brap\b/i, 'vox.rap'], [/\bbg\b|backing|harmon/i, 'vox.bv'], [/voc|vox|voice/i, 'vox.lead'], [/^bass/i, 'bas.gtr'], [/acoustic/i, 'ins.agt'],
    [/synth|energy lead/i, 'ins.syn'], [/^key|piano|organ|wurl|rhodes/i, 'ins.keys'], [/string|brass|horn|violin|cello/i, 'ins.str'], [/guitar|fender|marshall|amp|plexi/i, 'ins.egt'], ['fxi.any']],
};

/** "drm.kick" for a template; "bus" and "mst" have no part after the dot. */
function chainSource(t) {
  if (t.sig) return t.sig;            // newer chains say it themselves
  const rules = t.uaGroup ? SOURCE_RULES.ua : SOURCE_RULES[t.rubric] || [['fxi.any']];
  const text = t.uaGroup ? `${t.uaGroup}/${t.name}` : t.name;
  for (const r of rules) if (r.length === 1 || r[0].test(text)) return r[r.length - 1];
  return 'fxi.any';
}
function sourceName(id) {
  const [g, s] = id.split('.'), group = CHAIN_SOURCES.find(x => x.id === g);
  return !group ? id : s && group.subs[s] ? group.subs[s] : group.name;
}

/** Where a chain comes from, said openly: documented, only claimed by a list, a console preset, or PlugShelf's own. */
const CHAIN_PROOF = {
  doc: ['Documented', 'The signal path is described in the source named with the chain'],
  open: ['Unverified', 'Taken from a list of famous chains; the source named there was not checked, or only partly confirmed'],
  ua: ['UA preset', 'A channel-strip preset of your own UA Console; the order is from the preset, the values are PlugShelf’s'],
  own: ['PlugShelf', 'A PlugShelf template built on common practice'],
};
function chainProof(t) {
  if (t.proof) return t.proof;
  if (t.uaGroup) return 'ua';
  const src = t.src || '';
  if (/not checked|not confirmed/i.test(src)) return 'open';
  if (t.rubric !== 'synth' && (t.also || []).includes('famous')) return src ? 'doc' : 'open';
  return /interview|uaudio\.com|akademie|studiobrootle|crankdat|mymixlab|live 12 advanced/i.test(src) ? 'doc' : 'own';
}

/** Hardware people look for; matched on the names of a chain's modules. */
/** [name, pattern, kind] */
const CHAIN_DEVICES = Object.entries({
  'Compressors': [['Urei 1176', /1176/i], ['Teletronix LA-2A / LA-3A', /la-?[23]a/i], ['Tube-Tech CL 1B', /cl ?1b/i], ['Distressor', /distressor/i], ['dbx 160', /dbx 16\d/i], ['Alesis 3630', /3630/i], ['Fairchild 660 / 670', /fairchild/i], ['Manley Vari-Mu', /vari(able)?-?mu/i], ['Neve 33609 / 2254', /33609|2254/i], ['SSL bus compressor', /ssl.*(bus|comp|buss)/i], ['API 2500', /api 2500/i], ['Shadow Hills', /shadow hills/i]],
  'Preamps & channels': [['Neve 1073 / 1084 preamp', /1073|1084|neve (preamp|console)/i], ['UA 610', /\b610\b/i], ['Avalon VT-737', /avalon|vt-737/i], ['SSL channel', /ssl (4000|channel|eq)/i], ['API EQ / console', /api (550|560|console|vision|pre)/i]],
  'EQs': [['Pultec', /pultec|eqp/i], ['Manley Massive Passive', /massive passive/i], ['Maag EQ4', /maag/i], ['Weiss', /weiss/i], ['Sontec', /sontec/i]],
  'Tape & drive': [['Studer / Ampex tape', /studer|ampex|atr-?102/i], ['Culture Vulture', /culture vulture/i], ['SansAmp', /sansamp/i]],
  'Reverb, delay & pitch': [['Roland Space Echo', /re-201|space echo|galaxy/i], ['Eventide Harmonizer', /h3000|h910|h8000|harmonizer/i], ['Lexicon', /lexicon/i], ['EMT plate', /\bemt\b/i], ['AMS RMX16', /rmx ?16/i]],
  'Software': [['FabFilter', /fabfilter|pro-[qlc]\b/i], ['iZotope Ozone', /ozone/i], ['soothe', /soothe/i]],
}).flatMap(([kind, l]) => l.map(d => [...d, kind]));

/** A name for favourites that survives an update of the Console presets. */
const chainKey = t => (t.uaGroup ? `ua:${t.uaGroup}/${t.name}` : t.id);

if (typeof module !== 'undefined') module.exports = { CHAIN_SOURCES, CHAIN_PROOF, CHAIN_DEVICES, chainSource, sourceName, chainProof, chainKey };
