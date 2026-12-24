'use strict';
/* PlugShelf – what the tab Freq Charts knows about frequencies. Ranges come from the sources in AN_SRC, in own words; where they
   disagree, every source keeps its own number. The curves of the instruments are examples drawn from these ranges, not recordings. */

const AN_SRC = {
  hits: ['Pestana, Ma, Reiss, Barbosa & Black: Spectral Characteristics of Popular Commercial Recordings 1950–2010 (AES 135, 2013)', 'https://joshreiss.github.io/documents/2013/Pestana%20Ma%20Reiss%20-%20AES135.pdf'],
  ow: ['Bobby Owsinski: magic frequencies, from The Mixing Engineer’s Handbook', 'https://bobbyowsinskiblog.com/magic-frequencies/'],
  ow6: ['Bobby Owsinski: six trouble frequencies', 'https://bobbyowsinskiblog.com/?p=41'],
  iz: ['iZotope: EQ cheat sheet', 'https://www.izotope.com/en/learn/eq-cheat-sheet.html'],
  izv: ['iZotope: How to EQ vocals', 'https://www.izotope.com/en/learn/how-to-eq-vocals.html'],
  ff: ['FabFilter: frequency range characteristics', 'https://www.fabfilter.com/learn/equalization/frequency-range-characteristics/'],
  mtm: ['Mastering The Mix: understanding the different frequency ranges', 'https://www.masteringthemix.com/blogs/learn/understanding-the-different-frequency-ranges'],
  au: ['Audient: frequency ranges explained', 'https://audient.com/tutorial/frequency-ranges-explained/'],
  lr: ['LANDR: sound frequency and EQ', 'https://blog.landr.com/sound-frequency-eq'],
  du: ['Home Recording For Dummies: EQ guidelines', 'https://dummies.com/article/home-recording-eq-frequency-guidelines-179779'],
  sb: ['Sonicbids: EQ cheat sheet for every common instrument', 'https://blog.sonicbids.com/the-ultimate-eq-cheat-sheet-for-every-common-instrument'],
  hp: ['HyperPhysics, Georgia State University: ranges of orchestral instruments', 'https://hyperphysics.gsu.edu/hbase/Music/orchins.html'],
  hpv: ['HyperPhysics: the voice and the singer’s formant', 'https://hyperphysics.gsu.edu/hbase/Music/singfor.html'],
  lt: ['LibreTexts, From Ear to Engineer: instrument ranges', 'https://human.libretexts.org/Workbench/From_Ear_to_Engineer/03%3A_Psychoacoustics/3.05%3A_Instrument_Ranges'],
};

/** The six parts of the spectrum, side by side. */
const AN_PARTS = [['Sub', 20, 60], ['Bass', 60, 250], ['Low mids', 250, 500], ['Mids', 500, 2000], ['Upper mids', 2000, 6000], ['Highs', 6000, 20000]];

