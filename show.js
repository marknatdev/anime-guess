// Show mode client (docs/adr/0001): anonymous sign-in, the room RPCs, and a channel that pings on every change.
// Load supabase-js and questions.js (for DB) first.

/* Host-side pages share "sb-host" (one Google login for host, sets and admin); phones use "sb-play",
   so one browser can be host and player at once. anon=false leaves a visitor signed out. */
const showClient=async(storageKey,anon=true)=>{
  const g=googleReply(); // read before supabase-js looks at the URL
  const sb=supabase.createClient(DB.url,DB.key,{auth:{storageKey}});
  if(g){const {error}=await sb.auth.signInWithIdToken({provider:"google",token:g.token,nonce:g.nonce});
    if(error){console.error(error);alert("เข้าสู่ระบบด้วย Google ไม่สำเร็จ ลองใหม่อีกครั้ง")}}
  let {data:{session}}=await sb.auth.getSession();
  if(!session&&anon){const r=await sb.auth.signInAnonymously();if(r.error)throw r.error;session=r.data.session}
  const rpc=async(fn,args)=>{const {data,error}=await sb.rpc(fn,args);if(error)throw error;return data};
  return {sb,rpc,uid:(session==null?void 0:session.user.id),anonymous:!session||session.user.is_anonymous};
};
/* Google login sends Google's ID token straight back to this page (OpenID implicit flow) and signs in to Supabase with it,
   so Google's account chooser names this site instead of the Supabase project. Each page that has a login button
   (host, sets, admin) is a redirect URI of the OAuth client GOOGLE_ID. Supabase checks the token's nonce. */
const GOOGLE_ID="138342388285-k54mdm2otv8jqlela92ik5vpjsr4eg58.apps.googleusercontent.com";
const rand=()=>btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(24))));
const loginGoogle=async()=>{
  const nonce=rand(),state=rand();
  const hashed=[...new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(nonce)))].map(b=>b.toString(16).padStart(2,"0")).join("");
  sessionStorage.setItem("google-login",JSON.stringify({nonce,state}));
  location.assign("https://accounts.google.com/o/oauth2/v2/auth?"+new URLSearchParams({client_id:GOOGLE_ID,response_type:"id_token",
    scope:"openid email profile",redirect_uri:location.origin+location.pathname,nonce:hashed,state,prompt:"select_account"}));
};
// Google's reply in the URL hash: {token, nonce} when it answers the login this tab started, else null. Clears the hash.
const googleReply=()=>{
  const h=new URLSearchParams(location.hash.slice(1));
  if(!h.has("id_token")&&!h.has("error"))return null;
  history.replaceState(null,"",location.href.split("#")[0]);
  const saved=JSON.parse(sessionStorage.getItem("google-login")||"null");sessionStorage.removeItem("google-login");
  return saved&&h.has("id_token")&&h.get("state")===saved.state?{token:h.get("id_token"),nonce:saved.nonce}:null; // error = cancelled
};
/* Login line for host-side pages; me is the me() result, or null when signed out or anonymous. */
const whoHtml=me=>(me==null?void 0:me.email)?`<span>${esc(me.email)}${me.allowed?"":" · บัญชีนี้ยังไม่ได้รับสิทธิ์ ติดต่อผู้ดูแล"}</span><button class="mini" data-logout>ออกจากระบบ</button>`
  :`<button class="btn alt" data-login>เข้าสู่ระบบด้วย Google</button>`;

/* Calls onState(room_state) after every change, on (re)subscribe and when the tab wakes: phones sleep and miss pings.
   Phones pass `me` to show up as online; the host gets onPresence(list of online user ids). */
const watchRoom=(c,code,{onState,onStatus,onPresence,onError,me,get,topic="room:"})=>{ // the music queue uses topic "jukebox:"
  let t=null;
  get=get||(()=>c.rpc("room_state",{p_code:code})); // the big screen passes its own reader
  const refresh=()=>{clearTimeout(t);t=setTimeout(async()=>{try{onState(await get())}catch(e){(onError==null?void 0:onError(e))}},30)};
  const ch=c.sb.channel(topic+code,{config:{presence:{key:c.uid||""}}})
    .on("broadcast",{event:"changed"},refresh)
    .on("presence",{event:"sync"},()=>(onPresence==null?void 0:onPresence(Object.keys(ch.presenceState()))))
    .subscribe(s=>{if(s==="SUBSCRIBED"){refresh();if(me)ch.track(me)}(onStatus==null?void 0:onStatus(s))});
  const wake=()=>{if(!document.hidden)refresh()};
  document.addEventListener("visibilitychange",wake);
  return {refresh,stop:()=>{clearTimeout(t);document.removeEventListener("visibilitychange",wake);c.sb.removeChannel(ch)}};
};

