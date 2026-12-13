// YouTube search for the music queue (docs/adr/0008). The API key stays here as a secret.
// POST {code, q}   -> {results: [{video, title, channel}]}   (search_gate decides: in the jukebox, 10/hour, 24h cache)
// POST {code, url} -> {title}                                 (a pasted link: oEmbed, no quota)
import {createClient} from "npm:@supabase/supabase-js@2";

const cors = {"Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type"};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers: {...cors, "content-type": "application/json"}});
const env = (k: string) => Deno.env.get(k) ?? "";
// search.list titles come HTML-escaped
const unescape = (s: string) => s.replace(/&(amp|lt|gt|quot|#39);/g, (_, e) => ({amp: "&", lt: "<", gt: ">", quot: '"', "#39": "'"})[e as string]!);

Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response("ok", {headers: cors});
  let body: {code?: string, q?: string, url?: string};
  try { body = await req.json(); } catch { return json({error: "bad request"}, 400); }
  const user = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {global: {headers: {Authorization: req.headers.get("Authorization") ?? ""}}});

  if (body.url) {
    const r = await fetch("https://www.youtube.com/oembed?format=json&url=" + encodeURIComponent(body.url));
    return r.ok ? json({title: (await r.json()).title}) : json({error: "not found"}, 404);
  }

  const {data: gate, error} = await user.rpc("search_gate", {p_code: body.code ?? "", p_q: body.q ?? ""});
  if (error) return json({error: error.message}, error.message === "search limit" ? 429 : 403);
  if (gate.results) return json({results: gate.results});

  const r = await fetch("https://www.googleapis.com/youtube/v3/search?" + new URLSearchParams({
    part: "snippet", type: "video", videoEmbeddable: "true", maxResults: "10", q: gate.q, key: env("YOUTUBE_API_KEY")}));
  if (!r.ok) return json({error: "youtube"}, 502); // 403 when the day's quota is used up
  const results = ((await r.json()).items ?? []).map((i: {id: {videoId: string}, snippet: {title: string, channelTitle: string}}) =>
    ({video: i.id.videoId, title: unescape(i.snippet.title), channel: unescape(i.snippet.channelTitle)}));
  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
  const stored = await admin.rpc("search_store", {p_q: gate.q, p_results: results});
  if (stored.error) console.error("search_store", stored.error); // the cache stays empty: every repeat search costs quota
  return json({results});
});
