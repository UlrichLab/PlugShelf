'use strict';
/* PlugShelf – second and third choices. A chain names the unit it was built with; when no plugin here models it,
   the closest kind takes over: another FET compressor for an 1176, another passive EQ for a Pultec, another plate for an EMT 140.
   Every line: the kind of module, what the chain asks for, and what comes next, best first. The names cover many makers,
   so it works with any library. The same order is shown when a plugin is chosen by hand. */
const STAND_INS = (function () {
  const FET = /1176|fet-?76|cla-?76|(black|blue) ?76|\bfet\b/i, OPTO = /la-?[23]a\b|\bla-2\b|white 2a|cl ?-?1b|\bopto\b(?! pedal)|bx_opto(?! pedal)/i,
    MU = /fairchild|\b6[67]0\b|vari(able)?-?mu|dyna-?mu|mjuc|sta-?level|tube-?sta|\b17[56]\b/i, SSL_BUS = /ssl.*(bus|buss|g-?master)|g-?master buss|townhouse|bx_glue|^(?!.*2500).*\bbus compressor/i,
    BUS = /2500|33609|2254|shadow hills|elysia alpha|\bglue\b|buss? comp/i, VCA = /vca-?65|dbx|\bvca\b/i, CLEAN_C = /pro-?c\b|weiss comp|smart:?comp|classic comp|mpressor|nectar.*comp|r-?comp|renaissance comp/i, ANY_C = /^(?!.*(de-?ess|limit|gate)).*(comp|leveler|leveller)/i;
  const PULTEC = /pultec|eqp-?1a|puigtec|\beqp\b|meq-?5/i, PASSIVE = /massive passive|\bbax\b|baxandall|magnum-?k|museq|passive|curve bender|vintage eq/i, NEVE_EQ = /107[23]|108[14]|eq-?73|eq-?81|88 ?rs|pre 1973|\bneve\b|bx_console n\b|v-?eq/i,
    API_EQ = /\bapi\b|eq-?p[abg]\b|\b5[56]0[ab]?\b/i, SSL_CH = /ssl (4000|9000|channel|native channel|eq)|bx_console ssl|e-?channel|g-?channel|british channel/i, CONSOLE = /amek|9099|2098|88 ?rs|bx_console|console/i,
    AIR = /maag eq|\bair\b|clariphonic|fresh air/i, MASTER_EQ = /432|sontec|\bgml\b|massenburg|weiss eq|museq/i, PROQ = /pro-?q\b/i, DIGITAL = /^(?!.*(ssl|pultec|eqp|tube|vintage)).*(weiss eq|bx_digital v3|kirchhoff|equalizer|\bq10\b|f6\b|oxford eq|r-?eq|linear phase|\bequal\b|classic eq)/i;
  const P610 = /\b610\b/i, TUBE_PRE = /v-?7[268]\b|telefunken|altec|voxbox|century|\btube\b.*(pre|channel)|preamp.*tube|vt-?737|avalon/i, STRIP = /channel strip|channel\b|strip/i;
  const TP = /pro-?l\b|ozone.*maximizer|oxford limiter|weiss mm|stealth limiter|\bl[23]\b|limitless|brickwall|true peak|smart:?limit|elevate/i, VINT_L = /vintage limiter|comp-limiter|weiss comp|precision limiter/i;
  const STUDER = /studer|a-?800|a-?80\b|tape machine 80|j-?37/i, AMPEX = /ampex|atr-?102|tape machine 440|tape machine 24|\b440\b/i, TAPE = /^(?!.*(echo|delay|tapestop|space)).*(tape|j-?37|reel|kramer|satin)/i, LOFI = /cassette|porta(?!l)|mello|kiss of shame|vinyl|lo-?fi|rc-?20|sketch/i;
  const PLATE = /plate|emt ?-?140/i, E250 = /emt ?-?250/i, LEX = /lexicon|\b(224|480l?)\b|lx-?(24|480)|pcm ?\d\d|relab|vintageverb/i, HALL = /\bhall\b|vss[34]|magic7|bricasti|m7\b|pro-?r\b|valhallaroom|h-?reverb/i, ROOM = /room|reflection|realverb|studio reverb|ocean way|sunset|capitol|chamber|fame/i,
    CHAMBER = /chamber|capitol|sunset|fame|farm|hitsville/i, NONLIN = /non-?lin|rmx|inverse|reverse|gated/i, SPRING = /spring/i, SPACE = /blackhole|shimmer|supermassive|spacerek|spaceblender|toraverb|crystalline|eos/i;
  const T_ECHO = /re-?201|space echo|galaxy|tape-?201|tape echo|el capistan|echoplex|copicat|space delay|tape.*(echo|delay)|(echo|delay).*tape/i, D_DELAY = /precision delay|bx_delay2500|prime ?time|primaltap|\bdig\b|digital (echo|delay)|sde|pcm ?4\d|h-?delay|delay lab|timeless|nectar.*delay|valhalladelay/i, BBD = /brigade|memory ?man|dm-?2|carbon copy|bbd|cooper time/i, ECHOBOY = /echoboy/i;
  const DOUBLE = /microshift|doubler|h-?3000|h-?910|harmoniz|micro-?pitch|\bspread\b/i, DIM = /dimension|studio d\b|ce-?1|sdd-?320/i, JUNO = /jun-?6|chorus60|juno|bluechorus|chorus/i;
  const PHASER = /phas|bi-?tron|fazortan|godfazer|mu-?tron/i, FLANGER = /flang|\badt\b|spacemodulator|ubermod/i;
  const TUBE_SAT = /^(?!.*(la-?2|sta-?level|compressor)).*(vulture|tube-?culture|hg-?2|black box|bb tubes|lil tube|radiator|1567|\btubes?\b)/i, SAT = /saturn|decapitator|devastor|karacter|kraftur|saturator|saturation|sausage/i, SUM = /console|\bnls\b|summing|virtual console|vcc|karacter|bb tubes|vibe analog|fusion/i;
  const EXCITE = /exciter|vitali[sz]er|aphex|vitamin|enhancer(?! hz)|spectre|clarity(?! m\b)/i, INFLATE = /inflator|spectre|exciter/i, SUB = /enhancer hz|r-?bass|maxxbass|bass control|subsynth|bx_boom|low end focus|loair|lowender/i;
  const RES = /soothe|gullfoss|stabilizer|spectral shaper|smooth operator|refinement|dseq|smart:?eq|clarity(?! m\b)/i, DYN = /dynamic ?eq|dyn-?eq|\bf6\b/i;
  const PEDAL = /overdrive|yellowdrive|green ?screamer|opamp|tube ?screamer|\brat\b|ds-?1|blues|fuzz|coldfire|distortion/i, SMASH = /devil-?loc|level-?or|smash|decapitator/i;
  const G_AMP = /tweed|fender|deluxe|marshall|plexi|jcm|rockergain|megasingle|\bengl\b|friedman|vox|guitar|amp room|amplitube|\bamp\b/i, B_AMP = /ampeg|svt|b-?15|bass ?(amp|one|rig)|sansamp/i;
  const IMAGE = /imager|stereomaker|shredspread|\bs1\b|stereo.*(maker|width|image|tool)|\bspread\b|st1v2|microshift/i;
  const MB = /pro-?mb|ozone.*dynamics|weiss ds5|\bc[46]\b|multi-?band|\bmc404\b|\bmd[34]\b/i, SHAPE = /shaperbox|volume ?shaper|kickstart|lfo ?tool|duck|sidechain/i;
  return [
    // compressors
    ['comp', /distressor/i, [/distressor/i, FET, VCA, CLEAN_C]], ['comp', /\b17[56](-?b)?\b/i, [/\b17[56]\b/i, MU, FET, OPTO]], ['comp', FET, [FET, /distressor/i, VCA, CLEAN_C]], ['comp', /smack|vulf|ubk|arousor|germanium|retro-?vox/i, [/distressor/i, FET, VCA, CLEAN_C]],
    ['comp', /cl ?-?1b/i, [/cl ?-?1b/i, OPTO, MU, CLEAN_C]], ['comp', /la-?[23]a|opto|ocl-?2|tsl-?4|vla|tube limiter|avalon 2044|adl 1500|weight tank|leveling amp/i, [OPTO, MU, CLEAN_C]], ['comp', /rvox|renaissance (vox|axx)|(level|vocal) rider/i, [OPTO, CLEAN_C]],
    ['comp', /fairchild|\b6[67]0\b/i, [/fairchild|\b6[67]0\b/i, MU, OPTO, BUS]], ['comp', /mu\b|6386|magic death|436|altec|14b|culture phoenix/i, [/vari(able)?-?mu|dyna-?mu|mjuc/i, MU, OPTO, BUS]],
    ['comp', /2500/i, [/2500/i, SSL_BUS, BUS, CLEAN_C]], ['comp', /33609|2254|portico|neve desk/i, [/33609|2254/i, BUS, SSL_BUS, CLEAN_C]], ['comp', /dbx|3630|la audio/i, [VCA, SSL_BUS, BUS, CLEAN_C]],
    ['comp', /shadow|alpha|weiss|vintage comp|maserati/i, [/shadow hills|elysia alpha|weiss (comp|ds1)/i, BUS, SSL_BUS, MU]], ['comp', /ssl|bus|townhouse|fg-?red|red 3|\bc2\b|glue|dangerous|kramer pie|avid impact/i, [SSL_BUS, BUS, VCA, CLEAN_C]], ['comp', /./, [/pro-?c\b/i, CLEAN_C, VCA, ANY_C]],
    // equalizers
    ['eq', /pultec|puigtec|eqp|meq-?5|nobleq|bettermaker|knif/i, [PULTEC, PASSIVE, NEVE_EQ, AIR]], ['eq', /maag|\bair\b(?!eq)|clariphonic/i, [AIR, /\bbax\b|baxandall/i, PULTEC, PASSIVE]], ['eq', /\bbax\b/i, [/\bbax\b|baxandall/i, PASSIVE, PULTEC, AIR]],
    ['eq', /massive|curve bender|chandler|fearn|cello|avalon|moog|vibe|buzz|hammer|overtone|cream|slick|millennia/i, [PASSIVE, PULTEC, MASTER_EQ, NEVE_EQ]], ['eq', /\bapi\b|5[56]0|eq pg/i, [API_EQ, NEVE_EQ, SSL_CH, CONSOLE]], ['eq', /neve|107[23]|108[14]|helios|focusrite (isa|110)|urs n|guitar channel/i, [NEVE_EQ, API_EQ, CONSOLE, PULTEC]],
    ['eq', /ssl/i, [SSL_CH, /sie-?q|sitral|classic eq/i, CONSOLE, API_EQ, PROQ]], ['eq', /sontec|gml|massenburg|maselec/i, [MASTER_EQ, PROQ, PASSIVE]], ['eq', /vintage eq/i, [PASSIVE, PULTEC, API_EQ]], ['eq', /clarity/i, [/clarity(?! m\b)/i, RES, PROQ]],
    ['eq', /weiss|pro-?q|bx_|digital|kirchhoff|linear|ozone|renaissance|\bq4\b|oxford|precision|aireq|focusrite|mcdsp|clean/i, [PROQ, DIGITAL]], ['eq', /./, [PROQ, DIGITAL, PASSIVE]],
    ['dyneq', /active eq|ae ?-?400/i, [PROQ, RES, DYN]], ['dyneq', /soothe|resonance|gullfoss|refinement|stabilizer|shaper|clarity/i, [/soothe/i, RES, PROQ, DYN]], ['dyneq', /./, [PROQ, DYN, RES]],
    // preamps and channels
    ['preamp', /610/, [P610, TUBE_PRE, NEVE_EQ, STRIP]], ['preamp', /v7[268]|telefunken|altec|voxbox|avalon|tube|mpeq/i, [TUBE_PRE, P610, NEVE_EQ, STRIP]], ['preamp', /neve|107[23]|108[14]|helios/i, [NEVE_EQ, /amek|9099/i, CONSOLE, P610]],
    ['preamp', /\bapi\b|capi|512|vision/i, [/\bapi\b/i, SSL_CH, NEVE_EQ, CONSOLE]], ['preamp', /ssl|mixhub/i, [SSL_CH, CONSOLE, STRIP]], ['preamp', /./, [/channel strip x|precision channel/i, SSL_CH, CONSOLE, STRIP]],
    // level
    ['limiter', /vintage limiter|compex/i, [VINT_L, TP]], ['limiter', /./, [TP, VINT_L]], ['clipper', /./, [/clip/i]], ['multiband', /ott/i, [/\bott\b/i, MB]], ['multiband', /low end/i, [/low end/i, /pro-?mb/i, MB]], ['multiband', /./, [/pro-?mb/i, MB]],
    ['deess', /./, [/pro-?ds|weiss (deess|ds1)/i, /de-?ess/i]], ['transient', /impact|trans/i, [/transient|transgressor|smack|impact|envelope/i, /spiff/i]], ['transient', /spiff/i, [/spiff/i, /transient|transgressor|impact/i]],
    ['sidechain', /lfo|shaper/i, [SHAPE, /trackspacer/i]], ['sidechain', /./, [/trackspacer/i, SHAPE]],
    // colour
    ['tape', /vinyl|sp-?303|rc-?20/i, [/vinyl|rc-?20|sketch/i, LOFI, TAPE]], ['tape', /porta|cassette/i, [/porta(?!l)|cassette/i, LOFI, TAPE]], ['tape', /atr|ampex|otari|\b440\b/i, [AMPEX, STUDER, TAPE]], ['tape', /j-?37/i, [/j-?37/i, STUDER, TAPE]], ['tape', /revox/i, [/revox|tape machine 99/i, STUDER, TAPE]], ['tape', /./, [STUDER, AMPEX, TAPE, LOFI]],
    ['sat', /fatso/i, [/fatso/i, TAPE, /vintagewarmer|microwarmer/i, SAT]], ['sat', /mackie/i, [/decapitator|saturn|karacter/i, SAT, SUM, TUBE_SAT]], ['sat', /console|summing|nls|2-?bus|fusion|5059/i, [SUM, TUBE_SAT, SAT]], ['sat', /decapitator|saturn|warmth|akai|karacter/i, [/decapitator|saturn/i, SAT, TUBE_SAT]], ['sat', /./, [TUBE_SAT, SAT, TAPE]],
    ['exciter', /bass/i, [SUB, INFLATE]], ['exciter', /inflator/i, [INFLATE, EXCITE]], ['exciter', /./, [EXCITE, INFLATE]],
    ['dist', /sansamp/i, [/sansamp|bass one/i, PEDAL, SAT]], ['dist', /overdrive|ds-?1|rat|blues|boss/i, [PEDAL, SAT]], ['dist', /devil|level-?or|futz/i, [SMASH, /radiator|lo-?fi/i, SAT]], ['dist', /./, [SAT, PEDAL, TUBE_SAT]],
    ['amp', /bass|ampeg|svt|b-?15|sansamp/i, [B_AMP, G_AMP]], ['amp', /./, [/tweed|fender|marshall|plexi|jcm|rockergain|megasingle|\bengl\b|friedman|guitar/i, G_AMP]], ['crush', /./, [/sp-?950|sp-?1200|bit|decimort|crush/i, LOFI]],
    // space
    ['reverb', /spring|bx ?1[05]/i, [SPRING, PLATE]], ['reverb', /plate|emt ?-?140/i, [PLATE, E250, LEX, HALL]], ['reverb', /250/i, [E250, LEX, HALL, PLATE]], ['reverb', /rmx|non-?lin|inverse|reverse|midiverb/i, [NONLIN, LEX, ROOM]],
    ['reverb', /capitol|chamber/i, [CHAMBER, ROOM, PLATE]], ['reverb', /room|realverb|reflection|rs-?1|altiverb|dre-?2000|1202/i, [ROOM, /pro-?r\b/i, HALL]], ['reverb', /blackhole|shimmer|bigsky|\bspace\b|eos|b2|bam/i, [SPACE, LEX, HALL]],
    ['reverb', /lexicon|pcm|vintageverb|224|480/i, [LEX, HALL, E250, ROOM]], ['reverb', /./, [HALL, LEX, ROOM]],
    ['delay', /201|space echo|tape|copicat|galaxy|echo farm/i, [T_ECHO, ECHOBOY, BBD, D_DELAY]], ['delay', /echoboy/i, [ECHOBOY, T_ECHO, D_DELAY]], ['delay', /bbd|memory|brigade/i, [BBD, ECHOBOY, T_ECHO]], ['delay', /./, [D_DELAY, ECHOBOY, BBD, T_ECHO]],
    ['chorus', /micro|doubler|detune|h-?3000/i, [DOUBLE, DIM, JUNO]], ['chorus', /dimension/i, [DIM, JUNO]], ['chorus', /./, [JUNO, DIM]], ['mod', /tremol/i, [/tremol/i, PHASER, FLANGER]], ['mod', /flang/i, [FLANGER, PHASER, JUNO]], ['mod', /phas/i, [PHASER, FLANGER, JUNO]],
    ['pitch', /h-?3000|h-?910|h-?8000|harmoniz/i, [/h-?3000|h-?9\d?\d?|harmoniz|eventide/i, DOUBLE, /pitch/i]], ['pitch', /./, [/alterboy|soundshifter|formant/i, /pitch|vovious/i, DOUBLE]], ['tune', /./, [/auto-?tune|melodyne|waves tune|metatune|retune/i, /alterboy|pitch/i]],
    ['filter', /mu-?tron|envelope/i, [/mu-?tron|envelope|filterfreak/i, /filter|volcano/i]], ['filter', /sherman|ms-?20/i, [/^(?!.*ms-?20 ?fx).*(sherman|ms-?20)/i, /moog|filter|volcano/i]], ['filter', /moog/i, [/moog|minimoog|filter mini/i, /filter|volcano/i]], ['filter', /./, [/filterfreak|volcano|filter/i]],
    ['width', /doubler|haas|microshift/i, [DOUBLE, IMAGE]], ['width', /./, [/imager|stereomaker|shredspread|\bs1\b/i, IMAGE]], ['meter', /loud/i, [/youlean|loudness|metering|insight|vision|metric/i, /span|meter|vu/i]], ['meter', /./, [/bx_meter|insight|metering/i, /span|meter|vision|metric|vu/i]],
  ];
})();
/** What Live itself has when the library has nothing at all of a kind. */
const STAND_STOCK = { preamp: 'Saturator', tape: 'Saturator', exciter: 'Saturator', dyneq: 'EQ Eight', pitch: 'Auto Shift', deess: 'Multiband Dynamics' };
/** Where a unit may be filed when its own kind of module has none. */
const STAND_NEAR = { eq: ['preamp', 'dyneq', 'exciter'], dyneq: ['eq', 'exciter'], preamp: ['eq'], sat: ['dist', 'tape'], dist: ['sat', 'amp'], amp: ['dist'], tape: ['crush', 'sat'], crush: ['tape'], exciter: ['eq', 'sat'],
  chorus: ['pitch', 'mod', 'width'], mod: ['chorus'], pitch: ['chorus', 'width'], width: ['chorus', 'pitch'], limiter: ['comp'], deess: ['comp'], sidechain: ['glitch'] };
