// What Song Analysis advises: single instruments keep their rack, the limiter gets the room there is, and the user's choice of instrument counts.
const vm=require('vm'),fs=require('fs'),assert=require('assert');
const ctx=vm.createContext({console,assert,settings:()=>({}),esc:String,$:()=>({}),docked:()=>false});
for(const n of ['analysis-data','analysis-sound','analysis','analysis-refs','analysis-goal','sections','mix-scan','analysis-song'])vm.runInContext(fs.readFileSync('web/'+n+'.js','utf8'),ctx,{filename:n});
vm.runInContext(`
const base={seconds:120,lra:6,shortMax:-20,lowCorrelation:.95,correlation:.8,correlations:[],resonances:[],presence:[]};
const curve=(what,bump)=>Array.from({length:120},(_,i)=>songTarget(what)(20*2**((i+.5)/12))-40+(bump&&i>=54&&i<62?8:0));
function rack(d){SONG.what=d.what;SONG.d=d;SONG.found=songFindings(d);return rackSlotsFor(d)}
// every instrument: a finding never stands beside an empty rack, and the rack works where the finding is
for(const i of AN_INST){
  const s=rack({...base,what:i.id,integrated:-20,truePeak:-6,average:curve(i.id,true)});
  assert(s.some(x=>x.role==='comp'),i.id+' has no compressor');
  if(SONG.found.some(f=>f.kind==='range'&&f.zone.id!=='sibilance'))assert(s.some(x=>x.role==='eq'),i.id+' has no EQ');
}
const mix=(integrated,truePeak)=>({...base,what:'mix',integrated,truePeak,average:curve('mix')});
const gain=d=>rack(d).find(x=>x.role==='limiter').set.Gain[0];
assert.equal(gain(mix(-20,-9)),6);          // 8 dB of room: all that is missing
assert.equal(gain(mix(-18,-1)),2);          // no room: the limiter takes 2 dB
assert.equal(gain(mix(-18,1)),0);           // over the ceiling already
assert.equal(gain(mix(-14,-1)),0);
assert(goalPush({truePeak:-9},-1,6).startsWith('6.0 dB more gain'));
assert(goalPush({truePeak:-1},-1,4).includes('The other 2.0 dB'));
assert(goalPush({truePeak:1},-1,4).startsWith('No more gain'));
// what a soloed track is
const t14={id:'14',name:'Track 14'},kick={id:'2',name:'Kick'};
SONG.picked=null;assert.equal(songTrackKind(t14),null);assert.equal(songTrackKind(kick),'kick');
SONG.picked={what:'snare',id:null};assert.equal(songTrackKind(t14),'snare');assert.equal(songTrackKind(kick),'snare');
SONG.picked={what:'snare',id:'14'};assert.equal(songTrackKind(t14),'snare');assert.equal(songTrackKind(kick),'kick');
SONG.picked={what:'mix',id:null};assert.equal(songTrackKind(t14),null);
// after a measurement the pictures are drawn to the end: once the title of the spectrum stopped it
songNeedle=()=>{};
for(const what of ['mix','kick']){SONG.d={...base,what,done:true,label:'Track 14',shorts:[-17],peaks:[-4]};SONG.st={state:'done'};songMark(null)}
assert.equal(songSpecTitle(),'Spectrum · Track 14');
console.log('Advice tests OK');
`,ctx);
