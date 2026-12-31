'use strict';
/* PlugShelf – what a plugin really does: limiter, gate, de-esser, grain delay …
   The scanner's category ("Dynamics") is too coarse to pick a plugin for a chain, and many names say nothing ("Pro-L").
   The first that knows wins: your own choice, the table below, a clear name ("Oxford Limiter"), the plugin's knobs
   (Knobs.swift), at last the maker's category. Facts from the makers' own product pages and shop categories. */

/** job -> [label, category, roles in a chain (chain-data.js), kind when it is no effect] */
const JOBS = {
  eq: ['EQ', 'EQ', ['eq']], dyneq: ['Dynamic EQ', 'EQ', ['dyneq', 'eq']], reso: ['Resonances', 'EQ', ['dyneq']], matcheq: ['Match EQ', 'EQ', []],
  comp: ['Compressor', 'Dynamics', ['comp']], multiband: ['Multiband', 'Dynamics', ['multiband']], limiter: ['Limiter', 'Dynamics', ['limiter']],
  clipper: ['Clipper', 'Dynamics', ['clipper']], gate: ['Gate / expander', 'Dynamics', ['gate']], deess: ['De-esser', 'Dynamics', ['deess']],
  transient: ['Transient shaper', 'Dynamics', ['transient']], duck: ['Ducking', 'Dynamics', ['sidechain']], level: ['Level rider', 'Dynamics', []], link: ['Sidechain link', 'Dynamics', []],
  strip: ['Channel strip', 'Channel Strip', ['preamp']], preamp: ['Preamp', 'Channel Strip', ['preamp']],
  sat: ['Saturation', 'Distortion', ['sat']], dist: ['Distortion', 'Distortion', ['dist']], exciter: ['Exciter / enhancer', 'Distortion', ['exciter']], bass: ['Bass enhancer', 'Distortion', ['exciter']],
  crush: ['Bitcrusher', 'Distortion', ['crush', 'dist']], tape: ['Tape machine', 'Tape', ['tape', 'sat']], lofi: ['Lo-fi', 'Tape', ['crush']], amp: ['Amp', 'Amp', ['amp']], pedal: ['Drive pedal', 'Amp', ['amp', 'dist']],
  reverb: ['Reverb', 'Reverb', ['reverb']], delay: ['Delay', 'Delay', ['delay']], tapedelay: ['Tape delay', 'Delay', ['delay']], graindelay: ['Grain delay', 'Delay', ['delay', 'glitch']], grain: ['Granular effect', 'Creative', ['glitch']],
  glitch: ['Glitch / stutter', 'Creative', ['glitch']], multi: ['Multi-effect', 'Creative', []], chorus: ['Chorus', 'Modulation', ['chorus', 'mod']], flanger: ['Flanger', 'Modulation', ['mod']], phaser: ['Phaser', 'Modulation', ['mod']],
  tremolo: ['Tremolo / auto-pan', 'Modulation', ['mod']], rotary: ['Rotary speaker', 'Modulation', ['mod']], mod: ['Modulation', 'Modulation', ['mod']], filter: ['Filter', 'Filter', ['filter']],
  tune: ['Pitch correction', 'Pitch', ['tune']], pitch: ['Pitch shifter', 'Pitch', ['pitch']], harmony: ['Harmonizer', 'Pitch', ['pitch']], vocoder: ['Vocoder', 'Creative', ['pitch']], double: ['Doubler', 'Pitch', ['width', 'chorus', 'pitch']],
  width: ['Stereo width', 'Spatial', ['width']], pan: ['Panner', 'Spatial', []], spatial: ['Spatial audio', 'Spatial', []], surround: ['Surround', 'Surround', []],
  master: ['Mastering processor', 'Mastering', []], suite: ['Mastering suite', 'Mastering', ['suite']], meter: ['Meter', 'Analyzer', ['meter']], tuner: ['Tuner', 'Analyzer', []],
  denoise: ['Noise reduction', 'Restoration', []], dereverb: ['De-reverb', 'Restoration', []], repair: ['Audio repair', 'Restoration', []], unmix: ['Stem separation', 'Restoration', []],
  replace: ['Drum replacer', 'Drums', []], vocal: ['Vocal suite', 'Vocal', []], monitor: ['Monitoring', 'Utility', []], util: ['Utility', 'Utility', []], midi: ['MIDI tool', 'MIDI', [], 'midi'],
  synth: ['Synthesizer', 'Synth', [], 'inst'], drums: ['Drum instrument', 'Drums', [], 'inst'], sampler: ['Sampler', 'Sampler', [], 'inst'], keys: ['Keys / organ', 'Keys', [], 'inst'],
};

