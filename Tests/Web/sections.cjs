const vm=require('vm'),fs=require('fs'),assert=require('assert');
const ctx=vm.createContext({console,assert,settings:()=>({}),esc:String,$:()=>({})});
for(const n of ['analysis-data','analysis-sound','analysis','analysis-refs','analysis-goal','sections','mix-scan','analysis-song'])vm.runInContext(fs.readFileSync('web/'+n+'.js','utf8'),ctx,{filename:n});
vm.runInContext(`
const d={what:'mix',done:true,grid:[],peaks:[],shorts:[]};
function add(b,h,lu){for(let i=0;i<4;i++){d.grid.push(Array.from({length:40},(_,k)=>k<12?b:h));d.shorts.push(lu);d.peaks.push(-2)}}
add(-70,-60,-25);add(-70,-60,-25);add(-44,-56,-10);add(-44,-56,-10);
add(-74,-66,-30);add(-74,-66,-30);add(-74,-59,-24);add(-74,-51,-20);
add(-43,-54,-9);add(-43,-54,-9);
const a=secAudio(d);console.log(a.map(x=>[x.a,x.b,x.label]));
for(const name of ['Intro','Drop','Break','Build-up'])assert(a.some(x=>x.label===name));
assert(!secAudio({...d,source:{name:'Drums'}}).length);
assert(!secAudio({...d,what:'cym'}).length);
assert(secSongBox(d).includes('LUFS'));
const s={song_end_bar:41,tempo:120,signature:'4/4',locators:[]};
const rows=[{id:'1',name:'Pad',clips:[{bar:1,end_bar:41}]},{id:'2',name:'Kick',clips:[{bar:9,end_bar:17},{bar:33,end_bar:41}]},{id:'3',name:'Riser',clips:[{bar:25,end_bar:33}]}];
assert.deepEqual(secArrangement(s,rows).map(x=>x.label),['Intro','Drop','Break','Build-up','Drop']);
s.locators=[{name:'Intro',bar:1},{name:'Drop 1',bar:9},{name:'Break',bar:17},{name:'Build Up',bar:25},{name:'Drop 2',bar:33}];
MS.parts=secArrangement(s,rows);MS.set=s;
assert.equal(MS.parts[4].label,'Drop');
assert.equal(secWindow(MS.parts[0]).duration,16);
assert(secPanel().includes('Measure all sections'));
assert.equal(secWindow({bar:1,end:2}).valid,false);
console.log('Section tests OK');
`,ctx);
