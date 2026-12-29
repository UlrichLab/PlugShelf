// All scripts share one page: a second function of the same name silently replaces the first.
const fs = require('fs'), assert = require('assert');
const seen = new Map(), twice = [];
for (const [, f] of fs.readFileSync('web/index.html', 'utf8').matchAll(/src="\/?([\w-]+\.js)/g))
  for (const [, n] of fs.readFileSync('web/' + f, 'utf8').matchAll(/^(?:async )?(?:function\*? |const |let |var |class )(\w+)/gm)) {
    if (seen.has(n)) twice.push(`${n}: ${seen.get(n)}, ${f}`);
    seen.set(n, f);
  }
assert(seen.size > 500);
assert.deepEqual(twice, []);
// … and a function called inside a text has to exist somewhere: a missing one stops the click without a word
const all = [...new Set(seen.values())].map(f => fs.readFileSync('web/' + f, 'utf8')).join('\n');
const called = new Set([...all.matchAll(/\$\{([a-z]\w+)\(/g)].map(m => m[1]));
assert(called.size > 100);
assert.deepEqual([...called].filter(n => !new RegExp(`(?:function\\*?|const|let|var|,)\\s+${n}\\s*[=(]|[({,]\\s*${n}\\s*[,})=]`).test(all) && !(n in globalThis)), []);
console.log('Name tests OK');
