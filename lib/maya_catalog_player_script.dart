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
    if(location.hostname==='7reels.cc'){
      if(document.readyState==='loading')return JSON.stringify({ready:false});
      const buttons=Array.from(document.querySelectorAll('button'));
      const enabled=b=>!b.disabled&&b.getAttribute('aria-disabled')!=='true';
      const selected=b=>['aria-pressed','aria-selected'].some(k=>b.getAttribute(k)==='true')||
        b.getAttribute('data-state')==='active';
      const textOf=node=>node.childNodes?.length?
        Array.from(node.childNodes,textOf).join(' ').trim():(node.textContent||'').trim();
      const tv=location.pathname.startsWith('/tv/');
      if(tv){
        const root=document.documentElement;
        root.setAttribute('data-maya-episode-ready','0');
        const heading=Array.from(document.querySelectorAll('h2,h3,[role="heading"]'))
          .map(textOf).find(t=>/^season\s*\d+$/i.test(t));
        const current=Number(heading?.match(/\d+/)?.[0]||0);
        let seasonButton,episodeButton;
        for(const b of buttons){
          const label=textOf(b);
          const season=Number(label.match(/^season\s*(\d+)(?:\s+\d+\s*ep(?:isode)?s?)?$/i)?.[1]||0);
          if(season){
            b.setAttribute('data-maya-season-option',String(season));
            if(season===__MAYA_SEASON__&&enabled(b))seasonButton=b;
            continue;
          }
          if(current!==__MAYA_SEASON__)continue;
          const badge=Array.from(b.querySelectorAll('span')).map(textOf)
            .find(t=>/^e(?:p(?:isode)?)?\s*\d+$/i.test(t));
          const number=Number(badge?.match(/\d+/)?.[0]||0);
          if(!number||!enabled(b))continue;
          b.setAttribute('data-maya-season',String(current));
          b.setAttribute('data-maya-episode',String(number));
          if(number===__MAYA_EPISODE__)episodeButton=b;
        }
        if(current!==__MAYA_SEASON__){
          if(seasonButton&&!selected(seasonButton)&&window.__mayaSeasonButton!==seasonButton){
            window.__mayaSeasonButton=seasonButton;
            seasonButton.click();
          }
          return JSON.stringify({ready:false});
        }
        if(!episodeButton)return JSON.stringify({ready:false});
        const key='__MAYA_SEASON__:__MAYA_EPISODE__';
        if(window.__mayaEpisode!==key&&!selected(episodeButton)&&!/now\s*playing/i.test(textOf(episodeButton))){
          window.__mayaEpisode=key;
          episodeButton.click();
          return JSON.stringify({ready:false});
        }
        root.setAttribute('data-maya-episode-ready','1');
      }
      const wanted=Number.isInteger(__MAYA_SERVER__)?__MAYA_SERVER__:1;
      const names=__SEVEN_NAMES__;
      const name=(names[wanted]||'VidFast').toLowerCase();
      const button=buttons.find(b=>enabled(b)&&[textOf(b),b.getAttribute('aria-label')||'']
        .some(label=>label.trim().toLowerCase().startsWith(name)));
      if(button&&!selected(button)&&window.__mayaSourceServer!==wanted){
        window.__mayaSourceServer=wanted;
        button.click();
      }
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
    if(location.hostname==='cinegram.tv' && document.readyState==='loading') return JSON.stringify({ready:false});
    if(location.hostname==='cinegram.tv' && location.pathname.startsWith('/tv/')) {
      const episode=document.querySelector('.episode[data-season="__MAYA_SEASON__"][data-episode="__MAYA_EPISODE__"]');
      if(!episode && new URL(location.href).searchParams.has('episode')) return JSON.stringify({ready:false});
      if(episode && window.__mayaEpisode!=='__MAYA_SEASON__:__MAYA_EPISODE__') {
        window.__mayaEpisode='__MAYA_SEASON__:__MAYA_EPISODE__';window.__mayaSourcePlayRequested=true;episode.click();
      }
    }
    const wanted = __MAYA_SERVER__;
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
