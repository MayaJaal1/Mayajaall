import 'dart:convert';
import 'maya_catalog_data.dart' show MayaCatalogProviders;

/// Adapt the source's normal playback controls to the app's full-screen surface.
/// The source page stays loaded, preserving its normal iframe origin and session.
String mayaCinemaPlayerScript(Uri source, int? serverIndex) => _playerScript
    .replaceFirst('__SEVEN_NAMES__', jsonEncode(MayaCatalogProviders.sevenServers))
    .replaceAll('__MAYA_ORIGIN__', jsonEncode(source.origin))
    .replaceAll('__MAYA_SEASON__', (int.tryParse(source.queryParameters['season']??source.queryParameters['s']??'')??1).toString())
    .replaceAll('__MAYA_EPISODE__', (int.tryParse(source.queryParameters['episode']??source.queryParameters['e']??'')??1).toString())
    .replaceAll('__MAYA_SERVER__', serverIndex?.toString() ?? 'null');

/// Begin normal source controls when its DOM is ready. Slow third-party frames
/// must not delay preparation until Android's full-page load callback fires.
String mayaCinemaBootstrapScript(Uri source, int? serverIndex) => _bootstrapScript
    .replaceAll('__MAYA_ORIGIN__', jsonEncode(source.origin))
    .replaceFirst('__MAYA_PREPARE__', mayaCinemaPlayerScript(source, serverIndex));

const _bootstrapScript = r'''
(() => {
  if (window.top !== window || location.origin !== __MAYA_ORIGIN__ || window.__mayaCinemaPreparing) return;
  window.__mayaCinemaPreparing = true;
  let remaining = 45;
  const tick = () => {
    if (remaining-- <= 0) { clearInterval(timer); return; }
    __MAYA_PREPARE__
  };
  const timer = setInterval(tick, 400);
  document.addEventListener('DOMContentLoaded', tick, {once:true});
  tick();
})();
''';

