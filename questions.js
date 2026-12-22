// Built-in deck builder. The data lives in Supabase (docs/adr/0003): call loadDeck() before build().
// Loaded by index/host as a classic script and by tests via require.
// Kept to ES2015 syntax (no ?., ??, async) so solo play works on old phones (iOS 10, Android Chrome 51).
const DB=/^(localhost|127\.0\.0\.1)$/.test(typeof location!=="undefined"&&location.hostname!=null?location.hostname:"localhost")
  ?{url:"http://127.0.0.1:54321",key:"sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH"}
  :{url:"https://noiaxubuvqtzmpsroyfp.supabase.co",key:"sb_publishable_cNxJ_AxbwSe7GfeZ9dibiA_c9_dtd3M"}; // production (public key)
let TT,KEYS,S,C,Q,TR,TRK,A,EM,EL,SER,UNI="anime";
// Universes (CONTEXT: Universe): each has its own deck, so one game never mixes them.
const UNIS=[["anime","อนิเมะ"],["marvel","หนัง Marvel / MCU"]];
const uniKey=(key,uni)=>uni==="anime"?key:key+"-"+uni; // anime keeps the storage names from before universes
const setData=d=>{({TT,S,C,Q,TR,TRK,A,EM}=d);EL=d.EL||{};KEYS=Object.keys(TT);SER=Object.keys(A);return d};
/* The deck. With a snapshot (the last deck this browser loaded) the page starts at once from it while a fresh copy
   loads; when that copy differs it replaces the data and onFresh() runs so the page can redraw. Without a snapshot,
   or with one from before levels existed (no EL), it waits for the network and falls back to the snapshot if that fails. */
const fetchDeck=uni=>{
  const signal=typeof AbortSignal!=="undefined"&&AbortSignal.timeout?AbortSignal.timeout(8000):undefined;
  return fetch(DB.url+"/rest/v1/rpc/solo_deck",{method:"POST",headers:{apikey:DB.key,"content-type":"application/json"},body:uni==="anime"?"{}":JSON.stringify({p_universe:uni}),signal})
    .then(r=>{if(!r.ok)throw new Error("HTTP "+r.status);return r.text()})
    .then(text=>{try{localStorage.setItem(uniKey("animequiz-deck",uni),text)}catch(e){}return text});
};
const loadDeck=(onFresh,uni="anime")=>{
  UNI=uni;
  const mine=f=>v=>UNI===uni?f(v):new Promise(()=>{}); // the player switched universe meanwhile: drop this answer
  let snap=null;try{snap=localStorage.getItem(uniKey("animequiz-deck",uni))}catch(e){}
  const old=snap?JSON.parse(snap):null;
  if(old&&old.EL){fetchDeck(uni).then(mine(t=>{if(t!==snap){setData(JSON.parse(t));if(onFresh)onFresh()}}),()=>{});return Promise.resolve(setData(old))}
  return fetchDeck(uni).then(mine(t=>setData(JSON.parse(t))),mine(e=>{if(!old)throw e;return setData(old)}));
};
const CATS=[["all","สุ่มทั้งหมด"],["s","เรื่องย่อ"],["c","ตัวละคร"],["q","คำพูดเด็ด"],["e","อีโมจิ"],["t","ความรู้"]];
const CATNAME={s:"เรื่องย่อ",c:"ตัวละคร",q:"คำพูดเด็ด",e:"ทายจากอีโมจิ",t:"ความรู้"};
const cats=()=>CATS.filter(([c])=>c!=="q"||Q.length); // the Marvel deck has no quotes
// Difficulty (CONTEXT: Difficulty). 0 = every level, each game going from easy to hard. A deck cached before levels existed reads as กลาง.
const LEVELS=[[0,"ทุกระดับ (ง่ายไปยาก)"],[1,"ง่าย"],[2,"กลาง"],[3,"ยาก"]];
const LVNAME={1:"ง่าย",2:"กลาง",3:"ยาก"};
const esc=v=>String(v).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const shuf=a=>{a=a.slice();for(let i=a.length-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[a[i],a[j]]=[a[j],a[i]]}return a};
const titleOpts=k=>shuf([k,...shuf(KEYS.filter(x=>x!==k)).slice(0,3)]).map(x=>({t:TT[x][0],e:TT[x][1],ok:x===k}));
const mc=(q,a,d)=>shuf([a,...d]).map(x=>({t:x,ok:x===a}));
const serQs=(k,spoil)=>[
  ...(A[k]||[]).filter(r=>spoil||!r[3]).map(([q,a,d,sp,lv])=>({c:"t",sp,lv:lv||2,tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n:"เฉลย: "+a})),
  ...TR.map((r,i)=>[r,TRK[i]]).filter(([,kk])=>kk===k).map(([[q,a,d,n,lv]])=>({c:"t",lv:lv||2,tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n})),
  ...(EM[k]?[{c:"e",lv:EL[k]||2,p:EM[k],big:1,ask:"อีโมจินี้คือเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}]:[])];
// Level lv only, or (lv 0) every level with each run of n questions sorted from easy to hard.
const byLevel=(qs,lv,n)=>{
  if(lv)return qs.filter(q=>q.lv===lv);
  const out=[];for(let i=0;i<qs.length;i+=n)out.push(...qs.slice(i,i+n).sort((a,b)=>a.lv-b.lv));
  return out;
};
const build=(cat,ser,spoil,lv=0,n=10)=>byLevel(shuf(collect(cat,ser,spoil)),lv,n);
const collect=(cat,ser,spoil)=>{
  if(ser&&ser!=="all")return serQs(ser,spoil);
  const out=[],has=c=>cat==="all"||cat===c;
  if(has("s"))S.forEach(([k,p,lv])=>out.push({c:"s",lv:lv||2,p,ask:"เรื่องย่อนี้คือเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}));
  if(has("c"))C.forEach(([nm,k,lv])=>out.push({c:"c",lv:lv||2,p:nm,big:1,ask:"ตัวละครนี้มาจากเรื่องอะไร?",o:titleOpts(k),n:nm+" มาจาก "+TT[k][0]}));
  if(has("q"))Q.forEach(([qt,k,sp,lv])=>out.push({c:"q",lv:lv||2,p:"“"+qt+"”",ask:"ประโยคนี้มาจากเรื่องอะไร?",o:titleOpts(k),n:"พูดโดย "+sp+" ใน "+TT[k][0]}));
  if(has("e"))Object.keys(EM).forEach(k=>out.push({c:"e",lv:EL[k]||2,p:EM[k],big:1,ask:"อีโมจินี้คือเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}));
  if(has("t")){TR.forEach(([q,a,d,n,lv])=>out.push({c:"t",lv:lv||2,p:q,ask:"เลือกคำตอบที่ถูกต้อง",o:mc(q,a,d),n}));SER.forEach(k=>A[k].filter(r=>spoil||!r[3]).forEach(([q,a,d,sp,lv])=>out.push({c:"t",sp,lv:lv||2,tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n:"เฉลย: "+a})))}
  return out;
};
const hintFor=q=>{const r=q.o.find(o=>o.ok);if(r.e)return `ชื่อภาษาอังกฤษยาว ${r.e.replace(/[^A-Za-z0-9]/g,"").length} ตัวอักษร (ไม่นับเว้นวรรคและเครื่องหมาย)`;const ch=[...r.t.replace(/\s/g,"")];return `ขึ้นต้นด้วย "${ch[0]}" ยาว ${ch.length} ตัวอักษร`};
if(typeof module!=="undefined")module.exports={DB,setData,loadDeck,build,serQs,hintFor,LVNAME};