/** Where a sound gets its character: [from, to], an example frequency, what too much and too little sound like, and what helps. */
const AN_ZONES = [
  { id: 'rumble', name: 'Rumble', lo: 20, hi: 40, ex: 30, much: 'Rumbling, wasted level, a limiter that works for nothing', little: 'Rarely missed – most speakers do not play it', tip: 'High-pass everything that does not need it. Leave kick, sub and 808 alone.', src: [['mtm', 'high-passes 20–60'], ['sb', 'below 100 on vocals'], ['iz', 'below 80 on snares, 40 in rooms']] },
  { id: 'punch', name: 'Punch', lo: 50, hi: 110, ex: 80, much: 'Boomy, kick and bass cover each other', little: 'Thin, no weight', tip: 'Decide who owns this range: the kick or the bass. Move the other one up or duck it.', src: [['ow', 'kick 80–100, bass 50–80'], ['iz', 'kick 60–80'], ['sb', 'kick 60–100'], ['ff', '50–125']] },
  { id: 'warmth', name: 'Warmth', lo: 110, hi: 240, ex: 180, much: 'Boomy, woolly', little: 'Thin, cold', tip: 'Small, wide moves of 1–2 dB. Tape and tubes add warmth here without an EQ.', src: [['ow', 'fullness at 120 for voices, 120–240 for snares'], ['du', '100–250 depending on the instrument'], ['mtm', '60–250'], ['izv', '100–400 body of a voice']] },
  { id: 'mud', name: 'Mud', lo: 200, hi: 400, ex: 300, much: 'Muddy, veiled – many instruments pile up here', little: 'Hollow, without body', tip: 'Cut on the parts that are not in front, wide, 2–3 dB. Rarely on all of them.', src: [['ow6', '200'], ['ff', '125–350'], ['mtm', '250–500'], ['iz', 'strings and piano 200–500, bass 300–500'], ['du', '100–200, voices 200–250']] },
  { id: 'boxy', name: 'Boxy', lo: 350, hi: 650, ex: 450, much: 'Like out of a cardboard box, mostly drums and rooms', little: 'Scooped, distant', tip: 'Kick and toms often take a cut of 3–6 dB here.', src: [['ow6', '300–500'], ['iz', 'kick 200–500, snare 300–500'], ['ff', '350–500'], ['du', 'kick 400–600'], ['lr', '500–1000']] },
  { id: 'nasal', name: 'Nasal', lo: 800, hi: 1500, ex: 1000, much: 'Nasal, honky, like a telephone', little: 'Parts lose their pitch on small speakers', tip: 'A narrower cut on the one voice or guitar that honks.', src: [['ow6', '1000–1500'], ['sb', '800–1000'], ['mtm', '1000–2000'], ['izv', '800–1500'], ['iz', '500–1200']] },
  { id: 'harsh', name: 'Harsh', lo: 2000, hi: 4000, ex: 3000, much: 'Hard, tiring – the ear is most sensitive here', little: 'Soft, parts do not cut through', tip: 'A dynamic EQ takes it back only when it gets hard.', src: [['ff', '1500–4000'], ['mtm', '2000–6000'], ['iz', 'strings 1000–4000, piano 2000–4000'], ['sb', 'guitars 1000–2000']] },
  { id: 'presence', name: 'Presence', lo: 3500, hi: 6000, ex: 4000, much: 'Pushy, close to sharp', little: 'Far away, words are hard to understand', tip: 'A wide lift of 1–2 dB brings a voice forward – or cut the same place in the guitars and synths.', src: [['ow6', '4000–6000'], ['ow', 'voice 5000, guitars 1500–5000'], ['mtm', '2000–6000'], ['izv', '1500–5000'], ['du', '2000–5000'], ['au', '5000–6000']] },
  { id: 'sibilance', name: 'Sibilance', lo: 5500, hi: 9000, ex: 7000, much: 'Sharp “s” and “t”, splashy hi-hats', little: 'Lisping, dull words', tip: 'A de-esser, not an EQ: it only works on the “s”.', src: [['ow', '4000–7000'], ['izv', '5000–8000'], ['mtm', '6000–8000'], ['ff', '6000–9000'], ['du', '7500–10000']] },
  { id: 'brilliance', name: 'Brilliance', lo: 8000, hi: 12000, ex: 10000, much: 'Hissing, glassy', little: 'Dull, matt, like behind a curtain', tip: 'A gentle shelf from about 8 kHz, or an exciter when there is nothing left to lift.', src: [['ow', 'cymbals 8000–10000'], ['ff', '9000–16000'], ['izv', '8000–12000'], ['iz', 'cymbals 8000–12000'], ['mtm', '6000–20000']] },
  { id: 'air', name: 'Air', lo: 12000, hi: 20000, ex: 14000, much: 'Noise and hiss come up', little: 'Closed, less open', tip: 'A wide shelf, 1–2 dB. Not everyone hears it – compare with a record you know.', src: [['izv', '12000–20000'], ['lr', '12000–20000'], ['ow', 'voice 10000–15000'], ['au', '6000–20000']] },
];
const anZone = id => AN_ZONES.find(z => z.id === id);

/* Instruments. curve: [Hz, dB against pink noise]. keys: [from, to, kind, what] – kind: low (pitch and body), bad (often trouble),
   cut (attack, presence), air. est: the sources give few or no own numbers. */
