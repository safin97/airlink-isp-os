import {build} from 'esbuild';
import {cp,mkdir,copyFile} from 'node:fs/promises';
const out='../../../../backend/airlink/vehicle_web';
await mkdir(out,{recursive:true});
await build({entryPoints:['renderer.js'],bundle:true,minify:true,format:'esm',outfile:`${out}/renderer.js`,legalComments:'linked',target:['es2022']});
for(const f of ['index.html','style.css']) await copyFile(f,`${out}/${f}`);
await copyFile('node_modules/maplibre-gl/dist/maplibre-gl.css',`${out}/maplibre.css`);
await cp('node_modules/three/examples/jsm/libs/draco/gltf',`${out}/draco`,{recursive:true});
await cp('node_modules/three/examples/jsm/libs/basis',`${out}/basis`,{recursive:true});
for(const [p,n] of [['three/LICENSE','THREE-LICENSE'],['maplibre-gl/LICENSE.txt','MAPLIBRE-LICENSE']]) await copyFile(`node_modules/${p}`,`${out}/${n}`);

for(const f of ['maplibre-gl-worker.mjs','maplibre-gl-shared.mjs']) await copyFile('node_modules/maplibre-gl/dist/'+f, `${out}/${f}`);
