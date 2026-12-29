// Racks from the User Library as chains of the list, and the equalizers offered in place of another.
const vm = require('vm'), fs = require('fs'), assert = require('assert');
const el = { addEventListener() {} };
const ctx = vm.createContext({ console, assert, S: { view: '', famBy: new Map([['eq1', { name: 'EQ One' }], ['eq2', { name: 'EQ Two' }]]) }, CL: {}, CHAIN_RUBRICS: [], CHAIN_PROOF: {}, CHAIN_SOURCES: [], ORIGINS: [], CHAIN_ROLES: { eq: { name: 'EQ' } },
  roleIndex: () => ({ eq: ['eq1', 'eq2'] }), stockFor: () => [], settings: () => ({}), esc: String, $: () => el, addEventListener() {}, document: el, show() {}, api: { get: () => new Promise(() => {}) } });
vm.runInContext(fs.readFileSync('web/chain-racks.js', 'utf8'), ctx, { filename: 'chain-racks' });
vm.runInContext(`
const t = rackTemplate({ id: 'a', name: 'Rack', kind: 'fx', sub: '', count: 3, branches: 1, macros: [{ name: 'Tilt', value: 64 }], devices: [
  { name: 'EQ One', kind: 'vst3', family: 'eq1', top: true, branch: '', macros: [1] }, { name: 'Blur', kind: 'max', top: true, branch: '', macros: [] }, { name: 'Gone', kind: 'vst3', top: true, branch: '', macros: [] }] });
assert.equal(t.aim, 'EQ, Max for Live');
let ch = rackChain(t);
assert.deepEqual(ch.slots.map(rackSlotState).join(), 'ok,ok,none');           // a Max device is there although it is no plugin
assert.equal(ch.slots[0]._names[0], 'Tilt');
assert(canSwap({ t }, ch.slots[0]) && !canSwap({ t }, ch.slots[1]) && !canSwap({ t: { ...t, newer: true } }, ch.slots[0]));
assert.equal(rackChain(rackTemplate({ id: 'b', name: 'B', kind: 'fx', sub: '', count: 1, branches: 1, macros: [], devices: [{ name: 'Auto Gain', kind: 'vst3', own: true, top: true, branch: '', macros: [] }] })).slots.map(rackSlotState).join(), 'ok');      // PlugShelf's own is never missing
RK.edits.set('a', { 0: { family: 'eq2', role: 'eq' } });
ch = rackChain(t);
assert.equal(ch.slots[0].family + rackSlotState(ch.slots[0]), 'eq2ok');
const s = { role: 'eq', set: { Mud: [3, 'dB'], MudFreq: [300, 'Hz'] } }, fit = (k, placed, notes) => eqFits.set(JSON.stringify(s.set) + k, { ok: true, of: 1, placed, notes });
assert(eqAsked(s) && !eqAsked({ ...s, set: { Mud: [0, 'dB'], MudFreq: [300, 'Hz'] } }));
fit('a', 1, []); fit('b', 1, ['330 Hz instead of 300 Hz']); fit('c', 0, ['x']);
const g = eqGroups(s, ['a', 'b', 'c', 'd']);
assert.equal(g.groups.map(x => x[0] + x[1].map(y => y[0])).join(), 'Same settingsa,Every band, not exactb');
assert.equal(g.open + '/' + g.out, '1/1');
console.log('Rack tests OK');
`, ctx);