const stockStandIn = role => { const k = STAND_STOCK[role] ? stockKey(STAND_STOCK[role]) : stockFor(role)[0]; return k && S.famBy.has(k) ? k : null; };

const kindText = f => { const o = typeof famOriginal === 'function' ? famOriginal(f) : null; return [f.name, ...f.items.map(p => p.name), o ? o.title : ''].join(' '); };
/** The choices for a slot, best first: a list of groups, each a list of plugins that are about equally close. */
function standInTiers(slot) {
  if (slot.live) return [];
  const lines = STAND_INS.filter(l => l[0] === slot.role);
  // the name says best what is meant; a generic one ("De-esser", "bus B") is told by its unit or style
  const own = l => String(l[1]) !== '/./';
  const line = [slot.label, slot.device, slot.device ? '' : slot.prefer].filter(Boolean).reduce((hit, t) => hit || lines.find(l => own(l) && l[1].test(t)), null) || lines.find(l => !own(l));
  if (!line) return [];
  const pool = newestOnly((roleIndex()[slot.role] || []).filter(k => S.famBy.has(k))), seen = new Set();
  // after the close ones, what usually serves for this kind of module – never a gate or de-esser for a compressor
  const usual = lines.find(l => !own(l));
  return [...line[2], ...(usual && usual !== line ? usual[2] : [])].map((re, i) => {
    let keys = pool.filter(k => re.test(kindText(S.famBy.get(k))));
    // the closest kind may be filed under another role
    if (!i && !keys.length) keys = newestOnly([...new Set((STAND_NEAR[slot.role] || []).flatMap(r => roleIndex()[r] || []))].filter(k => S.famBy.has(k) && re.test(kindText(S.famBy.get(k)))));
    keys = keys.filter(k => !seen.has(k)); keys.forEach(k => seen.add(k));
    return keys;
  }).filter(l => l.length);
}
/** The closest plugins that are still free, all of one group. */
function standIns(slot, used) {
  for (const l of standInTiers(slot)) { const free = l.filter(k => !used.has(k)), native = free.filter(k => !/^uad /i.test(S.famBy.get(k).name));
    if (free.length) return native.length ? native : free; }      // a UAD plugin that needs the hardware only when nothing else is as close
  return [];
}