/* ---------- views shared by the controller (host.html) and the big screen (screen.html) ---------- */
const nameIn=(st,id)=>(st.players.find(p=>p.id===id)||{}).name||"";
const teamOutOf=(st,p)=>st.teams>0&&p.team!=null&&st.out_teams.includes(p.team);
// [team number, name, total, members], best first; a team's score is the sum of its members'
const teamTotals=st=>Array.from({length:st.teams},(_,i)=>{const m=st.players.filter(p=>p.team===i+1);return [i+1,st.team_names[i],m.reduce((a,p)=>a+p.score,0),m]}).sort((a,b)=>b[2]-a[2]);
// Scoreboard. `controls` adds the host's team move and +/- buttons.
const boardHtml=(st,online,controls)=>{
  const on=new Set(online),q=st.question;
  const row=p=>{
    const qi=st.queue.indexOf(p.id),mk=st.phase==="lobby"||!q?"":st.out.includes(p.id)||teamOutOf(st,p)?"✗":st.buzzer===p.id?"🔔":qi>=0?`คิว ${qi+1}`:"";
    const move=controls&&st.teams?`<select class="mini" data-move="${esc(p.id)}" aria-label="ย้ายทีม ${esc(p.name)}"><option value="">ไม่มีทีม</option>${st.team_names.slice(0,st.teams).map((n,i)=>`<option value="${i+1}"${p.team===i+1?" selected":""}>${esc(n)}</option>`).join("")}</select>`:"";
    const adj=controls?`<button class="mini" data-adj="${esc(p.id)}" data-d="50" aria-label="เพิ่ม 50 ให้ ${esc(p.name)}">+</button><button class="mini" data-adj="${esc(p.id)}" data-d="-50" aria-label="ลด 50 ของ ${esc(p.name)}">−</button>`:"";
    return `<li class="${st.buzzer===p.id?"buzz":""}"><span class="dot${on.has(p.id)?"":" off"}" title="${on.has(p.id)?"ออนไลน์":"หลุด"}"></span><span class="nm">${esc(p.name)}</span><span class="mk">${mk}</span><span class="sc">${p.score}</span>${move}${adj}</li>`};
  const list=st.players,loose=list.filter(p=>!st.teams||p.team==null);
  return !list.length?`<li class="empty">ยังไม่มีผู้เล่น</li>`
    :st.teams?teamTotals(st).map(([t,n,total,m])=>`<li class="team"><span class="tdot t${t}"></span><span class="nm">${esc(n)}</span><span class="sc">${total}</span></li>${m.map(row).join("")}`).join("")+(loose.length?`<li class="team"><span class="nm">ยังไม่เลือกทีม</span></li>${loose.map(row).join("")}`:"")
    :list.map(row).join("");
};
const panelHtml=st=>{const q=st.question;return `<span class="tag">${esc((q.sp?"ภาคล่าสุด · ":"")+(q.tag||CATNAME[q.c]||"")+(q.lv?" · "+LVNAME[q.lv]:""))}</span><span class="qno">ข้อที่ ${st.q_no}${st.count?"/"+st.count:""}</span><div class="bubble"><p class="prompt${q.big?" big":""}">${esc(q.p)}</p><p class="ask">${esc(q.ask||"")}</p></div>`};
// The options. `key` marks the right one before the reveal: the host's view only.
const answersHtml=(q,rev,key)=>q.open
  ?(rev||key?`<div class="answers"><div class="ans ok"><span class="k">✓</span><span class="t">${esc(q.o[0].t)}</span></div></div>`:"")
  :`<div class="answers">${q.o.map((o,j)=>`<div class="ans${rev?(o.ok?" ok":" dim"):key&&o.ok?" ok":""}"><span class="k">${j+1}</span><span class="t">${esc(o.t)}</span>${o.e?`<span class="e">${esc(o.e)}</span>`:""}</div>`).join("")}</div>`;
// [text, extra class] for the line under the options
const statusOf=st=>{
  const q=st.question,r=st.result,wrong=r&&!r.ok?`${r.name} ตอบผิด! `:"";
  if(st.phase==="open")return [wrong?wrong+(st.teams?"ทีมอื่นกดกระดิ่งได้":"คนอื่นกดกระดิ่งได้"):"รอกดกระดิ่ง…",""];
  if(st.phase==="locked")return [`${wrong}🔔 ${nameIn(st,st.buzzer)}${wrong?" ตอบต่อ":" กดก่อน!"}${st.queue.length?" · คิวถัดไป: "+st.queue.map(id=>nameIn(st,id)).join(", "):""}`," buzz"];
  if(st.phase==="reveal")return [((r==null?void 0:r.ok)?`${r.name} ตอบถูก +${r.gain}!`:"เฉลย: "+q.o.find(o=>o.ok).t)+(q.n?" · "+q.n:""),""];
  return ["",""];
};
const endHtml=st=>{
  const list=st.players,tt=st.teams?teamTotals(st):null;
  return `<span class="tag">จบเกม</span><div class="end"><h2>ผู้ชนะ</h2>${tt?`<div class="score">${esc(tt[0][1])}</div><p class="ask">${tt.map(([,n,total],i)=>`อันดับ ${i+1}: ${esc(n)} (${total})`).join(" · ")}</p>`:`<div class="score">${list[0]?esc(list[0].name):"-"}</div><p class="ask">${list.slice(0,3).map((p,i)=>`อันดับ ${i+1}: ${esc(p.name)} (${p.score})`).join(" · ")}</p>`}</div>`;
};
