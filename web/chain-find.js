'use strict';
/* PlugShelf – find a chain by describing it, in English or German: “warm lead vocal with a bit of tape”, “fette Techno-Kick ohne Hall”.
   Works on this Mac alone, from the chains' names, notes, modules and categories. Nothing is sent anywhere. */

/** What people say → what a chain has. [pattern, what it means, label]. Means: genre, for (one of), role (a module), text (in name, note or modules), src (a signal source), only. */
const FIND_WORDS = [
  // what it is for
  [/\b(lead ?)?(vocals?|vox|voice|sing(er|ing)?|gesang|stimmen?|vocalist)\b|gesang|stimme/, { for: ['vocals'] }, 'Vocals'],
  [/\brap(per)?\b|\brapgesang/, { src: 'vox.rap', for: ['vocals'] }, 'Rap'],
  [/back(ing|ground)?[ -]?(vocals?|vox)|\bbvs?\b|adlibs?|chor\b|choir|harmon(y|ies)|hintergrundgesang/, { src: 'vox.bv', for: ['vocals'] }, 'Backing vocals'],
  [/podcast|voice ?over|speech|sprecher|sprache/, { for: ['vocals'], text: /podcast|voice ?over|speech|spoken/i }, 'Speech'],
  [/\bdrums?\b|\bbeats?\b|schlagzeug|drum ?bus|\bkit\b/, { for: ['drums'] }, 'Drums'],
  [/\b(bass ?drum|kicks?|kickdrum|bd)\b|kick/, { src: 'drm.kick', for: ['drums'] }, 'Kick'],
  [/snare|\bclaps?\b|rimshot/, { src: 'drm.snare', for: ['drums', 'perc'] }, 'Snare & clap'],
  [/hi-?hats?|\bhats?\b|becken|cymbals?/, { src: 'drm.hats', for: ['perc', 'drums'] }, 'Hats'],
  [/shakers?|tambourine?|tamburin/, { for: ['shakers'] }, 'Shaker'],
  [/percussion|perkussion|congas?|bongos?|\btoms?\b/, { for: ['perc'], src: 'drm.perc' }, 'Percussion'],
  [/overheads?|drum ?rooms?|raummikro/, { src: 'drm.oh', for: ['drums'] }, 'Overheads & rooms'],
  [/\b808s?\b|\bsub(bass)?\b|sub-bass/, { src: 'bas.sub', for: ['bass'] }, '808 & sub'],
  [/\b(synth|syn)[ -]?bass|acid|reese/, { src: 'bas.syn', for: ['bass', 'synth'] }, 'Synth bass'],
  [/\bbass\b(?! ?drum)|bassline|e-?bass|bassgitarre/, { for: ['bass'] }, 'Bass'],
  [/a(c|k)oustic guitar|akustik-?gitarre|akustische gitarre|westerngitarre|fingerpick/, { src: 'ins.agt', for: ['instr'] }, 'Acoustic guitar'],
  [/gui?t+ar|gitarr|\bamps?\b|verst(ä|ae)rker/, { src: 'ins.egt', for: ['instr'], text: /guitar|amp/i }, 'Guitar'],
  [/piano|klavier|rhodes|wurli|e-?piano|orgel|organ\b|\bkeys\b|keyboard|fl(ü|ue)gel/, { src: 'ins.keys', for: ['instr', 'synth'], text: /piano|rhodes|organ|keys|wurl/i }, 'Keys'],
  [/strings?\b|streicher|brass|bl(ä|ae)ser|violin|geige|cello|trumpet|trompete|sax/, { src: 'ins.str', for: ['instr'], text: /string|brass|horn|violin/i }, 'Strings & brass'],
  [/\bpads?\b|fl(ä|ae)che|chords?\b|akkord|stabs?\b/, { text: /\bpad|chord|stab/i, for: ['synth', 'instr'] }, 'Pads & chords'],
  [/\bleads?\b(?! ?(vocal|vox|voice|gesang))|leadsynth|plucks?\b|\barps?\b|arpeggi/, { for: ['lead', 'synth'], text: /lead|pluck|arp/i }, 'Lead'],
  [/synth(esizer|s)?\b|instrument(en)?\b/, { for: ['synth', 'lead', 'instr'], text: /synth/i }, 'Synth'],
  [/mix ?-?bus|mixbuss|mix buss|2-?bus|stereo ?bus|summe\b|gesamter mix|whole mix|\bgroup\b|gruppe/, { for: ['mixbus'] }, 'Mix bus'],
  [/master(ing|n)?\b|\bstreaming\b|\blufs\b|release-?ready/, { for: ['master'] }, 'Mastering'],
  [/\bsends?\b|return|\baux\b|effektweg/, { for: ['returns'] }, 'Send effect'],
  [/sound ?design|texture|textur|atmos(ph(ä|e)re)?|riser|transition|(ü|ue)bergang|\bimpacts?\b|cinematic|filmisch|\bdrones?\b/, { for: ['sounddesign', 'experimental'], text: /textur|atmos|riser|cinematic|drone|transition/i }, 'Sound design'],
  [/experiment|verr(ü|ue)ckt|crazy|weird|abgefahren|zufall|random/, { for: ['experimental'] }, 'Experimental'],
  // style
  [/\bpop\b|charts?\b/, { genre: 'pop' }], [/hip-?hop|\btrap\b|boom ?bap|\bdrill\b/, { genre: 'hiphop' }], [/r ?(&|n|and|und) ?b\b|\bsoul\b|\bfunk(y|ig)?\b|motown/, { genre: 'rnb' }],
  [/\brock|metal\b|punk|grunge/, { genre: 'rock' }], [/\bindie|alternative\b/, { genre: 'indie' }], [/country|\bfolk\b|singer-?songwriter|americana/, { genre: 'folk' }],
  [/lo-?fi\b|lofi/, { genre: 'lofi', text: /lo-?fi/i }], [/synth-?wave|retro-?wave|\b80'?e?r?s\b|achtziger|eighties/, { genre: 'synthwave', text: /80s|synthwave/i }], [/\bhouse\b|disco/, { genre: 'house' }],
  [/dub ?-?techno/, { genre: 'dubtechno' }], [/\btechno/, { genre: 'techno' }], [/trance|\bedm\b|hardstyle|big ?room/, { genre: 'trance' }], [/drum ?(&|n|and|und) ?bass|\bdnb\b|\bd&b\b|jungle|dubstep/, { genre: 'dnb' }],
  [/electronica|\bidm\b|elektronisch|electronic/, { genre: 'electronica' }], [/ambient|\bfilm\b|filmmusik|score\b|soundtrack/, { genre: 'ambient' }], [/reggae|\bdub\b(?! ?-?techno)|dancehall/, { genre: 'dub', text: /\bdub\b/i }],
  // character
  [/\bwarm(er|es|em|en|th)?\b|w(ä|ae)rme|analog(ue)?|vintage|\boldschool|old school|\bretro\b/, { role: ['tape', 'preamp', 'sat'], text: /warm|vintage|analog|tube|tape/i }, 'warm'],
  [/\btape\b|tonband|bandmaschine|bands(ä|ae)ttigung/, { role: ['tape'], text: /tape/i }, 'tape'],
  [/satur|s(ä|ae)ttig|r(ö|oe)hre|\btube\b|harmonics|obert(ö|oe)ne/, { role: ['sat', 'preamp', 'tape'], text: /satur|tube|harmonic/i }, 'saturation'],
  [/distort|verzerr|\bdirty\b|dreckig|schmutzig|gritty|crunch|\braw\b|\broh|aggressiv|aggressive|\bfuzz|overdrive/, { role: ['dist', 'sat', 'amp', 'crush'], text: /distort|dirt|grit|crunch|aggress|raw|fuzz/i }, 'distortion'],
  [/bit-?crush|8-?bit|crush/, { role: ['crush'], text: /crush/i }, 'bit crusher'],
  [/\bfat(ter)?\b|\bfett|\bdick|\bthick|\bfull\b|\bvoll(er|e|es)?\b|\bbig\b|gro(ß|ss)|\bhuge\b|massiv|wuchtig|\bheavy\b/, { role: ['comp', 'sat', 'tape'], text: /fat|thick|big|huge|heavy|weight|body|smash/i }, 'big'],
  [/punch|knackig|druck(voll)?\b|\bsnappy|transient|\btight\b|straff|\battack\b/, { role: ['transient', 'comp', 'clipper'], text: /punch|snap|tight|transient|attack/i }, 'punch'],
  [/\bglue\b|zusammen(halt|kleb)|kleben|verklebt|cohesi/, { role: ['comp', 'tape'], text: /glue/i }, 'glue'],
  [/\bloud(er|ness)?\b|\blaut(er|heit)?\b|maximi/, { role: ['limiter', 'clipper'], text: /loud/i }, 'loud'],
  [/bright|\bhell(er|e|es)?\b|brillan|\bair(y)?\b|luftig|gl(ä|ae)nz|shiny|sparkl|crisp|h(ö|oe)hen/, { role: ['exciter', 'eq'], text: /bright|\bair|shine|sparkl|crisp|top end|sheen/i }, 'bright'],
  [/\bdark(er)?\b|dunkel|dumpf|\bdeep\b|\btief/, { role: ['filter'], text: /dark|deep|muffled/i }, 'dark'],
  [/smooth|weich|sanft|gentle|soft|seidig|silk|natural|nat(ü|ue)rlich|transparent|\bclean\b|\bklar\b|sauber|subtle|dezent/, { role: ['comp', 'eq'], text: /smooth|soft|gentle|natural|transparent|clean|subtle|silk|clear/i }, 'smooth'],
  [/modern|radio|poliert|polished|professionell|professional/, { text: /modern|polish|radio|commercial/i }, 'modern'],
  [/\bwide(r|n)?\b|\bbreit|stereo-?(breite|width)|\bwidth\b|spread|r(ä|ae)umlich/, { role: ['width', 'chorus'], text: /wide|width|stereo|double/i }, 'wide'],
  [/reverb|\bhall\b|verhall|\broom\b|\braum\b|\bplate\b|\bspring\b|shimmer|\bspace\b|gro(ß|ss)er raum/, { role: ['reverb'], text: /reverb|plate|hall|spring|shimmer|space/i }, 'reverb'],
  [/delay|\becho(es)?\b|ping-?pong|slap-?back|\bthrow/, { role: ['delay'], text: /delay|echo|slap|ping-pong|throw/i }, 'delay'],
  [/chorus|flang|phas(er|ing)|tremolo|vibrato|\bmodul/, { role: ['chorus', 'mod'], text: /chorus|flang|phas|tremolo|vibrato|modul/i }, 'modulation'],
  [/auto-?tune|autotune|pitch|robot|t-?pain|tonh(ö|oe)he|hard ?tune/, { role: ['tune', 'pitch'], text: /tune|pitch/i }, 'tuning'],
  [/side-?chain|pump(ing|t|end)?\b|duck/, { role: ['sidechain'], text: /pump|sidechain|duck|breath/i }, 'pumping'],
  [/parallel|new york|side by side|nebeneinander/, { par: true, text: /parallel|smash/i }, 'parallel'], [/multi-?band/, { role: ['multiband'], text: /multiband/i }, 'multiband'],
  [/de-?ess|zisch|s-?laute|sibilan|\bharsh|scharf|schrill/, { role: ['deess', 'dyneq'], text: /de-?ess|harsh|sibil/i }, 'de-essing'],
  [/\bcompress|kompress|\bcomp\b/, { role: ['comp'], text: /compress/i }, 'compression'], [/\beq\b|equali|entzerr/, { role: ['eq', 'dyneq'] }, 'EQ'],
  [/limit(er|ing)?\b/, { role: ['limiter'] }, 'limiter'], [/filter|\bsweep/, { role: ['filter'], text: /filter/i }, 'filter'], [/gate|\bnoise reduction|rauschen/, { role: ['gate'] }, 'gate'], [/glitch|stutter|stotter/, { role: ['glitch'], text: /glitch|stutter/i }, 'glitch'],
  [/mid ?\/? ?-?side|\bm\/s\b|mitte.?seite/, { text: /mid\/side|mid side/i }, 'mid/side'], [/\bpreamp|vorverst(ä|ae)rker/, { role: ['preamp'] }, 'preamp'],
  // where from
  [/(stock|live)[ -]?(only|devices?|plug-?ins?|ger(ä|ae)te|effekte)|nur (mit )?(live|ableton)|ableton|bordmittel|mitgeliefert/, { only: 'stock' }, 'Stock Plugins'], [/\buad\b|universal audio|\bapollo\b/, { only: 'uad' }, 'UAD'],
  [/famous|ber(ü|ue)hmt|bekannt(e|er|en)?\b|legend/, { only: 'famous' }, 'Famous'], [/\bmeine?n?\b|\bmy\b|eigene/, { only: 'mine' }, 'My Chains'],
];
const FIND_NOISE = new Set('a an and are as at be but can chain chains effect effects effekt effekte fur für fuer for from give good gut gute guten hab habe have i ich in is ist it kette ketten like look looking make me mehr mein mit more my need nice not of on or oder please bitte sehr so some something etwas sound sounds soll sollte that the this to und very want was wie will with without ohne no kein keine nicht der die das den dem des ein eine einen einem einer bisschen wenig little bit really richtig schön klingt klingen klang suche brauche auf aus bei zu zum zur leicht viel lots of'.split(' '));
const FIND_NOT = /(?:\b(?:without|no|not|minus|ohne|kein|keine|keinen|nicht)\s+(?:(?:any|zu|too|so|viel|much|den|das|die|the|a)\s+)*)([^\s,.;]+(?:\s+[^\s,.;]+)?)/g;

/** What a description asks for. */
function findParse(q) {
  const text = ` ${q.toLowerCase().normalize('NFC').replace(/[“”„"'’!?():]/g, ' ').replace(/\s+/g, ' ')} `, not = [];
  const yes = text.replace(FIND_NOT, (m, w) => {
    // "ohne Hall, breit": only the word right behind belongs to the no
    const first = w.split(' ')[0], whole = FIND_WORDS.some(([re]) => re.test(w) && !re.test(first) && !FIND_WORDS.some(([r]) => r.test(first)));
    not.push(whole ? w : first);
    return ' ' + (whole ? '' : w.slice(first.length)) + ' ';
  });
  let rest = yes;
  const take = s => FIND_WORDS.filter(([re]) => re.test(s));
  const want = take(yes), no = not.flatMap(take);
  for (const [re] of want) rest = rest.replace(new RegExp(re.source, 'g'), ' ');
  return { want, no, words: [...new Set(rest.split(/[\s,.;/+]+/).filter(w => w.length > 1 && !FIND_NOISE.has(w) && !/^\d$/.test(w)))].slice(0, 12), noWords: not.filter(w => !take(w).length) };
}
/** The best chains for a description: [{ r, score, why }], best first. */
function findChains(q, max = 8) {
  const { want, no, words, noWords } = findParse(q);
  if (!want.length && !words.length) return [];
  const rows = chainIndex(), out = [];
  const starts = (hay, w) => { const i = hay.indexOf(w); return i < 0 ? 0 : !i || !/[a-z0-9]/.test(hay[i - 1]) ? 1 : .4; };
  // a rare word ("weeknd") says more than one that is in every other chain
  const weight = new Map(words.map(w => { const n = rows.filter(r => starts(r.hay, w) === 1).length; return [w, n ? Math.min(6, Math.log2(rows.length / n) + .5) : 2]; }));
  const has = (m, r) => {
    const t = r.t, purposes = [t.rubric, ...(t.also || [])], own = `${t.name} ${t.desc || ''} ${t.slots.map(s => `${s.label} ${s.tip || ''}`).join(' ')}`;
    if (m.par) return t.paths ? 1 : m.text.test(own) ? .5 : 0;
    if (m.only) return inColl(t, m.only) ? 1 : 0;
    if (m.genre) return purposes.includes(m.genre) ? 1 : m.text?.test(own) ? .7 : 0;
    if (m.role) { const n = t.slots.filter(s => m.role.includes(s.role)).length, first = t.slots.some(s => s.role === m.role[0]); return Math.min(1, (n ? (first ? .6 : .4) : 0) + (m.text?.test(`${t.name} ${t.desc || ''}`) ? .5 : m.text?.test(own) ? .2 : 0)); }
    const place = m.src ? (r.src === m.src ? 1 : 0) : 0, use = m.for?.some(f => purposes.includes(f)) ? 1 : 0;
    if (m.src) return place || (use ? .35 : 0) + (m.text?.test(t.name) ? .5 : 0);
    return m.text ? (use ? .55 : 0) + (m.text.test(t.name) ? .45 : m.text.test(own) ? .2 : 0) : use;
  };
  const size = m => (m.only ? 9 : m.for ? 6 : m.genre ? 5 : 2.5);
  for (const r of rows) {
    let score = 0, all = 0;
    const why = [];
    for (const [, m, label] of want) { const h = has(m, r), s = size(m); all += s; score += h * s; if (h >= .5) why.push(label || rubricName(m.genre)); }
    for (const w of words) { const s = weight.get(w), h = starts(r.t.name.toLowerCase(), w) || .8 * starts(r.hay, w); all += s; score += h * s; if (h >= .6) why.push(w); }
    for (const [, m] of no) if (m.role ? r.t.slots.some(s => m.role[0] === s.role) : has(m, r) >= .5) score -= 7;
    for (const w of noWords) if (starts(r.hay, w) === 1) score -= 5;
    const share = score / all;
    if (share < .34 || !why.length) continue;
    // equal matches: complete with the user's plugins first, then favourites
    out.push({ r, share, score: share + .03 * r.ok / r.state.length + (chainFavs().includes(r.key) ? .02 : 0), why: [...new Set(why)].slice(0, 5) });
  }
  return out.sort((a, b) => b.score - a.score || a.r.t.name.localeCompare(b.r.t.name)).slice(0, max);
}

/* ---------- the field above the tiles ---------- */

const FIND = { q: '', on: false };
const FIND_EXAMPLES = ['warm lead vocal with tape', 'punchy techno kick', 'wide dub chords with echo', 'lo-fi piano', 'loud but clean master'];
function findBox() {
  return `<div class="cfind"><label>${svg('<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>')}<input id="cfindQ" maxlength="200" value="${esc(FIND.q)}" placeholder="Describe the sound you want, e.g. ${esc(FIND_EXAMPLES[0])}" aria-label="Describe the sound you want" autocomplete="off" spellcheck="false">${FIND.q ? '<button class="x" id="cfindX" title="Clear">×</button>' : ''}</label><div id="cfindR">${findResults()}</div></div>`;
}
function findResults() {
  if (!FIND.q.trim()) return '';
  const l = findChains(FIND.q);
  if (!l.length) return `<p class="hint">Nothing fits this. Name the instrument, the style or the character, in English or German. ${FIND_EXAMPLES.slice(1, 4).map(x => `<button class="linkbtn" data-findex="${esc(x)}">${esc(x)}</button>`).join(' · ')}</p>`;
  return `<div class="cfl">${l.map(({ r, why }, i) => `<button data-find="${esc(r.key)}" class="${C.chain?.template === r.t.id ? 'on' : ''}"><em>${i + 1}</em><b>${esc(r.t.name)}</b><span>${pathLine(r.ch, s => esc(slotPlugin(s)))}</span><small>${why.map(w => `<i>${esc(w)}</i>`).join('')}</small></button>`).join('')}</div>`;
}
const drawFind = () => { const el = $('#cfindR'); if (el) el.innerHTML = findResults(); };
(function () {
  let t;
  const el = $('#chains');
  el.addEventListener('input', e => { if (e.target.id !== 'cfindQ') return; FIND.q = e.target.value; clearTimeout(t); t = setTimeout(drawFind, 120); });
  el.addEventListener('keydown', e => {
    if (e.target.id !== 'cfindQ') return;
    e.stopPropagation();
    if (e.key === 'Escape') { FIND.q = e.target.value = ''; drawFind(); e.target.blur(); }
    if (e.key === 'Enter') { clearTimeout(t); drawFind(); $('#cfindR [data-find]')?.click(); }
  });
  el.addEventListener('click', e => {
    const b = e.target.closest('[data-find], [data-findex], #cfindX');
    if (!b) return;
    if (b.id === 'cfindX') { FIND.q = ''; return renderChains(); }
    if (b.dataset.findex) { FIND.q = $('#cfindQ').value = b.dataset.findex; return drawFind(); }
    const r = chainIndex().find(x => x.key === b.dataset.find);
    if (r) openChainRow(r);
  });
})();