/** Names per job, main job first. A name counts as whole words anywhere in the plugin's name; the longest one wins.
    "=" – only when it is the whole name (without the maker). */
const JOB_NAMES = [
  // FabFilter
  ['limiter', '=pro l|=pro l 2'], ['comp', '=pro c|=pro c 2|=pro c 3'], ['gate', '=pro g'], ['deess', '=pro ds'], ['multiband', '=pro mb'], ['eq', '=pro q|=pro q 2|=micro eq'], ['dyneq', '=pro q 3|=pro q 4'], ['reverb', '=pro r|=pro r 2'],
  ['sat dist', '=saturn|=saturn 2'], ['delay', '=timeless|=timeless 2|=timeless 3'], ['filter', '=volcano|=volcano 2|=volcano 3|=simplon|=micro'], ['synth', '=twin 2|=twin 3|fabfilter one|fabfilter twin'],
  // Plugin Alliance: Brainworx
  ['eq', 'bx 2098 eq|bx digital|bx cleansweep|bx hybrid|bx paneq|niveau filter|bx subfilter'], ['dyneq', 'bx dyneq'], ['eq sat', 'bx refinement'], ['strip exciter', 'bx enhancer'], ['comp', 'bx glue|bx opto|bx townhouse buss compressor'],
  ['pedal', 'bx distorange|bx blackdist2|bx blackdist|bx greenscreamer|bx metal2|bx metal|bx yellowdrive'], ['comp amp', 'bx opto pedal'], ['chorus amp', 'bx bluechorus2|bx bluechorus'], ['limiter master', 'bx limiter|bx xl'], ['clipper', 'bx clipper'],
  ['bass', 'bx boom|bx subsynth'], ['strip', 'bx console'], ['amp', 'bx bassdude|bx megadual|bx megasingle|bx rockergain100|bx rockrack'], ['width amp', 'bx shredspread'], ['width', 'bx stereomaker'], ['monitor width', 'bx control'], ['util', 'bx solo'], ['master', 'bx masterdesk'],
  ['meter', 'bx meter'], ['tuner', 'bx tuner'], ['tune', 'bx crispytuner'], ['delay', 'bx delay 2500|bx delay2500|bx pulsar'], ['reverb', 'bx rooms'], ['sat dist', 'bx saturator|bx tonebox'], ['synth', 'bx oberhausen'],
  // Plugin Alliance: the other brands
  ['comp', 'opticom|xla 3|elysia alpha|alpha compressor|mpressor|clearmountain 8068|opto 3a|amek mastering compressor|bettermaker mastering compressor|bettermaker bus compressor|c502v|xtcomp|354e|254e|7x 500|lindell sbc|=sbc|mu 66|the bern unit|tcl 2|vac attack|neold u17|neold u2a|=u17|=u2a|mc77|shadow hills|optomax|cenozoix|unfiltered audio zip|=zip|vsc 2|magnum k'],
  ['multiband', 'lindell mbc|lindell audio mbc|dsm v3|dsm v2|=dsm|adptr sculpt|adptr audio sculpt'], ['transient', 'nvelope|attacker plus|mo verb|transient designer|spl attacker|click boom'], ['gate', 'unfiltered audio g8|=g8'], ['deess', '902 de esser|902 deesser|spl de esser|spl deesser'],
  ['limiter sat', 'soft limit'], ['limiter', '=laal|hum audio devices laal'], ['duck multi', 'trinity shaper'],
  ['eq', 'museq|amek eq 200|amek eq 250|eq 200|eq 250|eqp 1a|meq 5|eq232d|bettermaker passive equalizer|bax eq|niveau|6x 500|pex 500|te 100|eq825|chop shop|manley ecliptic|=ecliptic|nseq 2|rz062|spl eq ranger|free ranger|spl pq|passeq|lisa|kirchhoff eq|hg q|knif audio soma|=soma|knocktonal|vitalizer'],
  ['strip', 'ecs2|50 series|69 series|80 series|channelx|v76u73|vss 2|hitstrip'], ['sat comp', 'adptr hype|adptr audio hype'], ['eq exciter', 'maag eq2|maag eq4|=eq2|=eq4|=eq4 ms'], ['eq sat', 'natalus'], ['multi', 'tantra 2|tantra|=wavesurfer|karanyi sounds wavesurfer'], ['sat', 'neold big al|=big al|hg 2|hg 2ms|karacter|phil s cascade|sa2rate|silver bullet|the oven|=wunderlich|neold wunderlich|spl iron|machine head|twintube|vsm 3'],
  ['tape', 'tape face'], ['lofi tape', 'neold warble|=warble'], ['delay', 'std 1 stereo tapped delay|clearmountain dance|instant delay|sandman|oldtimer'], ['flanger', 'ada flanger'], ['phaser flanger', 'clearmountain phases'], ['phaser', 'cut classic high flyer|=high flyer'], ['reverb', 'clearmountain domain|clearmountain spaces|bm60|unfiltered audio tails|=tails|adptr utopia|=utopia|bx aura'], ['width delay', 'splat'],
  ['dereverb', 'de verb plus|de verb'], ['reverb grain', 'unfiltered audio silo|=silo'], ['multi', 'byome|triad|specops'], ['dist', 'dent 2|=dent|indent 2|=indent|swivel audio bde|=bde'], ['pitch mod', 'unfiltered audio fault|=fault'], ['lofi', 'lo fi af|needlepoint'], ['bass width', 'bass mint'],
  ['meter', 'metric ab|metricab|streamliner|hawkeye'], ['monitor', 'hears perfection'], ['replace', 'drumxchanger'], ['drums', 'unfiltered audio battalion|battalion'], ['synth', 'knifonium|unfiltered audio lion|=lion|ds audio thorn|=thorn'], ['exciter', 'noveltech character|noveltech vocal enhancer'], ['spatial', 'thx spatial creator|spatial creator'], ['width reverb', 'fiedler audio stage'], ['width', 'spl big|=big|swivel audio spread|yum audio spread|=spread'],
  ['amp', 'svt 3pro|svtvr|svt vr|=v 4b|ampeg v 4b|=b 15n|ampeg b 15n|herbert|vh4|e646|e765|savage 120|be 100|buxom betty|overdrive supreme|train ii|800rb|gav19t|pt100|se100'], ['pedal', 'friedman ds 40'],
  // Mastering The Mix, Baby Audio, Fuse
  ['multi', '=animate|mastering the mix animate'], ['eq', '=bassroom|=mixroom'], ['meter', '=expose 2|=levels|=reference|=reference 2|=reference 3'], ['duck', '=fuser'], ['reso', '=reso|smooth operator'], ['reverb', '=crystalline|=spaced out'], ['delay', '=comeback kid'], ['glitch', '=transit 2|=transit'], ['synth', '=ba 1|=tekno'], ['vocoder', '=humanoid'], ['comp', '=ihny 2|=ihny'], ['limiter', 'ocelot limiter'], ['clipper', 'ocelot clipper'], ['pitch', 'ocelot octaver|pitch drift'], ['spatial', 'ocelot upmixer'], ['grain', 'grainferno'],
  // Universal Audio
  ['comp', '1176|1176ae|1176ln|1176se|175 b|=176|ua 176|176 compressor|la 2|la 2a|la 3a|fairchild|api 2500|ssl g bus compressor|neve 2254|neve 33609|neve 33609se|dbx 160|vari mu|1178'], ['comp sat', 'distressor|fatso'], ['strip', 'voxbox|avalon vt 737|avalon vt 737sp|cs 1|century tube|neve 88rs|precision channel strip|ssl e channel strip|ssl 4000 e|api vision|channel strip'], ['preamp eq', '610 a|610 b|neve 1084|neve 1073|neve 1081'], ['eq', 'pultec|bax eq|helios type 69|cambridge'],
  ['exciter', 'precision enhancer|vitamin|aphex aural exciter'], ['reverb', 'emt 140|emt 250|lexicon 224|lexicon 480l|capitol chambers|pure plate|realverb|precision reflection engine|akg bx 20|ocean way studios|sound city studios|hitsville'], ['tapedelay', 'galaxy tape echo|space echo|tape echo|tape 201|el capistan|space delay|ep 34'], ['delay', 'cooper time cube|precision delay mod'],
  ['chorus', 'studio d chorus|brigade chorus|dimension d'], ['filter', 'moog multimode filter|moogerfooger mf 101'], ['pedal', '=raw|uad raw'], ['amp', 'marshall plexi|marshall|sansamp'], ['tape', 'studer a800|ampex atr 102|oxide tape|verve analog machines'], ['sat', 'vibe analog machines|little labs voice of god|culture vulture'], ['util', 'console recall'], ['tune', 'auto tune|autotune'],
  // Soundtoys
  ['sat dist', 'decapitator'], ['comp dist', 'devil loc'], ['sat preamp', '=radiator|little radiator'], ['delay', '=echoboy|echoboy jr|primaltap'], ['pitch graindelay', 'crystallizer'], ['multi', 'effectrack'], ['filter', 'filterfreak|filterfreak1|filterfreak2'], ['reverb', 'little plate|superplate|spaceblender'], ['pitch tune vocal', 'alterboy'], ['double', 'microshift'], ['tremolo pan', 'panman'], ['phaser', 'phasemistress'], ['tremolo', 'tremolator'], ['eq', 'sie q'],
  // Arturia
  ['master comp', 'bus force'], ['chorus', 'jun 6'], ['comp', 'comp fet 76|comp tube sta|comp vca 65'], ['delay', 'delay brigade|delay eternity|delay memory brigade'], ['dist sat', 'dist coldfire|dist tube culture'], ['dist', 'dist opamp 21'], ['grain', 'efx fragments'], ['glitch', 'efx motions'], ['lofi', 'efx refract'], ['tape lofi', 'tape mello fi'], ['eq', 'sitral 295'], ['phaser', 'phaser bi tron'], ['flanger', 'flanger bl 20'], ['rotary', 'rotary cls 222'], ['reverb', 'rev intensity|rev lx 24|rev plate 140|rev spring 636'], ['preamp eq', 'pre 1973|pre trida|pre v76'], ['tape', 'tape j 37'],
  ['synth', '=acid v|=cmi v|jun 6 v|op xa v|ob xa v|cs 80 v|dx7 v|ms 20 v|=augmented yangtze'], ['keys', '=b 3 v2|=b 3 v|stage 73 v|stage 73 v2|piano v3|wurli v3|wurli v|clavinet v|vox continental v'],
  // IK Multimedia
  ['amp', 'bass one|amplitube|tonex'], ['comp', 'black 76|white 2a|dyna mu|comprexxor|vc 670|opto comp|classic comp'], ['limiter', 'brickwall limiter|stealth limiter|quad limiter|classic multi band limiter'], ['comp limiter', 'precision comp limiter'], ['strip', 'british channel|white channel|channel strip x|vocal strip'], ['clipper', 'classic clipper'], ['deess', '=de esser|=deesser'], ['reverb', 'csr hall|csr plate|csr room|csr inverse|dual spring|fame studio reverb|farm stone room|sunset sound|=mic room'], ['delay', 'delay lab'], ['eq', '=eq 73|=eq 81|=eq pa|=eq pb|=eq pg|=equal|master eq 432|linear phase eq|classic eq'],
  ['filter', 'filter fusion'], ['rotary', '=leslie|ik multimedia leslie'], ['lofi transient', 'lo fi punch'], ['matcheq', 'master match'], ['master', '=one|t racks one'], ['suite', 't racks 5|t racks 6|t racks max|=t racks'], ['width', 'quad image'], ['dist sat', '=pusher|saturator x'], ['tape', 'tape machine|tascam|teac a|x tape'], ['meter', '=metering'],
  // iZotope
  ['suite', '=ozone 9|=ozone 10|=ozone 11|=ozone 12|ozone 11 advanced|ozone 12 advanced'], ['eq', 'ozone 12 equalizer|ozone 11 equalizer|ozone 12 stem eq|vintage eq|neutron equalizer'], ['dyneq', 'ozone 12 dynamic eq|ozone 11 dynamic eq'], ['multiband', 'ozone 12 dynamics|ozone 11 dynamics'], ['limiter', 'ozone 12 maximizer|ozone 11 maximizer|vintage limiter'], ['comp', 'vintage compressor'], ['matcheq', 'match eq'], ['tape', 'vintage tape'], ['transient', 'ozone 12 impact|ozone 11 impact'], ['width', '=ozone imager 2|=ozone imager'],
  ['bass', 'bass control|low end focus'], ['exciter', '12 clarity|11 clarity'], ['exciter sat', 'ozone 12 exciter|ozone 11 exciter|neutron exciter|weiss exciter'], ['reso', 'spectral shaper|12 stabilizer|11 stabilizer'], ['master', 'master rebalance|unlimiter'], ['vocal', '=nectar 3|=nectar 4|vocalsynth'], ['level', 'auto level'], ['harmony', 'nectar 4 backer|nectar 4 voices'], ['chorus', 'nectar 4 dimension'], ['tune', 'nectar 4 pitch'], ['strip', '=neutron 3|=neutron 4|=neutron 5'], ['eq', 'neutron 4 sculptor|neutron 5 sculptor'],
  ['repair', 'breath control|de click|de clip|de crackle|de plosive|repair assistant|spectral editor|=rx 11|=rx 10'], ['denoise', 'de noise|de hum'], ['unmix', 'dialogue isolate|=live separator|live separator hq|unmix'], ['util', 'rx 11 connect|rx 11 monitor|rx 10 connect|rx 10 monitor'], ['dereverb', 'de reverb'], ['deess', 'rx 11 de ess|rx 10 de ess'],
  // Eventide, Strymon, Valhalla, Softube, Sonnox, sonible, oeksound …
  ['harmony multi', 'h3000|h910|h949|quadravox|octavox'], ['reverb', 'blackhole|tverb|shimmerverb|mangledverb|sp2016|valhallaplate|valhallaroom|valhallashimmer|valhallasupermassive|valhallavintageverb|valhalla room|valhalla vintage verb'], ['delay', 'valhalladelay|valhallafreqecho|ultratap|=dig|=h delay|=tekturon|digital echoes|ripple delay|delay legend|replika'], ['mod', 'valhallaspacemodulator|valhallaubermod'], ['flanger', 'antresol'], ['util', 'precision time align|phm capture|riplink|console'],
  ['tape tapedelay', '=deco'], ['limiter comp', 'weiss compressor limiter'], ['limiter', 'weiss mm 1'], ['deess', 'weiss deess'], ['comp deess', 'weiss ds1'], ['multiband', 'weiss ds5|=md3|=md4|=md4 hd|=md 3|=md 4|mturbocompmb|=ott|=ott 2'], ['eq', 'weiss eq1|weiss eq mp'], ['limiter', 'oxford limiter|smartlimit|smart limit|apu loudness limiter|mlimiterx|l1 limiter|l2 007|l1|=l2|=l3|elevate|limitless'], ['sat exciter', 'inflator'], ['eq exciter', '=claro'],
  ['comp', 'smartcomp|smartcomp2|smart comp|apu loudness compressor|mjuc|mturbocomp|kotelnikov|=molot|=molot ge|presswerk|=thrust|the glue|cla 76|cla 2a|cla 3a|puigchild|h comp|renaissance compressor|rcomp|bus compressor'], ['dyneq', 'tdr nova|smarteq|smart eq|scaler eq'], ['reso', 'soothe|soothe2|gullfoss|dseq|dseq3'], ['transient', '=spiff|transgressor|smack attack|trans x'], ['reverb', 'smartreverb|smart reverb|mreverb|mreverbmb|mturboreverb|mturboreverbmb|magic7|nonlin2|vss3|vss4|spacerek|toraverb|rverb|h reverb|raum|kiloverb'], ['delay', 'mturbodelay|mturbodelaymb'], ['master meter', 'truebalance|truelevel'],
  ['duck reso', 'trackspacer'], ['duck glitch multi', 'shaperbox'], ['duck', 'volumeshaper|kickstart|lfotool|lfo tool|=duck'], ['midi', 'midishaper|scaler detector|scaleraudio|=scaler 2|=scaler 3|rapidcomposer|tugmidiseq|multiclock'], ['multi glitch', 'effectrix|effectrix2|turnado|=looperator|infiltrator'], ['grain', 'graindad|=portal|=dust fx'], ['graindelay', 'grain delay'],
  ['crush lofi', 'decimort|decimort 2'], ['dist', 'devastor|redoptor|parametricod|=trash|trash 2|=rift'], ['sat clipper', 'kraftur'], ['phaser', 'fazortan'], ['phaser flanger', 'godfazer'], ['chorus', 'syntorus|hornetchorus60'], ['filter', '=filtron|filter m12|filter mini|filter ms 20'], ['multi', 'kaoss pad'], ['filter dist', 'ms 20fx'], ['sat comp', 'psp microwarmer|psp vintagewarmer|psp vintagewarmer2'], ['sat', 'magma lil tube|magma bb tubes|msaturatormb|saturn'], ['reverb filter', '=photism'],
  ['lofi', 'ak9x|s12x|samplex3|sp950'], ['lofi tape', 'lofi drifter|lofi flux machine|lofi tapestop|rc 20|izotope vinyl|=vinyl'], ['tape', 'kiss of shame'], ['eq sat', 'p42 climax'], ['sat clipper', 'p44 magnum'], ['strip', 'p455 mdn sidecar'], ['bass comp', 'low control'], ['repair gate', '=silencer'], ['meter', 'dorrough|clarity m|=span|span plus|televu|vision 4x|insight 2|youlean|vumt|tonal balance control|mastercheck|visualizer'],
  ['monitor', 'soundid reference|hpl processor|realphones|canopener'], ['vocal', 'soundid voiceai'], ['pitch', 'pitchmonster|vovious'], ['tune', 'melodyne|waves tune|metatune|graillon'], ['pan', 'energypanner|transpanner|transpanner 2'], ['width', '=st1v2|ozone imager|s1 imager'], ['link', 'chain follower|chain leader'], ['mod', 'motion harmonic'], ['multi', 'legend hz fx|vocal freeze|controlla stacks'],
  ['surround', 'c360|dorrough360|idr360|l360|lfe360|loair 5 0 5 1|loair 5 1|m360|mv360|r360|s360|um225|um226'], ['bass', '=loair|loair stereo|subhoofer|rbass|maxxbass|renaissance bass'],
  ['synth', 'monopoly|polysix|microkorg|=ms 20|=m1|=visco|=dust|the legend|phoscyon|=blofeld|digitone|serum|=vital|=diva|=massive x'], ['drums', 'drumazon|drumcomputer|digitakt|electribe|=kick 2|=kick 3'], ['tapedelay', 'tape delay'],
  // Live's own devices
  ['limiter', '=limiter'], ['gate', '=gate'], ['comp', '=compressor|glue compressor'], ['multiband', 'multiband dynamics|quad compressor'], ['comp sat transient', 'drum buss'], ['transient', 're enveloper'], ['sat', '=saturator|=roar'], ['dist', '=overdrive|=erosion'], ['pedal', '=pedal'], ['crush', '=redux'], ['amp', '=amp|=cabinet'], ['lofi', 'vinyl distortion'],
  ['mod', 'chorus ensemble'], ['phaser flanger', 'phaser flanger'], ['tremolo pan', 'auto pan tremolo|=auto pan'], ['pitch', '=shifter'], ['tune', 'auto shift'], ['glitch', 'beat repeat'], ['multi', '=resonators|=corpus|=spectral blur|=spectral resonator'], ['delay', '=spectral time'], ['util', '=utility'], ['meter', '=spectrum'], ['pan', 'surround panner'], ['filter', 'auto filter'], ['graindelay pitch', 'pitchloop89'],
];

