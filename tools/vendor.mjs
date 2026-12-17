// Builds vendor/supabase.js: the Supabase client (the pinned devDependency) lowered to ES2017 for old phones.
// The CDN build needs ES2021 (Safari 14.5, Chrome 85); older browsers stop at a syntax error and the page shows no buttons.
// A short prelude fills in what it calls that old browsers lack. Run: npm run vendor (then npm run stamp).
import {readFileSync, writeFileSync} from "node:fs";
import {join} from "node:path";
import {createRequire} from "node:module";
import {transformSync} from "esbuild";
const root = join(import.meta.dirname, ".."), require = createRequire(import.meta.url);
const pkg = require("@supabase/supabase-js/package.json");
const src = readFileSync(require.resolve("@supabase/supabase-js/dist/umd/supabase.js"), "utf8");
const prelude = `(function(g){
if(typeof globalThis==="undefined")g.globalThis=g;
if(!Object.fromEntries)Object.fromEntries=function(it){var o={};Array.from(it,function(e){o[e[0]]=e[1]});return o};
if(typeof AbortController==="undefined"){g.AbortController=function(){var s={aborted:false,reason:undefined,onabort:null,l:[],
  addEventListener:function(t,f){this.l.push(f)},removeEventListener:function(t,f){this.l=this.l.filter(function(x){return x!==f})},
  throwIfAborted:function(){if(this.aborted)throw this.reason}};this.signal=s;
  this.abort=function(r){if(s.aborted)return;s.aborted=true;s.reason=r;var e={type:"abort",target:s};s.l.forEach(function(f){f(e)});if(s.onabort)s.onabort(e)}}}
})(typeof window!=="undefined"?window:self);
`;
const {code} = transformSync(src, {target: "es2017", minify: true, legalComments: "none"});
// Wrapped in a function so esbuild's top-level helpers (short names like A) do not clash with the pages' globals; only supabase stays global.
writeFileSync(join(root, "vendor/supabase.js"), `/* @supabase/supabase-js ${pkg.version} (MIT), lowered to ES2017 by tools/vendor.mjs */\n` + prelude + "var supabase=(function(){" + code + ";return supabase})();\n");
console.log(`vendor/supabase.js: supabase-js ${pkg.version}, ${(code.length / 1024).toFixed(0)} KB`);