const _playerScript = r'''
(() => {
  if (location.origin !== __MAYA_ORIGIN__) return JSON.stringify({ready:false});
  const stage = document.getElementById('cinejoyPlayerArea');
  if (!stage) {
    if(location.hostname==='7reels.cc' && location.pathname.startsWith('/tv/')){
      const buttons=Array.from(document.querySelectorAll('button'));
      const heading=Array.from(document.querySelectorAll('h2')).find(e=>/^Season\s+\d+$/i.test((e.textContent||'').trim()));
      const current=Number((heading?.textContent||'').match(/Season\s+(\d+)/i)?.[1]||0);
      let targetReady=false;
      const label=node=>node.childNodes?.length?Array.from(node.childNodes).map(label).join(' '):(node.textContent||'');
      for(const button of buttons){
        if(button.disabled||button.getAttribute('aria-disabled')==='true')continue;
        const season=Number(label(button).trim().match(/^SEASON\s*(\d+)\s*\d+\s*ep$/i)?.[1]||0);
        if(season>0){button.setAttribute('data-maya-season-option',String(season));if(season===__MAYA_SEASON__&&current!==season&&window.__mayaSeasonRequest!==season){window.__mayaSeasonRequest=season;button.click();}}
        const image=button.querySelector('img[alt]');
        const badge=Array.from(button.querySelectorAll('span')).find(e=>/^E\s*\d+$/.test((e.textContent||'').trim()));
        const number=Number((badge?.textContent||'').match(/E\s*(\d+)/)?.[1]||0);
        if(image&&number>0&&current===__MAYA_SEASON__){button.setAttribute('data-maya-season',String(current));button.setAttribute('data-maya-episode',String(number));if(number===__MAYA_EPISODE__)targetReady=true;
          if(number===__MAYA_EPISODE__&&!/NOW PLAYING/i.test(button.textContent||'')&&window.__mayaEpisode!=='__MAYA_SEASON__:__MAYA_EPISODE__'){window.__mayaEpisode='__MAYA_SEASON__:__MAYA_EPISODE__';button.click();return JSON.stringify({ready:false});}}
      }
      document.documentElement.setAttribute('data-maya-episode-ready',targetReady?'1':'0');
      if(!targetReady)return JSON.stringify({ready:false});
    }
    if(location.hostname==='7reels.cc'){
      const wanted=Number.isInteger(__MAYA_SERVER__)?__MAYA_SERVER__:1;
      const names=__SEVEN_NAMES__;
      const buttons=Array.from(document.querySelectorAll('button'));
      const labels=b=>[b.textContent,b.getAttribute('aria-label'),b.getAttribute('title')];
      const known=b=>labels(b).some(v=>names.some(n=>(v||'').trim().replace(/^server status: *online */i,'').toLowerCase().startsWith(n.toLowerCase())));
      if(!window.__mayaExpanded && buttons.filter(known).length>=3){
        const more=buttons.find(b=>!b.disabled && /^\+\d+$/.test((b.textContent||'').trim()) &&
          Array.from(b.parentElement?.querySelectorAll('button')||[]).filter(known).length>=3);
        if(more){window.__mayaExpanded=true;more.click();return JSON.stringify({ready:false});}
      }
      const button=buttons.find(b=>!b.disabled && b.getAttribute('aria-disabled')!=='true' &&
        !/\b(down|offline|unreachable)\b/i.test([...labels(b),...Array.from(b.querySelectorAll('img[alt]'),e=>e.alt)].join(' ')) &&
        labels(b).some(label=>(label||'').trim().replace(/^server status: *online */i,'').toLowerCase().startsWith((names[wanted]||'VidFast').toLowerCase())));
      if(button&&window.__mayaSourceServer!==wanted){window.__mayaSourceServer=wanted;button.click();}
    }
    if(location.hostname==='nightflix.st' && location.pathname.startsWith('/watch/tv/')) {
      const panel=document.querySelector('div.glass.flex-col');
      if(panel) {
        const toggle=Array.from(panel.querySelectorAll('button')).find(b=>/Episodes available/i.test(b.textContent||''));
        let menu=panel.querySelector('div.absolute.top-full');
        if(toggle && !menu) {toggle.click();menu=panel.querySelector('div.absolute.top-full');}
        // Keep adjacent text nodes separated: season 1 + episode count 1 is not season 11.
        const labelText=(node)=>!node?'':node.childNodes?.length
          ?Array.from(node.childNodes).map(labelText).join(' '):(node.textContent||'');
        const current=Number(labelText(toggle?.querySelector('p')).match(/Season\s+(\d+)/i)?.[1]||
          (panel.textContent||'').match(/\bS(\d+)\s*E\d+\b/)?.[1]||0);
        for(const button of Array.from(menu?.querySelectorAll('button')||[])) {
          const label=labelText(button.querySelector('p'));
          const season=Number(label.match(/Season\s+(\d+)/i)?.[1]||(/Limited Series/i.test(label)?1:0));
          if(season>0)button.setAttribute('data-maya-season-option',String(season));
          if(season===__MAYA_SEASON__ && current!==season)button.click();
        }
        const episodes=Array.from(panel.querySelectorAll('div.group.cursor-pointer')).filter(e=>e.querySelector('h4'));
        let chosen=false;
        for(const card of episodes) {
          const badge=Array.from(card.querySelectorAll('span')).find(s=>/^E\d+$/.test((s.textContent||'').trim()));
          const number=Number((badge?.textContent||'').replace(/^E/,''));
          if(number>0 && current>0) {card.setAttribute('data-maya-season',String(current));card.setAttribute('data-maya-episode',String(number));}
          if(current===__MAYA_SEASON__ && number===__MAYA_EPISODE__) {
            chosen=true;if(!/NOW PLAYING/.test(card.textContent||''))card.click();
          }
        }
        document.documentElement.setAttribute('data-maya-episode-ready',chosen && panel.querySelector('[data-maya-season-option]')?'1':'0');
      }
    }
    if (location.hostname === 'cinegram.tv') {
      const wait = JSON.stringify({ready:false});
      if (document.readyState === 'loading') return wait;
      const now = Date.now();
      const state = window.__mayaCinegram || (window.__mayaCinegram = {
        selections:0, plays:0, last:0
      });
      const active = () => !!document.querySelector(
        'video[src]:not([src=""]):not([id*="trailer" i]),video:not([id*="trailer" i]) source[src], :is(#playerFrame,iframe[id*="player" i],.video-container iframe,.player iframe,iframe[allowfullscreen])[src]:not([src=""]):not([src="about:blank"]):not([id*="trailer" i]):not([src*="trailer" i]):not([src*="youtube" i])');
      const usable = el => el && !el.disabled && el.getAttribute('aria-disabled') !== 'true';
      let episode;
      if (location.pathname.startsWith('/tv/')) {
        episode = Array.from(document.querySelectorAll('.episode[data-season][data-episode]'))
          .find(el => Number(el.dataset.season) === __MAYA_SEASON__ &&
                      Number(el.dataset.episode) === __MAYA_EPISODE__ && usable(el));
        if (!episode && !state.selections && new URL(location.href).searchParams.has('episode')) return wait;
        if (episode && !state.selections) {
          state.selections++;
          state.last = now;
          episode.click();
          return wait;
        }
      }
      if (active() || document.querySelector('video:not([id*="trailer" i])')?.paused === false) return JSON.stringify({ready:true});
      // Selection can populate the player without pressing its Play button.
      if (now - state.last < (state.plays ? 4000 : 1200)) return wait;
      const button = Array.from(document.querySelectorAll(
        '.video-play-button,button[aria-label="Play"],button[title="Play Movie"],button[data-action="play"]'))
        .find(el => usable(el) && !el.closest('[id*="trailer" i],.trailer'));
      if (button && state.plays < 2) {
        state.plays++;
        state.last = now;
        button.click();
      } else if (!button && episode && state.selections < 2 && now - state.last >= 4000) {
        state.selections++;
        state.last = now;
        episode.click();
      }
      return JSON.stringify({ready:active()});
    }
    const wanted = __MAYA_SERVER__;
    if (location.hostname === 'ghostflix.st' && Number.isInteger(wanted)) {
      const button = document.querySelectorAll('main button[data-server],main button[data-server-id],main button[data-server-index],.server-list button,.server-selector button')[wanted];
      if (button && !button.disabled && button.getAttribute('aria-disabled') !== 'true' &&
          !button.closest('.trailer,[id*="trailer" i]') &&
          !/trailer|download|advertisement|adult|xxx|18\+/i.test(button.textContent || '') &&
          window.__mayaSourceServer !== wanted) {
        window.__mayaSourceServer = wanted;
        if (button.getAttribute('aria-pressed') !== 'true' && !button.classList.contains('active')) button.click();
      }
    }
    if (location.hostname === 'nightflix.st' && Number.isInteger(wanted)) {
      const names = ['Vidcore AdFree','Vidsu AdFree','Vidme AdFree','Vidru AdFree'];
      const button = Array.from(document.querySelectorAll('button')).find(e =>
        (e.textContent || '').trim() === names[wanted]);
      if (button && window.__mayaSourceServer !== wanted) {
        window.__mayaSourceServer = wanted;
        button.click();
      }
    }
    if (!window.__mayaSourcePlayRequested) {
      const button = document.querySelector('.video-play-button,button[aria-label="Play"],button[title="Play Movie"]') ||
        (location.hostname === 'ghostflix.st' && (document.querySelector('button[data-action="play"]') ||
          Array.from(document.querySelectorAll('main button')).find(el =>
            /^(play|play movie|watch now)$/i.test((el.textContent || '').trim()))));
      if (button) { window.__mayaSourcePlayRequested = true; button.click(); }
    }
    return JSON.stringify({ready:document.querySelectorAll('video,iframe[src]').length > 0});
  }
  const play = document.querySelector('.cinejoy-btn-play');
  const frame = document.getElementById('mainPlayerIframe');
  const waiting = frame && (!frame.getAttribute('src') || frame.getAttribute('src') === 'about:blank');
  if (document.readyState === 'loading') return JSON.stringify({ready:false});
  if (play && (getComputedStyle(stage).display === 'none' || waiting) &&
      (!window.__mayaLastPlay || Date.now()-window.__mayaLastPlay > 2500)) {
    window.__mayaLastPlay=Date.now();
    play.click();
  }
  const chips = Array.from(document.querySelectorAll('#playerServerGrid .server-chip[data-server-index]'));
  const wanted = __MAYA_SERVER__;
  const preferred = chips.find(e => Number(e.dataset.serverIndex) === wanted) || chips[0];
  if (preferred && !preferred.classList.contains('active')) preferred.click();
  let style = document.getElementById('maya-cinema-style');
  if (!style) {
    style = document.createElement('style');
    style.id = 'maya-cinema-style';
    style.textContent =
      'html,body{margin:0!important;padding:0!important;background:#000!important;overflow:hidden!important;}' +
      'body *{visibility:hidden!important;}' +
      '#cinejoyPlayerArea,#cinejoyPlayerArea *{visibility:visible!important;}' +
      '#cinejoyPlayerArea{display:block!important;position:fixed!important;inset:0!important;z-index:2147483000!important;width:100vw!important;height:100vh!important;margin:0!important;padding:0!important;background:#000!important;}' +
      '#playerStage{position:absolute!important;inset:0!important;width:100%!important;height:100%!important;min-height:0!important;border:0!important;border-radius:0!important;aspect-ratio:auto!important;}' +
      '#mainPlayerIframe,#nativePlayerVideo{position:absolute!important;inset:0!important;width:100%!important;height:100%!important;max-height:none!important;border:0!important;border-radius:0!important;}' +
      '#mainPlayerIframe[hidden],#nativePlayerVideo[hidden]{display:none!important;}' +
      '.server-switcher-box,.playback-ep-nav,.playing-episode-info{display:none!important;}' +
      '#playerFeedback{position:absolute;bottom:20px;left:16px;right:16px;color:white;background:#111;}';
    document.head.appendChild(style);
  }
  return JSON.stringify({
    ready:true,
    selected:preferred ? Number(preferred.dataset.serverIndex) : null,
    servers:chips.map(e => ({
      index:Number(e.dataset.serverIndex),
      name:(e.querySelector('.server-name')?.textContent || '').trim()
    }))
  });
})();
''';
