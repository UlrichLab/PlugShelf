// The Builder: parameters in groups a person would look for, and which macros are free.
const vm = require('vm'), fs = require('fs'), assert = require('assert');
const ctx = vm.createContext({ console, assert, $: () => ({ addEventListener() {} }), S: { famBy: new Map([['a', { name: 'Pro-Q 4' }]]) }, C: {}, plainName: s => String(s || '').toLowerCase(), pathsOf: ch => ch.paths || [] });
vm.runInContext(fs.readFileSync('web/builder.js', 'utf8'), ctx, { filename: 'builder' });
vm.runInContext(fs.readFileSync('web/app.js', 'utf8').match(/^const autoGainDue.*$/m)[0].replace('const', 'var'), ctx);
vm.runInContext(fs.readFileSync('web/chain-list.js', 'utf8').match(/^function setChainView[\s\S]*?^}/m)[0], ctx);
vm.runInContext(`
const g = (...t) => knobGroups(t.map((title, id) => ({ id, title, steps: 0 }))).map(([n, l]) => n + '=' + l.map(p => p.title).join('|')).join(' ; ');
assert.equal(g('Band 1 Gain', 'Band 1 Frequency', 'Band 2 Gain', 'Band 2 Q', 'Output Level'), 'Band 1=Band 1 Gain|Band 1 Frequency ; Band 2=Band 2 Gain|Band 2 Q ; Level & mix=Output Level');
assert.equal(g('Threshold', 'Ratio', 'Bypass', 'Zebra', 'Low Gain', 'Input Gain', 'Mix'), 'Dynamics=Threshold|Ratio ; EQ & filter=Low Gain ; Level & mix=Input Gain|Mix ; Switches=Bypass ; Other=Zebra');
assert.equal(g('Comp In', 'Comp Amount', 'Comp Speed', 'Hi 8 kHz'), 'Comp=Comp In|Comp Amount|Comp Speed ; EQ & filter=Hi 8 kHz');
assert.equal([shortIn('Band 1', 'Band 1 Gain'), shortIn('Dynamics', 'Threshold'), shortIn('Comp', 'Comp')].join(), 'Gain,Threshold,Comp');
const sp = knobSpots([{ i: 0, x: 0, y: 0, w: .2, h: .2 }, { i: 1, x: .01, y: 0, w: .2, h: .2 }, { i: 2, x: .05, y: .05, w: .05, h: .05 }]);
assert.equal(JSON.stringify(sp.map(s => s.ps)), '[[0,1],[2]]');      // two at one place, and the small one on top
const pl = ['Bypass', 'Mix', 'Threshold', 'Ratio', 'Trim', 'Band 1 Gain', 'Band 1 Q', 'Fader'].map((title, id) => ({ id, title, steps: title === 'Bypass' ? 1 : 0 }));
const pk = (ps, x, y, w, h) => ({ ps, x, y, w, h });
assert.equal(mainKnobs([pk([0], 0, 0, .5, .5), pk([1], .8, .5, .2, .2), pk([3], .5, .5, .21, .2), pk([2], .1, .5, .3, .3), pk([4], 0, .9, .05, .05), pk([5, 6], .3, .1, .3, .3), pk([7], .9, 0, .05, .9)], pl, 700, 700).map(p => p.title).join(), 'Threshold,Ratio,Mix');
assert.equal(mainKnobs([], pl, 700, 700).length, 0);
// a drum machine: the eighth part uses the knobs of the first; bands with places of their own share nothing
const drum = ['P1 Pitch', 'P1 Decay', 'P1 Level', 'P2 Pitch', 'P3 Pitch', 'P3 Send', 'Level'].map(title => ({ title })), da = [pk([0]), pk([1]), pk([2])];
sharePlaces(da, drum); assert.equal(JSON.stringify(da.map(k => k.ps)), '[[0,3,4],[1],[2]]');
const eq = [1, 2, 3].flatMap(b => ['Gain', 'Freq', 'Q'].map(k => ({ title: 'Band ' + b + ' ' + k }))), ea = [0, 1, 2, 3].map(i => pk([i]));
sharePlaces(ea, eq); assert.equal(ea.every(k => k.ps.length === 1), true);
const list = [{ id: 1, name: 'Gain' }], s = { family: 'a', own: { family: 'a', list } };
assert.equal(ownKnobs(s), list);
assert.equal(ownKnobs({ ...s, family: 'b' }), null);                                   // another plugin by dice: PlugShelf chooses again
assert.equal(ownKnobs({ family: 'a', want: { name: 'pro-q 4' }, own: { list } }), list);  // from a file: known by name
assert.equal(macrosTaken({ slots: [s, { ...s }], paths: [1, 2] }, s), 3);
Object.assign(globalThis, { st: { built: { name: 'mine' } }, settings: () => st, persistChain() {}, saveUser() {}, renderChains() {}, syncSearch() {}, $: () => ({}) });
C.chain = { name: 'chosen', browsed: true }; C.history = [];
setChainView('chain', true); assert.equal([C.chain.name, st.built, C.history.length].join(), 'chosen,,1');      // the own rack waits in Back
st.built = { name: 'mine' }; setChainView('chain'); assert.equal(C.chain.name, 'mine');
assert.equal([[{ installed: false }, {}], [{ installed: true, current: false }, { autoGainSet: true }], [{ installed: true, current: true }, {}], [{ installed: false }, { autoGainSet: true }], [{ installed: false }, { autoGain: false }]].map(x => +autoGainDue(...x)).join(''), '11000');
console.log('Builder tests OK');
`, ctx);