/** Lower case, only letters and digits, one space between words and around the name. */
const jobText = s => ' ' + String(s).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim() + ' ';
const JOB_TABLE = new Map();
for (const [jobs, names] of JOB_NAMES) for (const n of names.split('|')) JOB_TABLE.set(n[0] === '=' ? '=' + jobText(n.slice(1)) : jobText(n), jobs.split(' '));
const JOB_WORDS = [...JOB_TABLE.keys()].filter(k => k[0] === ' ').sort((a, b) => b.length - a.length);

/** The jobs the table knows for a plugin, or null. */
function jobsFromTable(name, vendor = '') {
  const t = jobText(name), v = jobText(vendor), own = v.trim() && t.startsWith(v) && t !== v ? t.slice(v.length - 1) : t;
  // the bare name, also without a UAD prefix: "UAD Raw", "FabFilter Pro-L"
  for (const x of [t, own]) { const hit = JOB_TABLE.get('=' + x); if (hit) return hit; }
  const w = JOB_WORDS.find(k => t.includes(k));
  return w ? JOB_TABLE.get(w) : null;
}

/** Names that say it themselves. The first match is the main job. */
const JOB_RE = [
  [/surround|\b[57]\.[01]\b|\b360\b/i, 'surround'], [/de-?reverb/i, 'dereverb'], [/de-?noise|noise reduc|denois/i, 'denoise'], [/stem (sep|split)|unmix|\bdemix/i, 'unmix'], [/de-?(click|clip|crackle|plosive|bleed)\b/i, 'repair'],
  [/multi-?band.*(comp|dynam)|(comp|dynam).*multi-?band|\bmb comp/i, 'multiband'], [/unlimiter/i, 'master'], [/limiter|maximi[sz]er/i, 'limiter'], [/clipper/i, 'clipper'], [/de-?esser|\bde-?ess\b/i, 'deess'], [/\b(noise ?)?gate\b|expander/i, 'gate'], [/transient/i, 'transient'], [/\bduck(er|ing)?\b|side-?chain|volume shaper/i, 'duck'],
  [/channel ?strip|vocal ?strip/i, 'strip'], [/compressor|\bcomp\b/i, 'comp'], [/dynamic eq|dyn ?eq/i, 'dyneq'], [/match eq/i, 'matcheq'], [/\beq\b|equali[sz]er/i, 'eq'], [/pre-?amp\b/i, 'preamp'],
  [/grain delay/i, 'graindelay'], [/granul|\bgrain/i, 'grain'], [/tape (echo|delay)/i, 'tapedelay'], [/reverb|\w+verb\b/i, 'reverb'], [/delay|\becho\b/i, 'delay'], [/chorus|ensemble/i, 'chorus'], [/flanger/i, 'flanger'], [/phaser/i, 'phaser'], [/tremolo|auto-?pan/i, 'tremolo'], [/rotary/i, 'rotary'],
  [/bit ?crush|\bcrusher/i, 'crush'], [/lo-?fi/i, 'lofi'], [/exciter|enhancer/i, 'exciter'], [/saturat/i, 'sat'], [/distort|overdrive|fuzz/i, 'dist'], [/tape machine|tape recorder/i, 'tape'], [/amplifier|(guitar|bass) amp/i, 'amp'], [/vocoder/i, 'vocoder'], [/pitch ?correct/i, 'tune'], [/pitch ?shift|harmoni[sz]er/i, 'pitch'], [/doubler/i, 'double'],
  [/imager|stereo ?(width|widen)|widener/i, 'width'], [/\bpanner/i, 'pan'], [/\bfilter\b/i, 'filter'], [/\btuner\b/i, 'tuner'], [/meter\b|analy[sz]er|\blufs\b|spectrum/i, 'meter'],
];
function jobsFromName(name, vendor = '') {
  const maker = vendor ? String(name).replace(new RegExp(vendor.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'ig'), ' ') : String(name);
  const hit = JOB_RE.find(([re]) => re.test(maker));
  return hit ? [hit[1]] : null;
}