const AN_GROUPS = [['voice', 'Voices'], ['drums', 'Drums'], ['bass', 'Bass'], ['band', 'Guitars & keys'], ['synth', 'Synths & space'], ['orch', 'Orchestra']];
const AN_INST = [
  { id: 'mvox', name: 'Male vocal', g: 'voice', c: '#ff9a3c', curve: [[65, -42], [90, -16], [125, -4], [200, -1], [400, -1], [700, -3], [1200, -5], [2600, -4], [3600, -4], [5000, -7], [7000, -9], [10000, -14], [15000, -22], [20000, -34]],
    keys: [[90, 300, 'low', 'Pitch and body; fullness near 120–150'], [200, 250, 'bad', 'Boomy, muddy'], [800, 1500, 'bad', 'Nasal'], [2500, 5000, 'cut', 'Clarity and presence'], [5000, 8000, 'bad', '“S” sounds'], [10000, 15000, 'air', 'Air']], src: ['ow', 'du', 'izv', 'hpv'] },
  { id: 'fvox', name: 'Female vocal', g: 'voice', c: '#ff6fae', est: 'Most guides give one set of numbers for all voices. Only the pitch is known separately: speaking about 210 Hz against 125 Hz, a soprano sings about 250–1050 Hz.', curve: [[120, -46], [170, -18], [215, -5], [300, -1], [500, 0], [900, -2], [1500, -4], [3000, -3], [4500, -5], [7500, -7], [11000, -12], [16000, -20], [20000, -30]],
    keys: [[200, 500, 'low', 'Pitch and body'], [250, 400, 'bad', 'Boomy – a little higher than with male voices'], [900, 1500, 'bad', 'Nasal'], [3000, 5500, 'cut', 'Clarity and presence'], [6000, 9000, 'bad', '“S” sounds'], [10000, 16000, 'air', 'Air']], src: ['hpv', 'lt', 'izv', 'sb'] },
  { id: 'bvox', name: 'Backing vocals', g: 'voice', c: '#c98bff', est: 'No own numbers in the sources: a lead vocal with less body and less presence, so it stays behind.', curve: [[150, -44], [220, -18], [320, -8], [600, -7], [1200, -9], [2500, -10], [4000, -11], [7000, -13], [11000, -14], [16000, -20], [20000, -30]],
    keys: [[250, 700, 'low', 'Body – often cut below 200'], [3000, 5000, 'bad', 'Leave this to the lead vocal'], [9000, 16000, 'air', 'Air instead of presence']], src: ['izv', 'ow'] },

  { id: 'kick', name: 'Kick', g: 'drums', c: '#ff5a5a', curve: [[25, -30], [40, -4], [60, 6], [90, 3], [150, -5], [300, -16], [500, -21], [1200, -19], [3200, -9], [6000, -16], [12000, -28], [20000, -44]],
    keys: [[45, 100, 'low', 'Weight and punch'], [100, 200, 'low', 'Knock'], [300, 600, 'bad', 'Boxy'], [2500, 5000, 'cut', 'Beater, click']], src: ['ow', 'iz', 'sb', 'du'] },
  { id: 'snare', name: 'Snare', g: 'drums', c: '#ffcf4a', curve: [[80, -36], [120, -12], [200, 0], [300, -5], [500, -10], [900, -10], [2500, -8], [4000, -8], [8000, -12], [12000, -17], [20000, -30]],
    keys: [[120, 250, 'low', 'Body, fatness'], [400, 1000, 'bad', 'Ring, boxy, papery'], [2000, 5000, 'cut', 'Attack, crack'], [8000, 12000, 'air', 'Snap, wires']], src: ['ow', 'iz', 'du', 'sb'] },
  { id: 'clap', name: 'Clap', g: 'drums', c: '#ffe08a', est: 'No own numbers in the sources: drawn like a snare without its low body.', curve: [[200, -44], [400, -22], [700, -10], [1100, -6], [1800, -7], [3500, -10], [7000, -13], [12000, -19], [20000, -32]],
    keys: [[700, 1500, 'low', 'Body'], [1500, 3000, 'bad', 'Hard'], [3000, 8000, 'cut', 'Attack']], src: ['iz'] },
  { id: 'toms', name: 'Toms', g: 'drums', c: '#ff8f6b', curve: [[45, -28], [80, -4], [130, -1], [250, -6], [450, -13], [1000, -16], [4000, -12], [7000, -17], [10000, -26], [20000, -44]],
    keys: [[60, 125, 'low', 'Floor tom'], [100, 300, 'low', 'Rack toms'], [300, 1000, 'bad', 'Boxy, muddy'], [3000, 7000, 'cut', 'Attack']], src: ['ow', 'iz', 'du', 'sb'] },
  { id: 'hats', name: 'Hi-hats', g: 'drums', c: '#7ff0e0', curve: [[180, -46], [400, -32], [900, -28], [2000, -22], [4000, -14], [7000, -9], [10000, -8], [14000, -11], [20000, -19]],
    keys: [[200, 300, 'bad', 'Clang, spill – high-pass'], [3000, 7000, 'bad', 'Harsh'], [8000, 12000, 'air', 'Sparkle']], src: ['ow', 'sb', 'iz', 'du'] },
  { id: 'cym', name: 'Cymbals', g: 'drums', c: '#a8e6ff', curve: [[120, -46], [250, -27], [600, -22], [1500, -18], [4000, -12], [8000, -9], [12000, -9], [16000, -13], [20000, -19]],
    keys: [[150, 300, 'bad', 'Rumble, clang'], [1000, 2000, 'bad', 'Trashy'], [3500, 4500, 'bad', 'Harsh'], [8000, 14000, 'air', 'Sparkle, air']], src: ['ow', 'du', 'sb', 'iz'] },
  { id: 'perc', name: 'Percussion', g: 'drums', c: '#d6b06a', curve: [[80, -38], [180, -12], [300, -11], [700, -17], [2000, -14], [5000, -11], [9000, -13], [14000, -20], [20000, -32]],
    keys: [[180, 350, 'low', 'Congas, bongos'], [200, 260, 'bad', 'Ring'], [2500, 6000, 'cut', 'Slap, attack'], [8000, 14000, 'air', 'Shakers']], src: ['ow', 'du'] },

  { id: 'bassg', name: 'Bass guitar', g: 'bass', c: '#4f8dff', curve: [[28, -26], [41, -4], [60, 3], [100, 4], [180, 0], [300, -6], [700, -9], [1500, -15], [2800, -17], [5000, -26], [10000, -46]],
    keys: [[40, 200, 'low', 'Pitch and weight'], [200, 500, 'bad', 'Mud'], [700, 1000, 'cut', 'Notes on small speakers'], [2000, 5000, 'cut', 'Fingers, pick, strings']], src: ['ow', 'iz', 'sb', 'ff', 'du'] },
  { id: 'synb', name: 'Synth bass', g: 'bass', c: '#6b6bff', est: 'Few own numbers in the sources; depends on the patch.', curve: [[25, -20], [40, 2], [60, 5], [110, 3], [220, -3], [500, -10], [1200, -13], [3000, -20], [7000, -34], [12000, -48]],
    keys: [[35, 120, 'low', 'Weight'], [150, 400, 'bad', 'Mud'], [700, 2500, 'cut', 'Bite, filter']], src: ['au', 'ow'] },
  { id: '808', name: '808 & sub', g: 'bass', c: '#9a4dff', est: 'Few own numbers in the sources; the sub sits below 60 Hz.', curve: [[20, -16], [32, 3], [50, 7], [70, 3], [120, -6], [250, -15], [600, -22], [1500, -28], [4000, -40]],
    keys: [[30, 65, 'low', 'Sub'], [100, 250, 'low', 'Audible on small speakers when it is driven']], src: ['au', 'sb'] },

  { id: 'agtr', name: 'Acoustic guitar', g: 'band', c: '#b8e05a', curve: [[60, -38], [82, -14], [120, -6], [200, -4], [400, -7], [1000, -11], [2500, -9], [5000, -10], [8000, -12], [12000, -17], [20000, -34]],
    keys: [[80, 250, 'low', 'Fullness'], [120, 300, 'bad', 'Boom'], [800, 1000, 'bad', 'Boxy'], [2000, 5000, 'cut', 'Pick, presence'], [7000, 12000, 'air', 'Strings, air']], src: ['ow', 'iz', 'du', 'sb'] },
  { id: 'egtr', name: 'Electric guitar', g: 'band', c: '#58c26a', curve: [[60, -38], [82, -16], [120, -6], [250, -2], [500, -3], [1000, -5], [2000, -4], [3500, -5], [5000, -10], [8000, -25], [14000, -46]],
    keys: [[150, 500, 'low', 'Body'], [80, 110, 'bad', 'Leave to the bass'], [1000, 2000, 'bad', 'Honky'], [1500, 5000, 'cut', 'Presence, bite']], src: ['ow', 'iz', 'du', 'sb'] },
  { id: 'piano', name: 'Piano', g: 'band', c: '#e8e2d0', curve: [[25, -42], [45, -20], [80, -8], [150, -4], [300, -3], [700, -7], [1500, -10], [3000, -11], [5000, -15], [9000, -25], [16000, -44]],
    keys: [[80, 200, 'low', 'Fullness'], [200, 500, 'bad', 'Mud'], [2500, 5000, 'cut', 'Attack, presence']], src: ['ow', 'iz', 'du', 'lt'] },
  { id: 'organ', name: 'Organ', g: 'band', c: '#c58f5c', curve: [[45, -30], [80, -8], [160, -4], [300, -4], [600, -6], [1200, -9], [2500, -11], [5000, -15], [9000, -28], [16000, -46]],
    keys: [[80, 240, 'low', 'Fullness, body'], [300, 500, 'bad', 'Thick'], [2000, 5000, 'cut', 'Presence']], src: ['ow', 'sb'] },

  { id: 'lead', name: 'Lead synth', g: 'synth', c: '#ff4fd8', curve: [[90, -44], [150, -20], [300, -7], [500, -4], [1000, -4], [2000, -3], [3500, -3], [6000, -7], [10000, -12], [16000, -22], [20000, -32]],
    keys: [[400, 600, 'low', 'Thickness'], [1000, 2000, 'cut', 'Bite'], [3000, 6000, 'cut', 'Presence – where the vocal lives too']], src: ['sb', 'au', 'mtm'] },
  { id: 'pads', name: 'Pads', g: 'synth', c: '#5ad1c8', est: 'Hardly any own numbers in the sources: synths get muddy at 400–600 Hz, the shine of rooms and reverbs is at 5–12 kHz.', curve: [[60, -38], [120, -14], [200, -6], [400, -4], [800, -7], [2000, -11], [5000, -14], [10000, -17], [16000, -25], [20000, -34]],
    keys: [[150, 800, 'low', 'Body'], [400, 600, 'bad', 'Muddy'], [5000, 12000, 'air', 'Shine']], src: ['sb', 'lr'] },
  { id: 'space', name: 'Ambience & reverb', g: 'synth', c: '#8fa3c7', curve: [[120, -42], [250, -20], [500, -11], [1000, -10], [2500, -12], [5000, -14], [9000, -18], [14000, -26], [20000, -38]],
    keys: [[100, 500, 'bad', 'Mud – high-pass the return'], [800, 3000, 'bad', 'Harsh'], [7000, 12000, 'air', 'Shine, can get sharp']], src: ['iz', 'lr'] },

  { id: 'vln', name: 'Violins', g: 'orch', c: '#f2a65a', curve: [[150, -46], [196, -18], [300, -6], [600, -4], [1200, -6], [2500, -7], [4000, -10], [8000, -14], [12000, -20], [20000, -38]],
    keys: [[196, 2637, 'low', 'Notes it can play'], [1000, 4000, 'bad', 'Harsh when it is too much'], [6000, 10000, 'air', 'Bow noise, scratchy']], src: ['hp', 'iz', 'ff', 'ow'] },
  { id: 'vla', name: 'Violas & cellos', g: 'orch', c: '#c7683c', curve: [[45, -40], [65, -14], [110, -5], [220, -3], [450, -6], [1000, -11], [2500, -15], [5000, -21], [10000, -34], [16000, -48]],
    keys: [[65, 1047, 'low', 'Notes they can play'], [200, 500, 'bad', 'Mud'], [1000, 4000, 'cut', 'Presence']], src: ['hp', 'iz'] },
  { id: 'dbass', name: 'Double basses', g: 'orch', c: '#7a86ff', curve: [[28, -34], [41, -6], [65, 0], [110, 0], [200, -6], [400, -14], [900, -20], [2000, -26], [5000, -40]],
    keys: [[41, 247, 'low', 'Notes they can play'], [700, 1000, 'cut', 'Bow, definition']], src: ['hp'] },
  { id: 'wood', name: 'Woodwinds', g: 'orch', c: '#9fd46b', curve: [[50, -44], [100, -22], [230, -10], [450, -6], [900, -8], [1500, -10], [3000, -14], [6000, -21], [11000, -31], [20000, -46]],
    keys: [[58, 262, 'low', 'Bassoon, clarinet'], [262, 2093, 'low', 'Flute, oboe'], [800, 3000, 'cut', 'The colour of oboe and clarinet']], src: ['hp'] },
  { id: 'brass', name: 'Brass', g: 'orch', c: '#ffd24a', curve: [[50, -40], [80, -14], [160, -5], [350, -3], [700, -4], [1300, -5], [2500, -8], [5000, -14], [9000, -22], [16000, -40]],
    keys: [[62, 932, 'low', 'Notes: trombone, horn, trumpet'], [500, 800, 'bad', 'Honky'], [1000, 5000, 'cut', 'Attack, piercing near 5000']], src: ['hp', 'iz', 'ow', 'du'] },
  { id: 'timp', name: 'Timpani', g: 'orch', c: '#e0605a', est: 'Only the notes are from a source, the rest is an example.', curve: [[50, -30], [87, -3], [140, -1], [250, -6], [500, -16], [1200, -24], [3000, -30], [8000, -46]],
    keys: [[87, 349, 'low', 'Notes']], src: ['hp'] },
  { id: 'harp', name: 'Harp', g: 'orch', c: '#d9c6ff', est: 'Only the notes are from a source, the rest is an example.', curve: [[28, -40], [60, -20], [130, -11], [300, -8], [700, -11], [1500, -15], [3500, -20], [8000, -30], [16000, -46]],
    keys: [[31, 3322, 'low', 'Notes']], src: ['hp'] },
];
const anInst = id => AN_INST.find(i => i.id === id);

