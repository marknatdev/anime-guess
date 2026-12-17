// Picture and music questions on the big screen (CONTEXT: Picture/music question). Links only, no uploads.

// A YouTube link as {id, t}: the 11-character video id and the start time in seconds from ?t= or ?start=.
// null when the link is not a YouTube video (then it is played as a direct audio file).
const ytOf=url=>{
  let u;try{u=new URL(url)}catch(e){return null}
  const h=u.hostname.replace(/^(www|m|music)\./,"");
  const id=h==="youtu.be"?u.pathname.slice(1)
    :h==="youtube.com"||h==="youtube-nocookie.com"?u.searchParams.get("v")||(u.pathname.match(/^\/(?:shorts|embed|live)\/([^/]+)/)||[])[1]:null;
  if(!/^[\w-]{11}$/.test(id||""))return null;
  const m=(u.searchParams.get("t")||u.searchParams.get("start")||"").match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$/);
  return {id,t:m?(+m[1]||0)*3600+(+m[2]||0)*60+(+m[3]||0):0};
};

// What the screen's media does when the room state goes from prev to st:
// load = a new question's media replaces the old; restart = the host pressed replay;
// run = "play" while buzzing is open and at the reveal, "pause" while someone answers, "stop" otherwise.
const mediaPlan=(prev,st)=>{
  const live=!!st.question&&["open","locked","reveal"].includes(st.phase);
  const key=live?st.q_no:null,was=prev&&prev.question&&["open","locked","reveal"].includes(prev.phase)?prev.q_no:null;
  return {load:key!==was,key,restart:key!==null&&key===was&&st.media_seq!==prev.media_seq,
    run:!live?"stop":st.phase==="locked"?"pause":"play"};
};

/* ---------- players: one for YouTube, one for a direct audio file, with the same calls ---------- */
const audioPlayer=(box,url,start,onErr)=>{
  const a=new Audio(url+(start?"#t="+start:""));a.preload="auto";a.onerror=()=>onErr("file");box.append(a);
  const play=()=>a.play().catch(()=>{}); // before the tap that allows sound this fails; the tap plays again
  return {el:a,play,pause:()=>a.pause(),restart:()=>{a.currentTime=start},stop:()=>{a.pause();a.remove()}};
};
let ytApi=null;
const loadYT=()=>ytApi||(ytApi=new Promise(res=>{
  window.onYouTubeIframeAPIReady=res;
  const s=document.createElement("script");s.src="https://www.youtube.com/iframe_api";document.head.append(s);
}));
// o: {w, h} for the player's size, onEnd when the video finishes (the music queue's player screen).
const ytPlayer=(box,id,start,onErr,o={})=>{
  let p=null,ready=false,want="pause",gone=false,vol=null;
  const div=document.createElement("div");box.append(div);
  const apply=()=>{if(!ready||gone)return;want==="play"?p.playVideo():p.pauseVideo();
    if(vol){p.setVolume(vol[0]);vol[1]?p.mute():p.unMute()}};
  loadYT().then(()=>{if(gone)return;
    p=new YT.Player(div,{width:o.w||480,height:o.h||270,videoId:id, // the player needs at least 200x200 on the page
      playerVars:{start,playsinline:1,rel:0,controls:0,disablekb:1},
      events:{onReady:()=>{ready=true;apply()},onError:e=>onErr(e.data),onAutoplayBlocked:()=>onErr("blocked"),
        onStateChange:e=>{if(e.data===0)(o.onEnd==null?void 0:o.onEnd())}}})});
  return {play:()=>{want="play";apply()},pause:()=>{want="pause";apply()},
    volume:(v,m)=>{vol=[v,m];apply()}, // 0-100 and mute: all YouTube's player lets a page change
    restart:()=>{if(ready)p.seekTo(start,true);apply()}, // a paused player stays paused after a seek
    state:()=>(p==null?void 0:(p.getPlayerState==null?void 0:p.getPlayerState())), // 1 = playing
    stop:()=>{gone=true;try{(p==null?void 0:p.destroy())}catch(e){}div.remove()}};
};
// The player for a question's music, or null. onErr gets YouTube's error code (101/150: embedding is off), "file" or "blocked" (no tap yet).
// restart only goes back to the start; play/pause decide whether it runs.
const mediaPlayer=(box,q,onErr)=>{
  if(!q.au)return null;
  const yt=ytOf(q.au);
  return yt?ytPlayer(box,yt.id,(q.at!=null?q.at:yt.t),onErr):audioPlayer(box,q.au,q.at||0,onErr);
};

if(typeof module!=="undefined")module.exports={ytOf,mediaPlan};
