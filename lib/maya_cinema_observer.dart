/// Observe normal media playback in its own frame. Do not decrypt, modify
/// responses, bypass access checks, suppress source ads or transfer credentials.
const mayaCinemaObserverScript = r'''
(() => {
  if (window.__mayaCinemaObserved || location.protocol !== 'https:') return;
  window.__mayaCinemaObserved = true;
  const candidates = [];
  let sent = false, protectedMedia = false;
  const emit = data => {
    try { MayaCinemaMedia.postMessage(JSON.stringify(data)); } catch (_) {}
  };
  const note = (raw, type = '') => {
    try {
      const u = new URL(raw, location.href);
      if (u.protocol !== 'https:' || u.username || u.password || u.hash) return;
      if (/(^|[/_.-])(ads?|vast|preroll|doubleclick)([/_.-]|$)/i.test(u.pathname)) return;
      let format = /\.m3u8$/i.test(u.pathname) || /mpegurl/i.test(type) ? 'hls' :
        /\.mp4$/i.test(u.pathname) || /video\/mp4/i.test(type) ? 'mp4' :
        /\.webm$/i.test(u.pathname) || /video\/webm/i.test(type) ? 'webm' : '';
      if (!format || candidates.some(c => c.url === u.href)) return;
      candidates.push({url:u.href, format});
      if (candidates.length > 32) candidates.shift();
    } catch (_) {}
  };
  if (window.fetch) {
    const original = window.fetch;
    window.fetch = function(...args) {
      return original.apply(this, args).then(response => {
        note(response.url, response.headers.get('content-type') || '');
        return response;
      });
    };
  }
  if (window.XMLHttpRequest) {
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(...args) {
      this.addEventListener('load', () => {
        try { note(this.responseURL, this.getResponseHeader('content-type') || ''); } catch (_) {}
      }, {once:true});
      return open.apply(this,args);
    };
  }
  document.addEventListener('encrypted', () => {
    protectedMedia = true;
    if (!sent) emit({type:'protected'});
  }, true);
  const tick = () => {
    if (sent || protectedMedia || document.hidden) return;
    for (const video of document.querySelectorAll('video')) {
      if (video.mediaKeys) { protectedMedia = true; emit({type:'protected'}); return; }
      if (video.paused || video.readyState < 2 || video.currentTime < 1 ||
          !Number.isFinite(video.duration) || video.duration < 120 || video.duration > 86400) continue;
      if (video.closest('.video-ads,.ima-ad-container,.vjs-ad-playing,.jw-flag-ads,.plyr--ads')) continue;
      note(video.currentSrc);
      if (!candidates.length) continue;
      const direct = candidates.find(c => c.url === video.currentSrc);
      const media = direct || [...candidates].reverse().find(c => c.format === 'hls') || candidates[candidates.length - 1];
      sent = true;
      emit({...media, type:'media', frame:location.href, duration:video.duration, position:video.currentTime, drm:false});
      return;
    }
  };
  document.addEventListener('timeupdate',tick,true);
  document.addEventListener('playing',tick,true);
  setInterval(tick,750);
})();
''';
