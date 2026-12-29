'use strict';
// Phrase estimates use only the local 1 s measurements. A marker overrides the estimate.
const sectionTypes=['Intro','Break','Build-up','Drop','Groove','Outro','Pause','Open'];
function sectionLabel(name=''){
  return [/intro|anfang/i,/\bbreak(?:down)?\b|pause/i,/build[ -]?up|aufbau|steigerung/i,/\bdrop\b/i,/\bgroove\b/i,/outro|ende/i].map((r,i)=>r.test(name)?sectionTypes[i]:null).find(Boolean);
}
function secQuant(v,q){
  const a=v.filter(Number.isFinite).sort((a,b)=>a-b);
  return a.length?a[Math.floor((a.length-1)*q)]:null;
}
function secPower(g,lo,hi){
  let p=0;
  g.forEach((v,i)=>{const f=20*2**((i+.5)/4); if(f>=lo&&f<hi&&Number.isFinite(v))p+=10**(v/10)*f});
  return 10*Math.log10(Math.max(1e-14,p));
}
function secStats(d,a,b){
  const grid=d.grid.slice(a,b), med=(lo,hi)=>secQuant(grid.map(g=>secPower(g,lo,hi)),.5);
  return {a,b,lu:secQuant(d.shorts.slice(a,b),.5),peak:secQuant(d.peaks.slice(a,b),1),bass:med(30,145),high:med(2000,11000),
    corr:secQuant((d.correlations||[]).slice(a,b),.1)};
}
function secAudio(d,step=4){
  const n=d.grid?.length||0;
  if(n<24||d.what!=='mix'||d.source||!d.done)return [];
  const windows=[];
  for(let i=0;i<n;i+=step)windows.push(secStats(d,i,Math.min(i+step,n)));
  const strong=secQuant(windows.map(w=>w.bass),.8), loud=secQuant(windows.map(w=>w.lu),.8);
  const contrast=strong-secQuant(windows.map(w=>w.bass),.15)>5 || loud-secQuant(windows.map(w=>w.lu),.15)>4;
  let seen=false;
  for(let i=0;i<windows.length;i++){
    const w=windows[i],prev=windows[i-1];
    const full=w.bass>=strong-4 && (w.lu??-70)>=loud-4;
    if((w.peak??-100)<-65) w.label='Pause';
    else if(!contrast) w.label='Open';
    else if(full){
      if(prev && (w.bass-prev.bass>=5||w.lu-prev.lu>=4) && prev.label!=='Drop')w.label='Drop';
      else w.label=prev?.label==='Drop'?'Drop':'Groove';
      seen=true;
    }else w.label=!seen?'Intro':i>=windows.length-2?'Outro':'Break';
  }
  for(let i=2;i<windows.length;i++){
    if(windows[i].label!=='Drop'||windows[i-1].label==='Drop')continue;
    let j=i-1;
    while(j>0&&i-j<=6&&['Break','Intro','Outro'].includes(windows[j-1].label)){
      const a=windows[j-1],b=windows[j];
      if(!(b.high>a.high+1||b.lu>a.lu+1))break;
      j--;
    }
    const last=windows[i-1], first=windows[j];
    if(last.high-first.high>=3||last.lu-first.lu>=3)
      for(let k=j;k<i;k++)windows[k].label='Build-up';
  }
  const spans=[];
  for(const w of windows){
    const p=spans.at(-1);
    if(p?.label===w.label)p.b=w.b;
    else spans.push({label:w.label,a:w.a,b:w.b});
  }
  const ref=secStats(d,0,n);
  return spans.map(x=>{
    const v=secStats(d,x.a,x.b), notes=[];
    if(v.peak!=null&&v.peak> -1)notes.push('check the peaks');
    if(v.corr!=null&&v.corr<0)notes.push('check in mono');
    if(x.label==='Drop'&&v.bass-ref.bass>5)notes.push('listen to kick against bass');
    if(v.high-ref.high>5)notes.push('check hats and risers');
    return {...v,label:x.label,lowDelta:v.bass-ref.bass,highDelta:v.high-ref.high,notes};
  });
}
function secSongBox(d){
  const parts=secAudio(d); if(!parts.length)return '';
  const fmt=v=>v==null?'–':v.toFixed(1);
  return `<section class="secBox"><h3>Sections <span>estimated from the sound, every 4 seconds</span></h3>
  ${parts.map(x=>`<div class="secRow"><button class="linkbtn" data-sec-at="${x.a}">${songTime(x.a)}–${songTime(x.b)}</button><b>${x.label}</b><span>${fmt(x.lu)} LUFS · ${fmt(x.peak)} dBTP</span><span>30–145 Hz ${anDb(x.lowDelta)} · 2–11 kHz ${anDb(x.highDelta)}</span><small>${x.notes.join(' · ')}</small></div>`).join('')}</section>`;
}
function secArrangement(s,rows){
  const clips=rows.filter(t=>t.kind!=='group'&&!t.disabled&&t.clips.length);
  const points=msSections(s,rows);
  if(!points.length&&s.song_end_bar>1)points.push({bar:1,end:s.song_end_bar});
  const markers=new Map();
  for(const l of s.locators)if(sectionLabel(l.name))markers.set(l.bar,sectionLabel(l.name));
  for(const t of clips)for(const c of t.clips)if(!markers.has(c.bar)&&sectionLabel(c.name))markers.set(c.bar,sectionLabel(c.name));
  const edges=[...new Set([...points.flatMap(p=>[p.bar,p.end]),...markers.keys()])].filter(b=>b>=1&&b<=s.song_end_bar).sort((a,b)=>a-b);
  const parts=edges.slice(0,-1).map((bar,i)=>{
    const end=edges[i+1],active=clips.filter(t=>t.clips.some(c=>c.bar<end&&c.end_bar>bar)), roles=active.map(t=>MS.roles[t.id]||msRole(t));
    const full=roles.includes('kick')||roles.some(x=>['808','synb','bassg'].includes(x));
    return {bar,end,count:active.length,full,build:active.some(t=>/riser|sweep|snare roll|uplift/i.test(t.name+' '+t.clips.filter(c=>c.bar<end&&c.end_bar>bar).map(c=>c.name).join(' ')))};
  });
  const max=Math.max(0,...parts.map(p=>p.count));
  let seen=false,anchor='';
  for(const [i,p] of parts.entries()){
    const prev=parts[i-1],next=parts[i+1],mark=markers.get(p.bar);
    let label='Open';
    if(!p.count)label='Pause';
    else if(p.build&&next&&(next.full||next.count>p.count))label='Build-up';
    else if(p.full&&prev&&!prev.full&&p.count>=max*.55)label='Drop';
    else if(!p.full&&next&&next.full&&prev&&p.count>prev.count)label='Build-up';
    else if(!seen&&!p.full&&parts.some(v=>v.full))label='Intro';
    else if(seen&&!p.full)label=next?'Break':'Outro';
    else if(p.full)label=prev?.label==='Drop'?'Drop':'Groove';
    else if(prev&&prev.count<=max*.5&&p.count>=max*.8)label='Drop';
    if(mark)anchor=mark;
    else if(label==='Drop'&&anchor!=='Drop'||label==='Break'&&anchor==='Drop'||label==='Build-up'&&anchor==='Break')anchor='';
    p.label=mark||anchor||label;
    p.origin=mark?'from Live':anchor?'goes on':'estimated';
    if(p.full||p.label==='Drop')seen=true;
  }
  const merged=[];
  for(const p of parts){
    const last=merged.at(-1);
    if(last&&last.label===p.label&&!markers.has(p.bar))last.end=p.end;
    else merged.push({...p});
  }
  return merged;
}

