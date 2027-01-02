import test from 'node:test';
import assert from 'node:assert/strict';
import {OpenStreetMapTiles} from './osm_maps.mjs';
function fixture() {
  const sources = {}, layers = {route:{}}, paint = [];
  return {sources,layers,paint,getLayer:id=>layers[id],addSource:(id,data)=>sources[id]=data,
    addLayer:(data,before)=>{assert.equal(before,'route');layers[data.id]=data;},
    setPaintProperty:(...args)=>paint.push(args)};
}
const config = {tile_url:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',attribution:'© OpenStreetMap contributors'};
test('3D map loads OSM through public config once and keeps routes above tiles', async()=>{
  const map=fixture(),urls=[],credits=[];
  const tiles=new OpenStreetMapTiles(map,{fetcher:async url=>{urls.push(url);return {ok:true,json:async()=>config};},onCredit:value=>credits.push(value)});
  await tiles.configure('ar','day');await tiles.configure('en','night');
  assert.deepEqual(urls,['/api/zos/maps/config']);assert.deepEqual(credits,[config.attribution]);
  assert.deepEqual(map.sources.streets.tiles,[config.tile_url]);
  assert.ok(map.paint.some(([_,prop,value])=>prop==='raster-brightness-max'&&value===.55));
  tiles.dispose();
});
test('invalid map configuration falls back visibly',async()=>{
  let errors=0;const map=fixture();
  await new OpenStreetMapTiles(map,{fetcher:async()=>({ok:true,json:async()=>({tile_url:'http://bad.invalid'})}),onError:()=>errors++}).configure('en','day');
  assert.equal(errors,1);assert.equal(map.sources.streets,undefined);
});
test('a disposed renderer ignores a late configuration',async()=>{
  let resolve;const map=fixture(),tiles=new OpenStreetMapTiles(map,{fetcher:()=>new Promise(r=>resolve=r)});
  const pending=tiles.configure('en','day');tiles.dispose();resolve({ok:true,json:async()=>config});await pending;
  assert.equal(map.sources.streets,undefined);
});
