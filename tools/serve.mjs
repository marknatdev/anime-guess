// Tiny static server for local testing: node tools/serve.mjs [port]
import {createServer} from "node:http";
import {readFile} from "node:fs/promises";
import {extname, join, normalize} from "node:path";
const root=join(import.meta.dirname,".."),port=+process.argv[2]||5177;
const types={".html":"text/html; charset=utf-8",".js":"text/javascript; charset=utf-8",".css":"text/css; charset=utf-8"};
createServer(async(req,res)=>{
  const path=normalize(decodeURIComponent(new URL(req.url,"http://x").pathname)).replace(/^[\\/]+/,"")||"index.html"; // on Windows normalize turns "/" into "\"
  if(path.startsWith(".."))return res.writeHead(403).end();
  try{const body=await readFile(join(root,path));res.writeHead(200,{"content-type":types[extname(path)]||"application/octet-stream"}).end(body)}
  catch{res.writeHead(404).end("not found")}
}).listen(port,()=>console.log("http://localhost:"+port));
