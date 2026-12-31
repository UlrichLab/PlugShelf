'use strict';
// A pass is a snapshot of the output with one track soloed. Never sum nested buses.
const MS = {parts:[],current:null,passes:{},batch:false,set:null, rows:[], busy:false, stop:false, note:'', roles:{}, refs:{}, picks:new Set(), results:{}, bar:0 };
function msRole(t) {
  if(t.id==='M') return 'mix';
  const n=t.name.toLowerCase().replace(/[_-]/g,' ');
  const roles=[
    ['kick',/\b(kick|bd|bass drum|bassdrum)\d*\b/],['snare',/\b(snare|sd)\d*\b/],['clap',/clap/],
    ['cym',/\b(ride|crash|cymbal|becken|china|splash)\d*s?\b/],['hats',/\b(hi ?hats?|hats?|hh|oh|ch)\d*\b/],
    ['toms',/\btoms?\b/],['perc',/\b(rim|perc|conga|shaker|cowbell)/],['808',/\b(sub|subbass|sub bass)\b/],
    ['synb',/\bbass(line)?\d*\b/],['bvox',/backing|choir/],['pads',/\bpads?\b/],['lead',/\blead synth\b/]];
  return roles.find(([,re])=>re.test(n))?.[0] || (/\b(vocals?|vox|stimme|gesang)\b/.test(n)?'voiceBus':'bus');
}
function msPeaks(d,role) {
  const out=[];
  for(const p of [...(d.resonances||[])].sort((a,b)=>b.db-a.db)){
    if(p.db < (role==='mix'?8:6) || !(p.share>=.45) || p.hz<(['hats','cym'].includes(role)?250:35) || p.hz>15500) continue;
    if(out.every(x=>Math.abs(Math.log2(x.hz/p.hz))>.16)) out.push(p);
  }
  return out.slice(0,3);
}
// Optional A/B baseline per row for comparing two passes, including unprofiled groups.
function msJudge(d,role,baseline=null) {
  const notes=[], slots=[], peaks=msPeaks(d,role), mix=role==='mix', bass=['808','synb','bassg'].includes(role);
  const known=mix||!!anInst(role), vocal=role==='voiceBus'||anInst(role)?.g==='voice';
  const base=known?songTarget(role):()=>0;
  let target=base;
  if(baseline){
    const ref=songCurve(baseline.average,base);
    target=f=>songAt(ref,f);
    notes.push(`${anDb(d.integrated-baseline.integrated)} loudness against ${baseline.label}. Compare the same section.`);
  }
  const curve=known||baseline?songCurve(d.average,target):[];
  const zones=known||baseline?songZones(curve,target,Math.min(songTop(d.average,'live'),baseline?songTop(baseline.average,'live'):Infinity)).filter(x=>Number.isFinite(x.d)):[];
  const power=(lo,hi)=>d.average.reduce((p,x,i)=>p+(songHz(i)>=lo&&songHz(i)<hi?10**(x/10)*songHz(i):0),0);
  const rel=(a,b)=>10*Math.log10((a+1e-20)/(b+1e-20)), low=power(30,150), total=power(20,18000);
  const lowRatio=rel(low,total), high=rel(power(2000,15000),low);
  const slot=(r,l,label,set,tip,raw)=>slots.push({role:r,live:l,label,set,tip,raw,keepLive:true,macros:Object.keys(set).filter(k=>!k.endsWith('Freq'))});
  const eq=(f,g,q,title)=>{
    const hz=Math.round(f), k=hz<900?'Mud':'Presence', i=k==='Mud'?2:3;
    slot('eq','EQ Eight',title,{[k]:[g,'dB'],[i===2?'MudFreq':'PresFreq']:[hz,'Hz']},`${hz} Hz · ${g} dB · Q ${q} · A/B at matched level`,{[`Bands.${i}/ParameterA/Q`]:q});
  };
  if(d.seconds<6 || !Number.isFinite(d.integrated) || d.integrated < -65) return {notes:['Too short or too quiet for a rack.'],slots:[],zones:[],peaks:[],lowRatio:-100};
  if(bass&&high>(role==='808'?-18:-6)) notes.push(`2–15 kHz is at ${high.toFixed(1)} dB against 30–150 Hz. Distortion, or overtones you want? Check the sub layer on its own.`);
  if(bass&&lowRatio< -9) notes.push('Little low bass. Check tuning and phase before you boost.');
  if((bass||mix||role==='kick'||role==='bus')&&lowRatio> -14&&Number.isFinite(d.lowCorrelation)&&d.lowCorrelation<.5){
    notes.push(`Bass correlation ${d.lowCorrelation.toFixed(2)}. Compare in mono.`);
    slot('width','Utility','Mono check',{BassMono:[100,'Hz'],Width:[100,'%']},'Check the low end in mono before committing.');
  }
  for(const p of peaks){
    const protect=p.hz<250||bass&&p.hz<650||role==='kick'&&p.hz<500;
    notes.push(`${Math.round(p.hz)} Hz +${p.db} dB · ${Math.round(p.share*100)} % · ${protect?'may be the root note, not cut':mix?'find the track it comes from':'resonance? Listen to the tail'}`);
    if(!protect&&!mix&&slots.filter(s=>s.role==='eq').length<2) eq(p.hz,-2,8,'Resonance A/B');
  }
  const dev=zones.slice().sort((a,b)=>Math.abs(b.d)-Math.abs(a.d)).find(x=>Math.abs(x.d)>=(mix?3:6)&&
    (x.d>0||x.z.id!=='rumble'&&!(['hats','cym'].includes(role)&&x.z.ex<1000))&& !peaks.some(p=>Math.abs(Math.log2(p.hz/x.z.ex))<.6));
  if(dev){
    const {d:v,z}=dev;
    notes.push(`${z.name} ${anDb(v)} · ${z.lo}–${z.hi} Hz vs. ${baseline?.label||songVs({what:role})}`);
    if(!mix&&Math.abs(v)<12&&z.ex>=150&&z.ex<=9000&&!(bass&&v<0)&&!['hats','cym','808'].includes(role)&& !peaks.length)
      eq(z.ex,v>0?-1.5:1,1,'Tone A/B');
  }
  if(vocal&&d.lra>9&&d.seconds>=12){
    notes.push('Loudness moves a lot. Automation first, then 1–2 dB of compression.');
    slot('comp','Compressor','Vocal control',{Thresh:[Math.max(-36,Math.min(-6,Math.round(d.shortMax || d.integrated))),'dB'],Ratio:[2,':1'],Attack:[20,'ms'],Release:[120,'ms']},'Adjust threshold by ear. Check gain reduction.');
  }
  if(d.truePeak> -1){
    notes.push(`${d.truePeak.toFixed(1)} dBTP · check level and headroom first.`);
    if(mix) slot('limiter','Limiter','Peak control',{Gain:[0,'dB'],Ceiling:[-1,'dB']},'No loudness push. Measure true peak again.');
    else slot('width','Utility','Headroom',{Gain:[-Math.ceil(d.truePeak+2),'dB']},'Reduce level and check upstream clipping.');
  }
  return {notes,slots,zones,peaks,lowRatio};
}
function msBalance(rows) {
  const tips=[],kick=rows.find(x=>x.role==='kick'&&x.lowRatio> -6),bass=rows.find(x=>['808','synb','bassg'].includes(x.role)&&x.lowRatio> -6);
  if(kick&&bass&&Math.abs(kick.d.integrated-bass.d.integrated)<9)
    tips.push(`${kick.name} × ${bass.name} · both strong at 30–150 Hz. Check phase and decay where they hit together, or duck the bass with the kick.`);
  const drums=rows.find(x=>x.kind==='group'&&/drum|909|606|808|727|schlagzeug/i.test(x.name));
  const vox=rows.find(x=>x.role==='voiceBus'||anInst(x.role)?.g==='voice');
  if(drums&&vox&&vox.group!==drums.id&&vox.d.integrated-drums.d.integrated>3)
    tips.push(`${vox.name} is ${(vox.d.integrated-drums.d.integrated).toFixed(1)} LU above ${drums.name}. Try the vocal 1 dB lower.`);
  for(const bus of rows.filter(t=>t.kind==='group'||t.id==='M')){
    for(const peak of bus.peaks||[]){
      const matches=rows.filter(t=>t.id!=='M'&&t.kind!=='group'&&
        (bus.id==='M'||msPath(t,MS.rows).some(p=>p.id===bus.id))&&
        t.peaks?.some(p=>Math.abs(Math.log2(p.hz/peak.hz))<.04));
      if(matches.length) tips.push(`${bus.name} · ${Math.round(peak.hz)} Hz also on ${matches.map(m=>m.name).join(', ')}. Try it there first, and do not cut it twice.`);
    }
  }
  const main=rows.find(x=>x.role==='mix');
  if(main) for(const z of main.zones.filter(x=>Math.abs(x.d)>3)){
    const sources=rows.filter(x=>x.kind!=='group'&&x.role!=='mix'&&x.zones.some(y=>y.z.id===z.z.id&&y.d*Math.sign(z.d)>4));
    if(sources.length) tips.push(`${z.z.name} in the mix ${anDb(z.d)} · also stands out in ${sources.map(x=>x.name).join(', ')}.`);
  }
  return tips;
}

