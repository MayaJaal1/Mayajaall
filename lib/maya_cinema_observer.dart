/// Observe media metadata in its own frame. Do not decrypt, modify
/// responses, bypass access checks, suppress source ads or transfer credentials.
const mayaCinemaObserverScript = r'''
(() => {
  if (window.__mayaCinemaObserved || location.protocol !== 'https:') return;
  window.__mayaCinemaObserved = true;
  // Apply before player clicks and when a frame replaces or unmutes its media.
  const silence = node => {
    if (!node || !/^(VIDEO|AUDIO)$/i.test(node.tagName)) return;
    if (!node.defaultMuted) node.defaultMuted = true;
    if (!node.muted) node.muted = true;
  };
  for (const name of ['loadstart','play','playing','volumechange']) {
    document.addEventListener(name, event => silence(event.target), true);
  }
  const candidates = [];
  const rejected = new Set();
  const minimumDuration = 120;
  const diagnostics = false;
  const preferredAudio = '';
  const audioNames={hi:['hindi','हिन्दी','हिंदी'],en:['english'],ta:['tamil','தமிழ்'],te:['telugu','తెలుగు'],
    bn:['bengali','bangla','বাংলা'],ml:['malayalam','മലയാളം'],kn:['kannada','ಕನ್ನಡ'],mr:['marathi','मराठी'],pa:['punjabi','ਪੰਜਾਬੀ'],
    gu:['gujarati','ગુજરાતી'],ur:['urdu','اردو'],id:['indonesian','bahasa indonesia'],th:['thai','ไทย'],
    ko:['korean'],ja:['japanese'],es:['spanish','español'],fr:['french','français'],ar:['arabic'],
    ru:['russian'],pt:['portuguese'],de:['german'],it:['italian'],tr:['turkish'],zh:['chinese','mandarin']};
  const sevenAudio = false;
  const requestedLabel = '';
  let audioChosen=false,audioChangedAt=0,menuWait=0;
  let menuLabels=[],activeLabel='',oldSource='',priorMaster=null;
  const readAudio = () => {
    const controls = document.querySelectorAll(
      '#aL button.pi,#audioOptions button,#audioOptions .panel-item,' +
      'select[aria-label*="audio" i] option,.vjs-audio-button .vjs-menu-item,' +
      '[role="menu"][aria-label*="audio" i] [role="menuitemradio"]' +
      (sevenAudio ? ',.jw-settings-submenu-audioTracks .jw-settings-content-item,' +
        '[data-plyr="audio"],select[name="audio" i] option,' +
        '[role="listbox"][aria-label*="audio" i] [role="option"]' : ''));
    const choices = [];
    for (const el of controls) {
      if (el.disabled || el.getAttribute?.('aria-disabled')==='true') continue;
      const label=(el.querySelector?.('.vjs-menu-item-text')?.textContent || el.textContent?.trim() || (sevenAudio && el.getAttribute?.('aria-label')) || '')
        .replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g,' ').replace(/\s+/g,' ').trim();
      if (!label || label.length>64 || /^(?:off|auto|choose audio|select language)$/i.test(label)) continue;
      const active=el.selected===true || ['aria-selected','aria-checked','aria-pressed'].some(k=>el.getAttribute?.(k)==='true') ||
        ['act','active','selected','vjs-selected',...(sevenAudio?['jw-settings-item-active']:[])].some(k=>el.classList?.contains(k));
      if (!choices.some(c=>c.label===label)) choices.push({el,label,active});
      if (!sevenAudio && choices.length>=32) break;
    }
    if (choices.length) {
      menuLabels=sevenAudio ? [...new Set([...menuLabels,...choices.map(c=>c.label)])] : choices.map(c=>c.label);
      activeLabel=choices.find(c=>c.active)?.label || '';
    }
    return choices;
  };
  let sent = false, protectedMedia = false;
  const emit = data => {
    try { MayaCinemaMedia.postMessage(JSON.stringify(data)); } catch (_) {}
  };
  const note = (raw, type = '', role = '') => {
    try {
      const u = new URL(raw, location.href);
      if (u.protocol !== 'https:' || u.username || u.password || u.hash) return;
      if (/(^|[/_.-])(ads?|vast|preroll|doubleclick)([/_.-]|$)/i.test(u.pathname)) return;
      let format = /\.m3u8$/i.test(u.pathname) || /mpegurl/i.test(type) ? 'hls' :
        /\.mp4$/i.test(u.pathname) || /video\/mp4/i.test(type) ? 'mp4' :
        /\.mkv$/i.test(u.pathname) || /matroska/i.test(type) ? 'mkv' :
        /\.webm$/i.test(u.pathname) || /video\/webm/i.test(type) ? 'webm' : '';
      if (!format || rejected.has(u.href)) return;
      const previous = candidates.find(c => c.url === u.href);
      if (previous) { if (role) previous.role = role; return; }
      candidates.push({url:u.href, format, role});
      if (candidates.length > 32) candidates.shift();
    } catch (_) {}
  };
  if (window.fetch) {
    const original = window.fetch;
    window.fetch = function(...args) {
      return original.apply(this, args).then(async response => {
        if (response.ok) {
          let type = response.headers.get('content-type') || '';
          let role = '';
          if (/mpegurl|text\/plain|application\/(?:json|octet-stream)/i.test(type) || /\.m3u8(?:\?|$)/i.test(response.url || '')) {
            try {
              const copy = response.clone();
              let body = '';
              if (copy.body?.getReader) {
                const reader = copy.body.getReader();
                const chunk = await reader.read();
                body = new TextDecoder().decode((chunk.value || new Uint8Array()).slice(0, 262144));
                reader.cancel().catch(() => {});
              } else if (/mpegurl/i.test(type)) body = (await copy.text()).slice(0, 262144);
              if (body.trimStart().startsWith('#EXTM3U')) type = 'application/vnd.apple.mpegurl';
              if (/#EXT-X-STREAM-INF:.*(?:RESOLUTION=|CODECS=.*(?:avc|hvc|hev|av01|vp0))/i.test(body)) role = 'master';
              else if (/#EXT-X-STREAM-INF:.*CODECS="?mp4a/i.test(body)) role = 'audio';
            } catch (_) {}
          }
          note(typeof args[0] === 'string' ? args[0] : args[0]?.url || String(args[0]), type, role);
          note(response.url, type, role);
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
            let role = '';
            try { if (/#EXT-X-STREAM-INF:.*(?:RESOLUTION=|CODECS=.*(?:avc|hvc|hev|av01|vp0))/i.test(this.responseText || '')) role = 'master'; } catch (_) {}
            note(args[1], type, role);
            note(this.responseURL, type, role);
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
  // Only enabled for a MultiMovies session, in the advertised player origin.
  const mirrorOrigin = '';
  const mirrorNames=['vidshared','filesunny','todayfiles','vidara','streamhg','hdplay4u'];
  const tried=new Set();
  let nextMirrorAt=Date.now()+3000;
  const checkMirror=()=>{
    if(!mirrorOrigin || location.origin!==mirrorOrigin || Date.now()<nextMirrorAt ||
       document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha') ||
       Array.from(document.querySelectorAll('video')).some(v=>v.mediaKeys||v.readyState>=2||v.currentTime>0))return;
    const label=b=>(b.textContent||b.getAttribute('aria-label')||'').toLowerCase().replace(/\s+/g,'').replace(/active$/,'');
    const usable=b=>!b.disabled && b.getAttribute('aria-disabled')!=='true' && !b.closest('a,form,[data-ad],.ads,.advertisement') && b.getClientRects().length;
    const buttons=Array.from(document.querySelectorAll('button,[role="option"],[role="menuitem"],[role="button"],[data-server-name],.server-option,.server-item')).filter(usable);
    const options=buttons.filter(b=>mirrorNames.includes(label(b)));
    if(!options.length)return;
    const trigger=options.find(b=>b.hasAttribute('aria-haspopup')||b.hasAttribute('aria-expanded')||b.matches('.server-toggle,.server-dropdown-toggle,[data-bs-toggle="dropdown"]'));
    if(trigger)tried.add(label(trigger));
    const list=options.filter(b=>b!==trigger);
    for(const b of list)if(b.matches('.active,[aria-selected="true"],[aria-checked="true"]')||/active\s*$/i.test(b.textContent))tried.add(label(b));
    if(list.length<2){
      if(trigger&&trigger.getAttribute('aria-expanded')!=='true'&&tried.size<mirrorNames.length){
        nextMirrorAt=Date.now()+500;trigger.click();
      }
      return;
    }
    const target=list.find(b=>!tried.has(label(b)));
    if(!target)return;
    tried.add(label(target));nextMirrorAt=Date.now()+2400;
    target.click();
  };
  const tick = () => {
    // Source preparation is intentionally hidden behind the MayaJaal UI. The
    // Android lifecycle, rather than document visibility, owns its lifetime.
    if (sent || protectedMedia) return;
    // Recognize explicit failures only on the observed player providers. Never
    // remove a sandbox, change access controls or mistake an ad for the movie.
    const playerHost=new URL(location.href).hostname;
    if(['vidcore.io','vidfast.vc','vidy.st','player-4aq.pages.dev'].includes(playerHost) && !document.querySelector('video,iframe')){
      const heading=(document.querySelector('h1,h2')?.textContent||'').trim();
      const text=(document.body?.innerText||'').trim();
      if(/^Please Disable Sandbox$/i.test(heading) ||
          text.length<512 && /^upstream connect error or disconnect\/reset before headers\./i.test(text)){
        sent=true;emit({type:'sourceError',frame:location.href,reason:/^Please Disable Sandbox$/i.test(heading)?'unsupported_frame':'unavailable'});return;
      }
    }
    for (const node of document.querySelectorAll('video,audio')) silence(node);
    if(mirrorOrigin)try{checkMirror();}catch(_){}
    const choices=readAudio();
    if ((preferredAudio || requestedLabel) && !audioChosen) {
      const names=audioNames[preferredAudio]||[];
      const choice=choices.find(c=>requestedLabel ? c.label===requestedLabel :
        names.some(name=>c.label.toLowerCase().includes(name)));
      if (choice) {
        audioChosen=true;
        if (choice.active) return;
        const el=choice.el;
        oldSource=document.querySelector('video')?.currentSrc || '';
        audioChangedAt=Date.now();
        // Some HLS players switch audio renditions without reloading the
        // shared master. Only the native decoder can choose its rendition.
        priorMaster=[...candidates].reverse().find(c=>c.role==='master');
        candidates.length=0;
        if(el.tagName==='OPTION'){
          el.parentElement.value=el.value;el.parentElement.dispatchEvent(new Event('change',{bubbles:true}));
        } else el.click();
        return;
      }
    }
    if(audioChangedAt && Date.now()-audioChangedAt<500)return;
    if (!window.__mayaFramePlayRequested) {
      const button = document.querySelector('.vjs-big-play-button,.jw-icon-display,.plyr__control--overlaid,#centerToggle,button[aria-label="Play"]');
      if (button) { window.__mayaFramePlayRequested = true; button.click(); }
    }
    for (const video of document.querySelectorAll('video')) {
      if (video.mediaKeys) { protectedMedia = true; emit({type:'protected'}); return; }
      video.muted = true;
      video.defaultMuted = true;
      if (video.paused && !window.__mayaAudioPlay && document.querySelector('button#aBtn[title="Audio"]') &&
          typeof video.play === 'function' && !video.ended) {
        window.__mayaAudioPlay=true;
        video.play().catch(()=>{});
      }
      if (video.readyState < 1 ||
          !Number.isFinite(video.duration) || video.duration < minimumDuration || video.duration > 86400) continue;
      if (video.closest('.video-ads,.ima-ad-container,.vjs-ad-playing,.jw-flag-ads,.plyr--ads')) continue;
      // Some providers populate their language list only after Audio opens.
      if (!menuLabels.length) {
        const opener=document.querySelector('button#aBtn[title="Audio"],button[aria-controls="audioOptions"]');
        if(opener && !menuWait){menuWait=Date.now();opener.click();return;}
        if(menuWait && Date.now()-menuWait<1500)return;
      }
      if(requestedLabel && activeLabel!==requestedLabel)return;
      if(!oldSource || video.currentSrc!==oldSource)note(video.currentSrc);
      if (!requestedLabel && priorMaster && !candidates.some(c=>c.role==='master') &&
          Date.now()-audioChangedAt>=1800 && !rejected.has(priorMaster.url) &&
          !candidates.some(c=>c.url===video.currentSrc && c.url!==oldSource)) {
        candidates.push(priorMaster);
        priorMaster=null;
      }
      if (!candidates.length) continue;
      const direct = candidates.find(c => c.url === video.currentSrc && c.url !== oldSource);
      const media = [...candidates].reverse().find(c => c.role === 'master') || direct ||
        [...candidates].reverse().find(c => c.format === 'hls' && c.role !== 'audio' && !/(?:^|[\/_-])audio(?:[\/_-]|$)/i.test(c.url)) ||
        [...candidates].reverse().find(c => c.role !== 'audio');
      if (!media) continue;
      sent = true;
      emit({...media, audioLabels:menuLabels,activeAudio:activeLabel, type:'media', frame:location.href, duration:video.duration, position:video.currentTime, drm:false});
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
  if(diagnostics)setInterval(()=>emit({type:'diagnostic',host:location.hostname,candidates:candidates.length,labels:menuLabels,
    server:document.querySelector('.server-chip.active .server-name')?.textContent?.trim()?.slice(0,40),
    frames:Array.from(document.querySelectorAll('#mainPlayerIframe,#playerFrame')).map(f=>{try{return new URL(f.src).host}catch(_){return 'empty'}}),
    videos:Array.from(document.querySelectorAll('video')).map(v=>({ready:v.readyState,duration:Number.isFinite(v.duration)?v.duration:0,paused:v.paused,error:v.error?.code||0}))}),5000);
})();
''';
