// OSM raster basemap. Browser caching and the real document referrer are preserved.
export class OpenStreetMapTiles {
  constructor(map, {fetcher = fetch, onCredit = () => {}, onError = () => {}} = {}) {
    Object.assign(this, {map, fetcher, onCredit, onError});
    this.abort = new AbortController();
  }
  configure(language, theme) {
    this.theme = theme;
    if (this.loaded) { this.appearance(); return this.pending; }
    if (this.pending || this.disposed) return this.pending;
    this.pending = (async () => {
      try {
        const response = await this.fetcher('/api/zos/maps/config', {signal:this.abort.signal});
        if (!response.ok) throw new Error('Map configuration unavailable');
        const config = await response.json();
        const url = new URL(config.tile_url);
        if (url.protocol !== 'https:' || !['{x}','{y}','{z}'].every(p => config.tile_url.includes(p))) throw new Error('Invalid map configuration');
        if (this.disposed) return;
        this.map.addSource('streets', {type:'raster', tiles:[config.tile_url], tileSize:256, minzoom:0, maxzoom:19});
        this.map.addLayer({id:'streets',type:'raster',source:'streets'}, this.map.getLayer('route') ? 'route' : undefined);
        this.loaded = true;
        this.onCredit(config.attribution || '© OpenStreetMap contributors');
        this.appearance();
      } catch (error) { if (!this.disposed && error.name !== 'AbortError') this.onError(); }
    })();
    return this.pending;
  }
  appearance() {
    if (!this.map.getLayer('streets')) return;
    this.map.setPaintProperty('streets', 'raster-brightness-max', this.theme === 'night' ? .55 : 1);
    this.map.setPaintProperty('streets', 'raster-saturation', this.theme === 'night' ? -.5 : 0);
  }
  dispose() { this.disposed = true; this.abort.abort(); }
}
