/// Observe media metadata in its own frame. Do not decrypt, modify
/// responses, bypass access checks, suppress source ads or transfer credentials.
const mayaCinemaObserverScript = r'''
(() => {
  if (window.__mayaCinemaObserved || location.protocol !== 'https:') return;
  window.__mayaCinemaObserved = true;
  const candidates = [];
  const rejected = new Set();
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
        /\.mkv$/i.test(u.pathname) || /matroska/i.test(type) ? 'mkv' :
        /\.webm$/i.test(u.pathname) || /video\/webm/i.test(type) ? 'webm' : '';
      if (!format || rejected.has(u.href) || candidates.some(c => c.url === u.href)) return;
      candidates.push({url:u.href, format});
      if (candidates.length > 32) candidates.shift();
    } catch (_) {}
  };
  if (window.fetch) {
    const original = window.fetch;
    window.fetch = function(...args) {
      return original.apply(this, args).then(response => {
        if (response.ok) {
          const type = response.headers.get('content-type') || '';
          note(typeof args[0] === 'string' ? args[0] : args[0]?.url, type);
          note(response.url, type);
        }
        return response;
      });
    };
  }
  if (window.XMLHttpRequest) {
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(...args) {
      this.addEventListener('load', () => {
        try {
          if (this.status >= 200 && this.status < 300) {
            const type = this.getResponseHeader('content-type') || '';
            note(args[1], type);
            note(this.responseURL, type);
          }
        } catch (_) {}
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
      video.muted = true;
      video.defaultMuted = true;
      if (video.readyState < 1 ||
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
  window.__mayaCinemaReject = raw => {
    rejected.add(raw);
    for (let i = candidates.length - 1; i >= 0; i--) {
      if (candidates[i].url === raw) candidates.splice(i, 1);
    }
    sent = false;
    tick();
  };
  try {
    MayaCinemaMedia.onmessage = event => window.__mayaCinemaReject(String(event.data || ''));
  } catch (_) {}
  document.addEventListener('loadedmetadata',tick,true);
  document.addEventListener('durationchange',tick,true);
  document.addEventListener('timeupdate',tick,true);
  document.addEventListener('playing',tick,true);
  setInterval(tick,750);
})();
''';
