// Show mode client (docs/adr/0001): anonymous sign-in, the room RPCs, and a channel that pings on every change.
// Load supabase-js and questions.js (for DB) first.

/* Each page keeps its own session, so one browser can be host and player at once. */
const showClient=async storageKey=>{
  const sb=supabase.createClient(DB.url,DB.key,{auth:{storageKey}});
  let {data:{session}}=await sb.auth.getSession();
  if(!session){const r=await sb.auth.signInAnonymously();if(r.error)throw r.error;session=r.data.session}
  const rpc=async(fn,args)=>{const {data,error}=await sb.rpc(fn,args);if(error)throw error;return data};
  return {sb,rpc,uid:session.user.id};
};

/* Calls onState(room_state) after every change, on (re)subscribe and when the tab wakes: phones sleep and miss pings.
   Phones pass `me` to show up as online; the host gets onPresence(list of online user ids). */
const watchRoom=(c,code,{onState,onStatus,onPresence,onError,me})=>{
  let t=null;
  const refresh=()=>{clearTimeout(t);t=setTimeout(async()=>{try{onState(await c.rpc("room_state",{p_code:code}))}catch(e){onError?.(e)}},30)};
  const ch=c.sb.channel("room:"+code,{config:{presence:{key:c.uid}}})
    .on("broadcast",{event:"changed"},refresh)
    .on("presence",{event:"sync"},()=>onPresence?.(Object.keys(ch.presenceState())))
    .subscribe(s=>{if(s==="SUBSCRIBED"){refresh();if(me)ch.track(me)}onStatus?.(s)});
  const wake=()=>{if(!document.hidden)refresh()};
  document.addEventListener("visibilitychange",wake);
  return {refresh,stop:()=>{clearTimeout(t);document.removeEventListener("visibilitychange",wake);c.sb.removeChannel(ch)}};
};