/** What a plugin does: { jobs, by }. `names` – every name it goes by, `knobs` – jobs read from its knobs. */
function pluginJobs(names, vendor, kind, knobs, own) {
  if (own) return { jobs: own.filter(j => JOBS[j]), by: 'you' };
  const find = fn => { for (const n of names) { const j = fn(n, vendor); if (j) return j; } return null; };
  const table = find(jobsFromTable);
  if (table) return { jobs: table, by: 'table' };
  if (kind !== 'fx') return { jobs: [], by: '' };       // an instrument's category is precise enough
  const byName = find(jobsFromName);
  if (byName) return { jobs: byName, by: 'name' };
  const k = (knobs || []).filter(j => JOBS[j]);
  return k.length ? { jobs: k, by: 'knobs' } : { jobs: [], by: '' };
}
const jobLabel = j => JOBS[j]?.[0] || '';
/** The chain roles the jobs of a plugin serve. */
const jobRoles = jobs => new Set(jobs.flatMap(j => JOBS[j]?.[2] || []));
/** [main category, ...also] from the jobs. */
const jobCats = jobs => [...new Set(jobs.map(j => JOBS[j][1]))];

if (typeof module !== 'undefined') module.exports = { JOBS, JOB_NAMES, JOB_TABLE, jobsFromTable, jobsFromName, pluginJobs, jobRoles, jobCats, jobText };
