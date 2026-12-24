'use strict';
/* PlugShelf – the genre of every chain, in one place. Loaded after all chain files.
   A chain has a genre only when there is a reason for it: its name, description or source names the style, or it was
   made for one production – then the main style of that production. Who mixed it or which synth it uses is no reason.
   Everything else has no genre here and stands under "All-round". */
const CHAIN_GENRES = [
  ['P', 'pop', 'Pop'], ['H', 'hiphop', 'Hip-Hop & Trap'], ['R', 'rnb', 'R&B, Soul & Funk'], ['K', 'rock', 'Rock & Metal'],
  ['I', 'indie', 'Indie & Alt'], ['F', 'folk', 'Country & Folk'], ['O', 'lofi', 'Lo-fi'], ['W', 'synthwave', 'Synthwave & 80s'],
  ['S', 'house', 'House & Disco'], ['T', 'techno', 'Techno'], ['D', 'dubtechno', 'Dub Techno'], ['E', 'trance', 'Trance & EDM'],
  ['B', 'dnb', 'Drum & Bass'], ['L', 'electronica', 'Electronica'], ['A', 'ambient', 'Ambient & Film'], ['G', 'dub', 'Reggae & Dub'],
];

(() => {
  // prefix: number+genres …; what is not listed fits any genre
  const TABLE = `
uad-: neve-vocal+RK
voc-: modern+PH trance+E
bass-: trance+E 808+H
inst-: acoustic+F crunch+K
lead-: supersaw+E acid+ST edm+E
mod-: lofi+O
ret-: trance+E
mst-: club+STE 011x+R 016x+P 017x+H 018x+STE 019x+H 020x+K 021x+K 027x+F 029x+F 030x+O 031x+A 032x+T 033x+D 034x+S 035x+B 036x+R 037x+R 038x+I 039x+W
 040x+P 041x+G 042x+A
fam-: 001+P 002+H 003+P 004+P 005+P 006+H 007+R 008+S 009+H 010+R 012+W 013+H 014+P 015+H 016+P 017+H 018+P 019+R 020+H 021+P 022+H 023+P 024+P
 025+P 026+S 027+W 028+H 029+H 030+T 031+P 032+T 033+H 034+L 035+H 036+T 037+S 038+H 039+L 040+P 041+T 042+H 043+T 044+R 045+H 046+L 047+R 048+L 049+S
 050+L 051+ST 052+H 053+D 054+S 055+RS 056+R 057+L 058+I 059+S 060+P 061+H 062+T 063+W 064+A 065+R 066+T 067+R 068+S 069+H 070+I 071+S 072+R 073+L
 074+H 075+P 076+PK 077+P 078+HR 079+L 080+I 081+HP 082+PL 083+H 084+PR 085+PI 086+PH 087+T 088+PK 089+PR 090+H 091+ST 092+S 093+P 094+T 096+H 097+S
 099+E
dub-: brootle+D send+D pad+D
lazi-: standard+PK indiepop+PI film+A edm+E
syn-: 001+HR 002+H 003+ST 004+SB 006+D 007+W 009+B 010+S 011+B 014+G 016+E 017+W 018+S 020+K 023+A 024+W 027+A 029+W 030+D 031+A 032+L 039+I 040+HO
 041+E 042+A 043+W 044+R 045+R 046+W 048+O 050+S 052+R 055+A 056+S 057+E 058+W 059+T 063+T 064+A 069+WS 070+IW 071+I 072+R 073+H 074+H 075+R 076+P
 077+T 078+I 079+S 080+OW 081+R 082+E 083+I 092+ST 096+PW 099+W
sd-: 109+A 112+O 114+G 116+A 125+O 131+O 134+A
ex-: 168+O
pcx-: 001+T 002+S 003+H 004+O 007+D 008+S 012+P 014+W 015+H 016+T 017+S 018+O 019+P 020+G 021+B 023+B 025+T
shk-: 033+O 034+S 035+G 037+S 038+P 039+T 040+A 041+R
rtx-: 047+G 050+W 051+K 055+G 056+W
bsx-: 068+K 069+R 071+H 074+R 075+G 077+T 078+B 079+O 085+K 086+H
mbx-: 093+H 094+ST 095+K 096+F
exx-: 103+O 110+W 118+O
stock-: 005+ST 006+F 009+P 010+H 011+O 014+T 019+E 022+G 025+O 038+IW 041+K 047+K 051+O 058+O
pro-: 001+H 002+H 003+K 004+K 005+K 006+P 007+P 008+P 009+P 011+P 014+P 015+F 016+K 021+H 025+H 026+P 027+K 028+H 029+F 030+P 031+F 032+P 033+R 034+R
 038+H 039+P 040+S 041+S 042+R 043+F 044+H 045+R 046+P 047+S 048+S 057+F 058+I 059+T 060+T 061+K 066+K 069+K
int-: 087+P 103+H 090+R 101+R 091+R 092+P 102+P 093+S 088+E 097+P 099+P 100+P 089+I 086+I 094+K 095+K 073+P 076+P 078+R 079+R 080+K 077+I 074+R 075+I
 081+L 107+P 108+P 111+H 112+H 113+P 114+H 115+I 116+I 117+I 118+H 119+H 120+P 121+P 122+P 123+H 124+H 125+H 126+P 127+K 128+K 129+R
 130+R 131+R 132+P 133+P 134+P 135+P 136+P 137+P 138+P 139+I 140+P 141+H 142+P 143+H 144+H 145+H 146+I 147+K 148+K 149+K 150+K 151+K
 152+K 153+K 154+K 155+K 156+HB 157+H 158+P 159+P 160+P 161+P 162+P 163+P 164+P 166+P 167+P 168+P 169+P 170+R 171+I 172+K 174+D 175+H
 176+H 177+H 178+P 179+P 180+P 182+R 183+R 184+R 185+F 186+F 187+F 188+F 189+P 190+P 191+P 192+H 193+H 194+H 195+H 196+P 197+P 198+T
 199+K 200+K 201+A 202+A
 018+S 019+F 020+R 022+I 023+R 024+I 028+K 032+P 033+H 049+E 050+R 034+S 035+F 036+R 037+I 039+E 040+I 043+R 044+S 045+K 053+R 055+H 056+S 057+P 058+D
 060+F 061+F 062+P 063+R 064+E 065+R 066+I 068+K 069+P 070+P 001+S 002+P 005+I 006+R 007+R 008+T 010+S 011+H 013+P 014+S 015+E`;
  // the UAD chains say what they are made of; this is what they are for
  const FOR = { 'uad-unison-vocal': 'vocals', 'uad-neve-vocal': 'vocals', 'uad-strip-vocal': 'vocals', 'uad-drumbus': 'drums', 'uad-smash': 'drums', 'uad-bass': 'bass',
    'uad-guitar': 'instr', 'uad-keys': 'instr', 'uad-synth': 'instr', 'uad-mixbus': 'mixbus', 'uad-master': 'master', 'uad-chamber': 'returns' };
  for (const t of CHAIN_TEMPLATES) if (FOR[t.id]) t.also = [...(t.also || []), FOR[t.id]];
  // every chain that brings its own instrument also stands under “With Instrument”
  for (const t of CHAIN_TEMPLATES) if (t.rubric !== 'synth' && t.slots.some(s => s.role === 'inst')) t.also = [...(t.also || []), 'synth'];
  const name = new Map(CHAIN_GENRES.map(([c, id]) => [c, id])), of = new Map();
  let prefix = '';
  for (const w of TABLE.trim().split(/\s+/)) {
    if (w.endsWith(':')) { prefix = w.slice(0, -1); continue; }
    const [n, g] = w.split('+');
    of.set(prefix + n, [...g].map(c => name.get(c)));
  }
  const old = new Set([...CHAIN_RUBRICS.filter(r => r.group === 'genre').map(r => r.id), ...name.values()]);
  for (const t of CHAIN_TEMPLATES) t.also = [...(t.also || []).filter(x => !old.has(x)), ...(of.get(t.id) || [])];
  for (let i = CHAIN_RUBRICS.length - 1; i >= 0; i--) if (CHAIN_RUBRICS[i].group === 'genre') CHAIN_RUBRICS.splice(i, 1);
  for (const [, id, label] of CHAIN_GENRES) CHAIN_RUBRICS.push({ id, name: label, group: 'genre' });
  if (typeof globalThis !== 'undefined') globalThis.CHAIN_GENRE_IDS = [...of.keys()];      // for the tests
})();

const GENRE_IDS = new Set(CHAIN_GENRES.map(g => g[1]));
/** Is the chain made for this genre? '' = every chain, 'any' = the ones without a genre of their own. */
const inGenre = (t, g) => !g || (g === 'any' ? !(t.also || []).some(x => GENRE_IDS.has(x)) : (t.also || []).includes(g));
