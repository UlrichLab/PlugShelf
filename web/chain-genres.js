'use strict';
/* PlugShelf – the genre of every chain, in one place. Loaded after all chain files.
   A song belongs to the genre of the song, a technique to the style it is typical for. A chain that works for
   everything has no genre here and stands under "All-round" – better than a genre it does not belong to. */
const CHAIN_GENRES = [
  ['P', 'pop', 'Pop'], ['H', 'hiphop', 'Hip-Hop & Trap'], ['R', 'rnb', 'R&B, Soul & Funk'], ['K', 'rock', 'Rock & Metal'],
  ['I', 'indie', 'Indie & Alt'], ['F', 'folk', 'Country & Folk'], ['O', 'lofi', 'Lo-fi'], ['W', 'synthwave', 'Synthwave & 80s'],
  ['S', 'house', 'House & Disco'], ['T', 'techno', 'Techno'], ['D', 'dubtechno', 'Dub Techno'], ['E', 'trance', 'Trance & EDM'],
  ['B', 'dnb', 'Drum & Bass'], ['L', 'electronica', 'Electronica'], ['A', 'ambient', 'Ambient & Film'], ['G', 'dub', 'Reggae & Dub'],
];

(() => {
  // prefix: number+genres …; what is not listed fits any genre
  const TABLE = `
uad-: neve-vocal+KR
voc-: modern+PH trance+E
bass-: trance+E 808+H
inst-: crunch+K acoustic+F
lead-: supersaw+E acid+TS edm+E
mod-: lofi+O
ret-: trance+E
mst-: club+ES
dub-: brootle+D send+D pad+D
lazi-: standard+PK indiepop+IP film+A edm+E
fam-: 001+PR 002+HR 003+PR 004+PR 005+P 006+H 007+R 008+SP 009+H 010+RP 011+R 012+PW 013+H 014+PS 015+H 016+PR 017+H 018+P 019+R 020+HP
 021+PR 022+H 023+PI 024+P 025+HP 026+S 027+PW 028+HO 029+H 030+T 031+PR 032+T 033+H 034+L 035+H 036+T 037+PS 038+H 039+B 040+PR
 041+TL 042+H 043+T 044+RP 045+H 046+B 047+RP 048+L 049+SH 050+L 051+ST 052+H 053+D 054+S 055+RS 056+R 057+LA 058+I 059+SE 060+P
 061+HO 062+T 063+W 064+AW 065+R 066+TL 067+R 068+S 069+HL 070+IF 071+SL 072+R 073+LS 074+HR 075+PW 076+PK 077+P 078+HR 079+LS 080+PI
 081+HP 082+PL 083+H 084+PR 085+I 086+PH 087+TD 088+PK 089+PR 090+H 091+ST 092+S 093+PK 094+DT 095+P 096+H 097+S 098+PR 099+E
syn-: 001+R 002+H 003+TS 004+B 005+HB 006+D 007+W 008+L 009+BE 010+S 011+B 012+PS 013+LI 014+GD 015+W 016+E 017+W 018+S 019+WP 020+KI
 021+LI 022+L 023+A 024+PW 025+L 026+PL 027+AW 028+WS 029+WP 030+D 031+A 032+LA 033+P 034+PW 035+PW 036+WP 037+W 038+AL 039+I 040+OH
 041+E 042+A 043+W 044+R 045+R 046+PRW 047+RK 048+OH 049+P 050+S 051+PW 052+R 053+WP 054+W 055+AL 056+S 057+E 058+W 059+T 060+L
 061+L 062+L 063+ST 064+A 065+A 066+A 067+PR 068+PA 069+SW 070+WI 071+I 072+R 073+H 074+H 075+R 076+P 077+T 078+IL 079+RS 080+WO
 081+R 082+E 083+IW 084+L 085+LT 086+IL 087+AW 088+I 090+E 091+T 092+T 093+T 094+TS 095+L 096+PW 097+PW 098+DT 099+PW 100+WI
sd-: 101+EST 103+A 104+A 105+A 109+A 110+L 112+O 113+L 114+G 116+A 118+A 119+L 120+A 121+L 123+EB 124+A 125+O 127+A 131+O 133+A 134+A 135+L 137+L 138+A
ex-: 143+A 147+L 168+O
exx-: 102+L 111+A 118+O 120+A
mst-: 001x+KP 002x+PI 003x+KI 010x+KH 011x+R 015x+KP 016x+P 017x+H 018x+EST 019x+H 020x+K 021x+K 025x+PH 027x+F 028x+A 029x+FI 030x+O 031x+A
 032x+T 033x+D 034x+S 035x+B 036x+R 037x+R 038x+I 039x+W 040x+P 041x+G 042x+A 051x+KH
pcx-: 001+T 002+S 003+H 004+OH 005+ST 006+ST 007+D 008+S 009+TL 012+P 013+H 014+WP 015+H 016+T 017+S 018+O 019+PK 020+G 021+B 022+KI 023+BH 024+E
 025+T 026+PE 027+K 028+ST 029+ST
shk-: 031+S 033+O 034+S 035+G 037+S 038+P 039+T 040+A 041+R
rtx-: 046+A 047+GD 049+R 050+WP 051+K 055+GK 059+A 061+K 063+PH 064+A 065+P
bsx-: 068+K 069+R 071+H 073+K 074+R 075+G 076+SE 077+T 078+B 079+O 080+K 081+B 082+F 083+PW 085+K 086+H
mbx-: 088+KH 092+P 093+H 094+STE 095+K 096+F
stock-: 003+P 005+STE 006+FK 008+TL 009+P 010+H 011+O 013+K 014+T 017+K 018+I 019+E 022+DG 023+ST 024+A 025+HO 026+P 027+PL 028+L 031+H 034+K 035+IK
 038+IW 039+K 041+K 042+K 043+K 044+I 045+I 046+I 047+K 048+L 049+L 050+L 051+OG 055+K 057+P 058+O 059+PK
pro-: 001+H 002+H 003+K 004+K 005+K 006+P 007+PR 008+P 009+P 010+PR 011+PR 012+P 013+KP 014+P 015+F 016+K 017+PR 018+RK 019+RL 020+IP
 021+H 022+PH 023+PI 024+FP 025+HR 026+P 027+KP 028+HK 029+F 030+P 031+FI 032+P 033+RP 034+RP 035+KP 036+K 037+K 038+HR 039+P 040+S
 041+S 042+RP 043+FI 044+HK 045+RP 046+P 047+S 048+S 049+P 050+KP 051+PI 052+PI 053+HR 054+PR 055+PR 056+PR 057+F 058+I 059+T 060+T
 061+K 062+PI 063+IP 064+PR 065+PR 066+FK 067+FK 068+FK 069+K 070+KH
int-: 001+SP 002+P 005+IK 006+HR 007+RP 008+T 010+SP 011+H 013+P 014+SE 015+EP 016+PH 018+SP 019+F 020+RP 022+I 023+R 024+IL 028+K 032+PS 033+H
 034+SP 035+F 036+RP 037+I 039+EP 040+IK 043+RP 044+SP 045+K 049+EP 050+R 053+RP 055+H 056+SP 057+PS 058+D 060+F 061+F 062+P 063+RP 064+EP
 065+R 066+I 068+K 069+PS 070+PS 073+P 074+RP 075+I 076+PS 077+IK 078+RH 079+RP 080+K 086+I 087+PS 088+EP 089+IK 090+HR 091+RP 092+PE 093+SP
 094+K 095+K 097+PS 099+P 100+P 101+RH 102+PE 103+H`;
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