function msPath(t,all) {
  const path=[t], seen=new Set([t.id]);
  while(t.group && !seen.has(t.group)){
    seen.add(t.group); t=all.find(p=>p.id===t.group);
    if(!t)break;
    path.unshift(t);
  }
  return path;
}
function msRows(set){
  return set.tracks.filter(t=>t.id==='M'||t.kind).map(t=>{
    const path=msPath(t,set.tracks), detail=set.details[t.id]||{};
    return {...t,depth:path.length-1,disabled:path.some(x=>x.mute),clips:(detail.clips||[]).filter(c=>!c.off),session:detail.session||0};
  });
}
function msAssess(){
  return MS.rows.filter(t=>MS.results[t.id]?.data).map(t=>{
    const d=MS.results[t.id].data,role=MS.roles[t.id]||msRole(t);
    const baseline=MS.refs[t.id];
    return {...t,role,d,baseline,...msJudge(d,role,baseline)};
  });
}
function msSummary(rows){
  return [MS.when, MS.bar?'Arrangement · bar '+MS.bar:'Playing section · one solo after the other',...msBalance(rows),
    ...rows.map(x=>`${x.name} · ${x.d.integrated} LUFS · ${x.d.truePeak} dBTP · ${x.notes.join(' ')||'Nothing stands out'}`)].join('\n');
}
async function msPublish(){
  if(!MS.set)return;
  const rows=msAssess();
  const section=secTitle(MS.parts[MS.current]);
  const offers=rows.filter(x=>x.slots.length).map(x=>({id:x.id,name:x.name,group:x.group,devices:x.devices||[],auto:x.kind==='audio'||x.kind==='midi',slots:x.slots}));
  const report=rows.length?[section,msSummary(rows),offers.length?'Mix racks · '+offers.map(x=>'#'+x.id+' '+x.name).join(', '):'No rack suggested'].join('\n'):'';
  await api.post('/api/mix/status',{report,section,offers,fingerprint:MS.set.fingerprint});
}
function msChain(x){
  const slots=x.slots.map(s=>({...slotFrom(s),family:stockKey(s.live)}));
  if(!slots.length||slots.some(s=>!S.famBy.has(s.family)))throw Error('Live stock device missing. Check Library.');
  return chainFrom({id:'song-rack',rubric:x.id==='M'?'master':'mixbus',name:('Club · '+x.name).replace(/[\\/:]/g,'-').slice(0,55),desc:x.notes.join(' '),src:''},slots);
}
function msDetails(x){
  const bands=x.zones.map(y=>`<span style="color:${Math.abs(y.d)>5?'#ffb25d':'#bbb'}">${esc(y.z.name)} ${esc(anDb(y.d))}</span>`).join(' · ');
  return `<div class="msInfo">${x.notes.map(n=>`<div>${esc(n)}</div>`).join('')||'Nothing stands out.'}
  ${bands?`<details><summary>Δ dB · ${esc(x.baseline?.label||songVs({what:x.role}))}</summary>${bands}</details>`:'<small>No curve to compare with · choose what it is</small>'}
  ${x.slots.length?`<div class="msRack">${x.slots.map(s=>esc(s.live+' · '+s.label+' · '+Object.values(s.set).map(v=>v.join(' ')).join(' / ')+(s.raw?' · Q '+Object.values(s.raw)[0]:''))).join('<br>')}</div>
  <button class="btn sm" data-ms="save" data-id="${x.id}">Save rack</button> <button class="btn sm" data-ms="chain" data-id="${x.id}">Open in Chains</button><small>GroovePilot: “Load mix rack #${x.id}”</small>`:''}</div>`;
}
function msSections(s,rows){
  const clips=rows.filter(t=>t.kind!=='group'&&!t.disabled&&t.clips.length);
  if(!clips.length)return [];
  const changes=new Set([1,s.song_end_bar,...s.locators.map(l=>l.bar)]);
  for(const t of clips)for(const c of t.clips){changes.add(c.bar);changes.add(c.end_bar)}
  const cuts=[...changes].filter(n=>Number.isFinite(n)&&n<=s.song_end_bar).sort((a,b)=>a-b);
  const out=[];
  for(let i=0;i<cuts.length-1;i++){
    const bar=cuts[i],end=cuts[i+1],marker=s.locators.find(l=>l.bar===bar)?.name;
    const active=clips.filter(t=>t.clips.some(c=>c.bar<end&&c.end_bar>bar)), key=active.map(t=>t.id).join(',');
    const prev=out.at(-1);
    if(prev&&prev.key===key&&!marker){prev.end=end;continue}
    const label=marker||(!active.length?'No clips':!prev?'Start':active.length>prev.count?'More tracks':active.length<prev.count?'Fewer tracks':'Change');
    out.push({bar,end,key,count:active.length,label,names:active.map(t=>t.name)});
  }
  return out;
}
function msDraw(){
  const el=$('#msPanel'); if(!el)return;
  const scroll=el.querySelector?.('.msScroll')?.scrollTop||0;
  const s=MS.set, rows=msAssess(), tips=msBalance(rows), off=MS.busy?'disabled':'';
  const actions=(id,title)=>`<button class="btn sm" data-ms="${id}" ${off}>${title}</button>`;
  el.innerHTML=`<div class="msTop"><b>Live Set <span>· GroovePilot</span></b>${actions('read',s?'Refresh':'Read set')}${s?`<span>${s.tempo} BPM · ${esc(s.signature)} · Groups: ${MS.rows.filter(t=>t.kind==='group').length} · audio tracks: ${MS.rows.filter(t=>t.kind==='audio'&&!t.disabled).length}</span>`:''}</div>
  ${s?`<div class="msTop"><span>${s.song_end_bar>1?'Arrangement to bar '+s.song_end_bar:'No arrangement · Session or inputs'} · ${s.loop.on?'Loop from '+s.loop.bar+' · '+s.loop.bars+' bars':'Loop off'}</span>
  ${s.locators.map(l=>`<button class="linkbtn" data-ms="loc" data-id="${l.bar}" ${off}>${l.bar} · ${esc(l.name)}</button>`).join('')}</div>
  ${s.song_end_bar>1?`<details><summary>Arrangement · where clips start and end</summary>${msSections(s,MS.rows).slice(0,200).map(x=>`<div><button class="linkbtn" data-ms="loc" data-id="${x.bar}" ${off}>Bar ${x.bar}–${x.end} · ${esc(x.label)}</button> · ${x.count} · ${esc(x.names.join(', '))}</div>`).join('')}</details>`:''}
  <div class="msTop">${actions('all','Audio + groups')}${actions('groups','Groups only')}${actions('none','Select none')}
  <label title="0 measures what is playing now. For the arrangement stop Live and choose the first bar.">From bar <input id="msBar" type="number" min="0" max="99999" value="${MS.bar}" ${off}></label>
  ${MS.busy?'<button class="btn" data-ms="stop">Stop after this track</button>':`<button class="btn pri" data-ms="go" ${MS.picks.size?'':'disabled'}>Measure ${MS.picks.size}</button>`}</div>
  <details><summary>How it measures</summary><p class="hint">Each track plays alone for 8 bars, at least 14 s, as you hear it: with returns and the effects on the main track. Leave the solos alone meanwhile. 0 measures what is playing now; for the arrangement stop Live and choose the first bar. What a track is comes from its name and can be changed. The main track is compared with ${esc(songVs({what:'mix'}))}.</p></details>`:''}
  ${secPanel()}<div role="status">${esc(MS.note)}</div>
  ${tips.map(t=>`<p class="msTip">${esc(t)}</p>`).join('')}
  ${s?`<div class="msScroll">${MS.rows.map(t=>{
    const id=t.id, x=rows.find(y=>y.id===id), role=MS.roles[id]||msRole(t), r=MS.results[id];
    const clips=t.clips.map(c=>`${c.bar}–${c.end_bar} ${esc(c.name)}`);
    return `<div class="msRow ${t.kind==='group'?'msGroup':''}"><div style="padding-left:${t.depth*14}px"><label><input type="checkbox" data-pick="${id}" ${MS.picks.has(id)?'checked':''} ${t.disabled?'disabled':off}> ${esc(t.name)}</label>
    <small>${t.disabled?'Muted':t.kind||'Main'} ${t.session?' · '+t.session+' Session':''}</small>
    ${clips.length?`<details><summary>${clips.length} ${clips.length===1?'clip':'clips'} · bar ${t.clips[0].bar}</summary>${clips.join('<br>')}</details>`:''}</div>
    <div>${id==='M'?'Mix':`<select data-role="${id}" ${off}>${[['bus','Bus or unclear'],['voiceBus','Vocals'],...AN_INST.map(i=>[i.id,i.name])].map(([v,n])=>`<option value="${v}" ${role===v?'selected':''}>${esc(n)}</option>`).join('')}</select>`}</div>
    <div>${x?`<b>${x.d.integrated} LUFS</b><small>${x.d.truePeak} dBTP · ${x.d.seconds.toFixed(1)} s</small>`:r?.silent?'No signal':r?.error?esc(r.error):'—'}</div>
    <div>${x?msDetails(x):''}
    ${MS.refs[id]?`<button class="linkbtn" data-ms="clearRef" data-id="${id}" ${off}>Clear A · ${esc(MS.refs[id].label)}</button>`:x&&x.d.seconds>=6&&x.d.integrated> -65?`<button class="linkbtn" data-ms="pin" data-id="${id}" ${off}>Keep as A to compare</button>`:''}</div></div>`;
  }).join('')}</div>`:''}`;
  const list=el.querySelector?.('.msScroll'); if(list)list.scrollTop=scroll;
}
async function msRun(bars){
  const ids=[...MS.picks], bar=MS.bar;
  if(!ids.length||MS.busy||songRun()||!Number.isInteger(bar)||bar<0||bar>99999)throw Error('Check the first bar, or wait for the running measurement.');
  MS.busy=true; MS.stop=false; MS.results={}; MS.when=new Date().toLocaleString();
  if(bars)MS.passes[MS.current]={data:MS.results,when:MS.when};
  try{
    await msPublish();
    for(const [i,id] of ids.entries()){
      if(MS.stop)break;
      MS.note=`${secTitle(MS.parts[MS.current])} · ${i+1} / ${ids.length} · ${MS.rows.find(t=>t.id===id).name}`; msDraw();
      const req=await api.post('/api/mix/start',{id,bars,fingerprint:MS.set.fingerprint,...(bar?{bar}:{})});
      if(!req.ok)throw Error('Another measurement is running.');
      for(;;){
        await new Promise(resolve=>setTimeout(resolve,500));
        const r=await api.post('/api/mix/status',{});
        if(r.job!==req.job)throw Error('The measurement was replaced.');
        if(r.busy)continue;
        if(r.out.error)throw Error(r.out.error);
        MS.results[id]=r.out;
        if(r.out.data)for(const k of ['fields','grid','now','high','low','correlations','shorts','peaks','presence'])delete r.out.data[k];
        break;
      }
      await msPublish();
    }
    MS.note=`${MS.stop?'Stopped':'Done'} · ${msAssess().length} with signal · ${MS.when} · ask GroovePilot for the “mix report”`;
  }finally{MS.busy=false;msDraw()}
}
function msBind(){
  const el=$('#msPanel');
  const fail=e=>{MS.note=e.message||String(e);msDraw()};
  el.onchange=e=>{
    const a=e.target;
    if(a.dataset.section!==undefined){
      const part=MS.parts[+a.dataset.section];part.label=a.value;part.origin='yours';msPublish().catch(fail);
    }
    if(a.dataset.pick)MS.picks[a.checked?'add':'delete'](a.dataset.pick);
    if(a.dataset.role){delete MS.refs[a.dataset.role];MS.roles[a.dataset.role]=a.value;msPublish().catch(fail)}
    if(a.id==='msBar'){MS.current=null;MS.bar=Number(a.value); MS.results={};MS.note='';msPublish().catch(fail);msDraw();return}
    msDraw();
  };
  el.onclick=async e=>{
    const a=e.target.closest('[data-ms]'); if(!a)return;
    const {ms,id}=a.dataset;
    try{
      if(ms==='stop'){MS.stop=true; MS.note='Stops after this track …'}
      else if(MS.busy||MS.batch)return;
      else if(ms==='secAll')await secRun(MS.parts.map((_,i)=>i));
      else if(ms==='secMeasure')await secRun([+id]);
      else if(ms==='secSelect')await secSelect(+id);
      else if(ms==='pin'||ms==='clearRef'){
        if(ms==='pin'){
          const {average,integrated}=MS.results[id].data;
          MS.refs[id]={average:average.slice(),integrated,label:'A · '+MS.when};
        }else delete MS.refs[id];
        await msPublish();
      }
      else if(ms==='read'){
        MS.busy=true;MS.note='Reading Live …';msDraw();
        let s;
        try{s=await api.post('/api/mix/layout',{full:true})}finally{MS.busy=false}
        if(!s.ok)throw Error(s.error||'GroovePilot is not connected to Live.');
        if(s.fingerprint!==MS.set?.fingerprint){MS.roles={};MS.refs={};MS.results={};MS.picks=new Set(['M'])}
        MS.set=s;MS.rows=msRows(s);MS.note='';MS.parts=secArrangement(s,MS.rows);MS.current=null;MS.passes={};MS.results={};MS.bar=0;await msPublish();MS.picks=new Set([...MS.picks].filter(i=>MS.rows.some(t=>t.id===i&&!t.disabled)));
      }else if(ms==='go'){if(MS.current!==null)await secRun([MS.current]);else await msRun()}
      else if(ms==='loc'){MS.current=null;MS.bar=Math.max(1,Math.floor(+id));MS.results={};MS.note='';await msPublish()}
      else if(['all','none','groups'].includes(ms))MS.picks=new Set(MS.rows.filter(t=>!t.disabled&&(ms==='all'?(t.id==='M'||['audio','group'].includes(t.kind)):ms==='groups'&&t.kind==='group')).map(t=>t.id));
      else if(ms==='chain'||ms==='save'){
        const ch=msChain(msAssess().find(t=>t.id===id));
        if(ms==='save')await buildRack(ch.name,false,ch);
        else{remember(); C.chain=ch; choiceFits(ch);persistChain();show('chains');setChainView('chain', true)}
      }
      msDraw();
    }catch(err){fail(err)}
  };
  msDraw();
}
