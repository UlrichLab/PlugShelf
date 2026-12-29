const vm=require('vm'),fs=require('fs'),assert=require('assert');
const ctx=vm.createContext({console,assert,settings:()=>({}),esc:String,$:()=>({}),sample:process.argv[2]?JSON.parse(fs.readFileSync(process.argv[2])).result:null});
for (const n of ['analysis-data','analysis-sound','analysis','analysis-refs','analysis-goal','sections','mix-scan','analysis-song']) vm.runInContext(fs.readFileSync('web/'+n+'.js','utf8'),ctx,{filename:n});
vm.runInContext(`
const d=sample||{average:Array(120).fill(-60),seconds:16,integrated:-29.6,truePeak:-14.1,resonances:[{hz:1786,db:10,share:1},{hz:1699,db:8,share:1},{hz:4394,db:7,share:1}]};
const ride={id:'42',name:'Ride 2',kind:'audio',group:'25'};
assert.equal(msRole(ride),'cym');
assert.equal(msRole({name:'Bass Drum 2'}),'kick');
assert.equal(msRole({name:'Sub Bass'}),'808');
assert.equal(msRole({name:'Track 14'}),'bus');
const x=msJudge(d,'cym');
console.log(x.notes);
assert.deepEqual(x.slots.map(s=>s.set.PresFreq[0]),[1786,4394]);
assert(x.slots.every(s=>s.role==='eq'));
assert.equal(msJudge({...d,seconds:2},'kick').slots.length,0);
assert(!msJudge({...d,resonances:[{hz:60,share:1,db:12}]},'808').slots.some(s=>s.raw&&Object.values(s.raw).includes(8)));
const parent={name:'909',kind:'group',id:'25',mute:true};
const s={tracks:[parent,ride],details:{},loop:{},locators:[]};
MS.rows=msRows(s);MS.set=s;
assert(MS.rows[1].disabled);
MS.results['42']={data:d};
msDraw();
assert(msBalance([{role:'kick',lowRatio:-2,d},{role:'808',lowRatio:-2,d}]).length);
assert(msBalance([{role:'bus',kind:'group',id:'1',name:'909',d},{role:'voiceBus',d:{integrated:-16}}]).length);
assert(msJudge({...d,truePeak:1},'mix').slots.some(s=>s.role==='limiter'));
const A={...d,label:'A'};
const delta=msJudge(d,'bus',A);
assert(delta.zones.length>0&&delta.zones.every(x=>Math.abs(x.d)<.01));
const secs=msSections({song_end_bar:17,locators:[{bar:9,name:'Break'}]},[
 {id:'1',name:'Kick',kind:'audio',clips:[{bar:1,end_bar:9}]},
 {id:'2',name:'Pad',kind:'audio',clips:[{bar:1,end_bar:17}]}]);
assert.deepEqual(secs.map(x=>[x.label,x.count]),[['Start',2],['Break',1]]);
assert(msBalance([{...parent,peaks:x.peaks},{...ride,peaks:x.peaks}]).some(x=>x.includes('Ride 2')));
console.log('OK');
`,ctx);