/** Several at once, to see how they stack. */
const AN_SETS = [
  ['Pop song', ['kick', 'snare', 'hats', 'synb', 'agtr', 'piano', 'pads', 'fvox', 'bvox']],
  ['Rock band', ['kick', 'snare', 'toms', 'cym', 'bassg', 'egtr', 'mvox']],
  ['Hip-hop', ['kick', '808', 'clap', 'hats', 'piano', 'mvox']],
  ['Techno', ['kick', '808', 'clap', 'hats', 'perc', 'lead', 'pads', 'space']],
  ['Orchestra', ['vln', 'vla', 'dbass', 'wood', 'brass', 'timp', 'harp']],
  ['Kick & bass', ['kick', 'bassg']],
  ['Lead vocal & guitars', ['mvox', 'egtr', 'agtr']],
];

/* The average of 772 number-one hits against pink noise: about 5 dB down per octave from 100 to 4000 Hz (pink noise: 3), steeper above,
   a steep drop below 60 Hz. Genres: the slope between 100 and 10000 Hz from the same study;
   the last number, how much more or less there is below 150 Hz, is an estimate. */
const AN_HITS = [[20, -20], [30, -8], [42, 1], [60, 7], [100, 6.6], [200, 4.6], [500, 2], [1000, 0], [2000, -2], [4000, -4], [6300, -5.8], [10000, -8.5], [14000, -13], [20000, -26]];
const AN_GENRES = [['all', 'Radio, charts (all styles)', null, 0], ['pop', 'Pop', -.9433, 0], ['hiphop', 'Hip-Hop', -.8141, 6], ['electronic', 'Techno, House, Electronic', -.7461, 5], ['rnb', 'R&B', -1.0336, -2], ['soul', 'Soul', -1.0303, 0],
  ['jazz', 'Jazz', -1.2929, -3], ['rock', 'Rock', -.9793, 0], ['disco', 'Disco', -.8042, 0], ['folk', 'Folk', -1.1824, 0], ['pink', 'No style (pink noise)', null, 0]];

if (typeof module !== 'undefined') module.exports = { AN_SRC, AN_PARTS, AN_ZONES, AN_GROUPS, AN_INST, AN_SETS, AN_HITS, AN_GENRES };
