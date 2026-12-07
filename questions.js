// Built-in deck builder. The data lives in Supabase (docs/adr/0003): call loadDeck() before build().
// Loaded by index/host as a classic script and by tests via require.
const DB=/^(localhost|127\.0\.0\.1)$/.test(globalThis.location?.hostname??"localhost")
  ?{url:"http://127.0.0.1:54321",key:"sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH"}
  :{url:"https://noiaxubuvqtzmpsroyfp.supabase.co",key:"sb_publishable_cNxJ_AxbwSe7GfeZ9dibiA_c9_dtd3M"}; // production (public key)
let TT,KEYS,S,C,Q,TR,TRK,A,EM,SER;
const setData=d=>{({TT,S,C,Q,TR,TRK,A,EM}=d);KEYS=Object.keys(TT);SER=Object.keys(A);return d};
/* fetch the deck; on failure fall back to the last one cached in this browser (the snapshot) */
const loadDeck=async()=>{
  try{
    const r=await fetch(DB.url+"/rest/v1/rpc/solo_deck",{method:"POST",headers:{apikey:DB.key,"content-type":"application/json"},body:"{}",signal:AbortSignal.timeout(8000)});
    if(!r.ok)throw new Error("HTTP "+r.status);
    const d=await r.json();
    try{localStorage.setItem("animequiz-deck",JSON.stringify(d))}catch(e){}
    return setData(d);
  }catch(e){
    const snap=localStorage.getItem("animequiz-deck");
    if(!snap)throw e;
    return setData(JSON.parse(snap));
  }
};
const CATS=[["all","สุ่มทั้งหมด"],["s","เรื่องย่อ"],["c","ตัวละคร"],["q","คำพูดเด็ด"],["e","อีโมจิ"],["t","ความรู้"]];
const CATNAME={s:"เรื่องย่อ",c:"ตัวละคร",q:"คำพูดเด็ด",e:"ทายจากอีโมจิ",t:"ความรู้อนิเมะ"};
const esc=v=>String(v).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const shuf=a=>{a=a.slice();for(let i=a.length-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[a[i],a[j]]=[a[j],a[i]]}return a};
const titleOpts=k=>shuf([k,...shuf(KEYS.filter(x=>x!==k)).slice(0,3)]).map(x=>({t:TT[x][0],e:TT[x][1],ok:x===k}));
const mc=(q,a,d)=>shuf([a,...d]).map(x=>({t:x,ok:x===a}));
const serQs=(k,spoil)=>[
  ...(A[k]||[]).filter(r=>spoil||!r[3]).map(([q,a,d,sp])=>({c:"t",sp,tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n:"เฉลย: "+a})),
  ...TR.map((r,i)=>[r,TRK[i]]).filter(([,kk])=>kk===k).map(([[q,a,d,n]])=>({c:"t",tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n})),
  ...(EM[k]?[{c:"e",p:EM[k],big:1,ask:"อีโมจินี้คือเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}]:[])];
const build=(cat,ser,spoil)=>{
  if(ser&&ser!=="all")return shuf(serQs(ser,spoil));
  const out=[],has=c=>cat==="all"||cat===c;
  if(has("s"))S.forEach(([k,p])=>out.push({c:"s",p,ask:"เรื่องย่อนี้คืออนิเมะเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}));
  if(has("c"))C.forEach(([nm,k])=>out.push({c:"c",p:nm,big:1,ask:"ตัวละครนี้มาจากเรื่องอะไร?",o:titleOpts(k),n:nm+" มาจาก "+TT[k][0]}));
  if(has("q"))Q.forEach(([qt,k,sp])=>out.push({c:"q",p:"“"+qt+"”",ask:"ประโยคนี้มาจากเรื่องอะไร?",o:titleOpts(k),n:"พูดโดย "+sp+" ใน "+TT[k][0]}));
  if(has("e"))Object.entries(EM).forEach(([k,em])=>out.push({c:"e",p:em,big:1,ask:"อีโมจินี้คือเรื่องอะไร?",o:titleOpts(k),n:"เฉลย: "+TT[k][0]}));
  if(has("t")){TR.forEach(([q,a,d,n])=>out.push({c:"t",p:q,ask:"เลือกคำตอบที่ถูกต้อง",o:mc(q,a,d),n}));SER.forEach(k=>A[k].filter(r=>spoil||!r[3]).forEach(([q,a,d,sp])=>out.push({c:"t",sp,tag:TT[k][0],p:q,ask:"คำถามจากเรื่อง "+TT[k][0],o:mc(q,a,d),n:"เฉลย: "+a})))}
  return shuf(out);
};
const hintFor=q=>{const r=q.o.find(o=>o.ok);if(r.e)return `ชื่อภาษาอังกฤษยาว ${r.e.replace(/[^A-Za-z0-9]/g,"").length} ตัวอักษร (ไม่นับเว้นวรรคและเครื่องหมาย)`;const ch=[...r.t.replace(/\s/g,"")];return `ขึ้นต้นด้วย "${ch[0]}" ยาว ${ch.length} ตัวอักษร`};
if(typeof module!=="undefined")module.exports={DB,setData,build,serQs,hintFor};