function secTitle(p){return p?`${p.label} · bar ${p.bar}–${p.end}`:MS.bar?'Bar '+MS.bar:'Playing section'}
function secWindow(p){
  const first=Math.ceil(p.bar),bars=Math.min(128,Math.floor(p.end)-first);
  const [num,den]=MS.set.signature.split('/').map(Number);
  const duration=bars*240*num/den/MS.set.tempo;
  return {first,bars,valid:duration>=3&&duration<898,duration};
}
function secPanel(){
  if(!MS.parts?.length)return '';
  const off=MS.busy?'disabled':'';
  return `<div class="secBox"><div class="msTop"><b>Sections</b>
  <button class="btn sm" data-ms="secAll" ${MS.picks.size?off:'disabled'}>Measure all sections · ${MS.picks.size} tracks</button></div>
  <details><summary>How sections are found</summary><p class="hint">From clips, kick, bass, risers and the names of locators; you can change the names. Stop Live before measuring. Whole bars, at most 128 for each section. A click on a title chooses the report for GroovePilot.</p></details>
  ${MS.parts.map((p,i)=>{
    const w=secWindow(p),result=MS.passes[i],main=result?.data.M?.data;
    const info=main?`Main ${main.integrated} LUFS · ${main.truePeak} dBTP`:result?`${Object.values(result.data).filter(r=>r.data).length} with signal`:'';
    return `<div class="secRow"><button class="linkbtn" aria-pressed="${MS.current===i}" data-ms="secSelect" data-id="${i}" ${off}>${MS.current===i?'● ':''}${esc(secTitle(p))}</button>
    <select data-section="${i}" ${off}>${sectionTypes.map(v=>`<option ${p.label===v?'selected':''}>${v}</option>`).join('')}</select>
    <span>${p.origin} · ${w.valid?w.bars+' bars':'too short or long'}</span>
    <button class="btn sm" data-ms="secMeasure" data-id="${i}" ${w.valid&&MS.picks.size?off:'disabled'}>Measure</button>
    <small>${info}</small></div>`;
  }).join('')}</div>`;
}
async function secSelect(i){
  if(!MS.parts[i])return;
  MS.current=i;MS.bar=secWindow(MS.parts[i]).first;
  const r=MS.passes[i];MS.results=r?.data||{};MS.when=r?.when||'';MS.note=secTitle(MS.parts[i])+' · '+(r?r.when:'not measured yet');
  await msPublish();
}
async function secRun(indices){
  if(MS.busy||MS.batch||songRun())return;
  MS.batch=true;MS.stop=false;
  try{
    for(const i of indices){
      const p=MS.parts[i], w=secWindow(p);
      if(!w.valid)continue;
      MS.current=i;MS.bar=w.first;
      await msRun(w.bars);
      if(MS.stop)break;
    }
  }finally{MS.batch=false;msDraw()}
}
