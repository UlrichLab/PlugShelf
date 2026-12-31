// What a plugin does, whatever it is called – and that chains go by it.
const vm = require('vm'), fs = require('fs'), assert = require('assert');
const ctx = vm.createContext({ console, assert });
for (const f of ['plugin-jobs', 'categories', 'chain-data']) vm.runInContext(fs.readFileSync('web/' + f + '.js', 'utf8').replace(/^if \(typeof module.*$/m, ''), ctx, { filename: f });
vm.runInContext(`
for (const [j, names] of JOB_NAMES) for (const x of j.split(' ')) assert(JOBS[x], 'unknown job ' + x + ' for ' + names);
for (const [k, [, c, roles]] of Object.entries(JOBS)) for (const r of roles) assert(CHAIN_ROLES[r], k + ': no such role ' + r);
const seen = new Map();
for (const [j, names] of JOB_NAMES) for (const n of names.split('|')) { assert(!seen.has(n) || seen.get(n) === j, n + ' stands there twice'); seen.set(n, j); }

const job = (n, v = '', knobs) => pluginJobs([n], v, 'fx', knobs).jobs.join('+');
// with and without the maker in front, as the formats spell it
for (const [n, v, want] of [['Pro-L 2', 'FabFilter', 'limiter'], ['FabFilter Pro-L 2', 'FabFilter', 'limiter'], ['Pro-G', 'FabFilter', 'gate'], ['Grain Delay', 'Ableton', 'graindelay'],
  ['bx_XL V3', 'Plugin Alliance', 'limiter+master'], ['elysia mpressor', 'Plugin Alliance', 'comp'], ['EQ4', 'Mäag Audio', 'eq+exciter'], ['SPL Transient Designer Plus', 'Plugin Alliance', 'transient'], ['Lindell 80 Series', 'Plugin Alliance', 'strip'],
  ['Shadow Hills Mastering Compressor', 'Plugin Alliance', 'comp'], ['bx_console SSL 4000 E', 'Plugin Alliance', 'strip'], ['UADx LA-2A Tube Compressor', 'Universal Audio', 'comp'], ['Unknown Limiter', 'X', 'limiter'], ['Filter House Echo', 'Filter House', 'delay']]) assert.equal(job(n, v), want, n);
assert.equal(job('One', 'FabFilter'), job('One', 'IK'), 'told apart by the maker’s category below');
// a name that says nothing: the knobs, and before everything the user's own choice
assert.equal(job('Zorblax', 'X'), ''); assert.equal(job('Zorblax', 'X', ['limiter']), 'limiter');
assert.equal(pluginJobs(['Pro-L 2'], 'FabFilter', 'fx', null, ['clipper']).jobs[0], 'clipper');

const fits = (r, n, v, c, jobs) => chainRoleFits(r, { name: n, vendor: v, category: c, kind: 'fx', names: [n], jobs });
assert(fits('limiter', 'Zorblax', 'X', 'Dynamics', ['limiter']) && !fits('comp', 'Zorblax', 'X', 'Dynamics', ['limiter']));
assert(fits('comp', 'Zorblax', 'X', 'Dynamics', []), 'not known: the category as before');
// a file that says nothing of itself was filed under its name
const s = sortPlugin('bx_subsynth', [{ name: 'bx_subsynth' }], { source: 'guess', kind: 'inst', category: 'Synth', vendor: 'Plugin Alliance' }, {});
assert.equal(s.kind + s.jobs, 'fxbass');
assert.equal(sortPlugin('Twin 2', [{ name: 'Twin 2' }], { source: 'guess', kind: 'fx', category: 'Filter', vendor: 'FabFilter' }, {}).kind, 'inst');
console.log('Job tests OK');
`, ctx);
