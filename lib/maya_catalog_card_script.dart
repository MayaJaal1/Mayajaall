/// Follow a bounded set of the site's public movie cards through their ordinary
/// click routes. Never read private React state, API keys or credential storage.
const mayaCatalogCardScript = r'''(()=>{
  const blocked=()=>document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]') || /just a moment|attention required.*cloudflare/i.test(document.title) || /sorry,? you have been blocked/i.test(document.body?.innerText||'');
  if(blocked())return '';
  if(location.hostname==='7reels.cc'&&!window.__mayaPublicCards){
    const state=window.__mayaSevenList ||= {links:new Map(),start:Date.now(),quiet:0};
    const before=state.links.size;
    for(const card of document.querySelectorAll('a[href]')){
      let u;try{u=new URL(card.href,location.href)}catch{continue}
      const match=u.pathname.match(/^\/(movie|tv)\/([1-9]\d*)(?:\/watch)?\/?$/);
      if(!match||u.origin!==location.origin||u.username||u.password)continue;
      const img=card.querySelector('img');
      const name=(img?.alt||card.getAttribute('aria-label')||card.getAttribute('title')||card.querySelector('h3,h2')?.textContent||'').trim();
      if(!name||/^(watch now|play|watch)$/i.test(name))continue;
      const key='/'+match[1]+'/'+match[2];
      const poster=img?.getAttribute('data-src')||img?.currentSrc||img?.src||'';
      const a=document.createElement('a');a.href=u.origin+key;if(/\banime\b/i.test(card.textContent||''))a.setAttribute('data-anime','1');a.setAttribute('aria-label',name);
      const image=document.createElement('img');image.alt=name;
      if(poster&&!poster.startsWith('data:'))image.src=poster;
      a.append(image);
      const year=document.createElement('span');year.textContent=' '+((card.textContent||'').match(/\b(?:19|20)\d{2}\b/)||[''])[0];a.append(year);
      if(!state.links.has(key)||image.getAttribute('src'))state.links.set(key,a);
    }
    if(state.links.size){
      state.quiet=before===state.links.size?state.quiet+1:0;
      const scroller=document.scrollingElement;
      if(scroller)scroller.scrollTop=scroller.scrollHeight;
      if(state.quiet<6&&Date.now()-state.start<12000)return '';
      const output=document.createElement('main');
      for(const a of state.links.values())output.append(a);
      navigation(output);
      return output.outerHTML;
    }
    if(Date.now()-state.start<1800)return '';
  }
  function navigation(output){
    if(location.hostname!=='7reels.cc')return;
    const current=Number(new URL(location.href).searchParams.get('page')||1);
    const next=Array.from(document.querySelectorAll('button,a[href]')).find(b=>{
      if(!b.getAttribute||b.disabled||b.getAttribute('aria-disabled')==='true')return false;
      if(b.href){
        const url=new URL(b.href,location.href);
        if(url.origin!==location.origin||url.pathname!==location.pathname)return false;
        if(Number(url.searchParams.get('page'))===current+1)return true;
      }
      return b.rel==='next'||/^next(?: page)?$/i.test((b.getAttribute('aria-label')||b.textContent).trim())||
        (b.closest('nav,.pagination,[aria-label*="pagination" i]')&&Number(b.textContent.trim())===current+1);
    });
    if(next){const a=document.createElement('a');a.setAttribute('rel','next');output.append(a);}
  }
  const root=window.__mayaPublicCards;
  if(root){
    if(location.hostname==='7reels.cc' && root.output.querySelector("a[href]") &&
        (Date.now()-root.created>15500 || root.returning && Date.now()-root.started>3500))root.done=true;
    if(root.done)return root.output.outerHTML;
    const here=location.href;
    if(root.waiting){
      if(here!==root.home){
        const url=new URL(here);
        if(url.origin===root.origin && /^\/(movie|tv)\/\d+(?:\/watch)?\/?$/.test(url.pathname)){
          const a=document.createElement('a');a.href=url.href;if(root.waiting.anime)a.setAttribute('data-anime','1');a.setAttribute('aria-label',root.waiting.name);
          const img=document.createElement('img');img.src=root.waiting.poster;img.alt=root.waiting.name;a.append(img);
          const heading=document.createElement('h3');heading.textContent=root.waiting.name+' ';a.append(heading);
          const year=document.createElement('span');year.textContent=root.waiting.year;a.append(year);root.output.append(a);
        }
        root.waiting=null;root.returning=true;history.back();return '';
      }
      if(Date.now()-root.started<1400)return '';
      root.waiting=null;
    }
    if(root.returning){
      if(here!==root.home && !(location.hostname==='7reels.cc' && location.pathname===new URL(root.home).pathname))return '';
      root.home=here;root.returning=false;
    }
    if(root.index>=root.cards.length || Date.now()-root.created>16000){root.done=true;return root.output.outerHTML;}
    const item=root.cards[root.index];
    const card=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).find(e=>e.querySelector('img')?.alt===item.name);
    if(!card && location.hostname==='7reels.cc' && Date.now()-root.started<1200)return '';
    root.index++;
    if(card){root.waiting=item;root.started=Date.now();card.click();}return '';
  }
  const cards=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).filter(e=>e.querySelector('img')?.alt);
  if(!cards.length){
    if(location.hostname==='7reels.cc')document.querySelector('main')?.scrollIntoView({block:'end'});
    return '';
  }
  const output=document.createElement('main');
  navigation(output);
  const unique=new Set();
  window.__mayaPublicCards={home:location.href,origin:location.origin,created:Date.now(),index:0,waiting:null,returning:false,done:false,output,
    cards:cards.map(e=>{const img=e.querySelector('img');return {anime:/\banime\b/i.test(e.textContent||''),name:img.alt,poster:img.currentSrc||img.src,year:((e.textContent||'').match(/\b(?:19|20)\d{2}\b/)||[''])[0]};}).filter(e=>{const key=e.name+'|'+e.poster;if(unique.has(key))return false;unique.add(key);return true;}).slice(0,location.hostname==='7reels.cc'?cards.length:12)};
  return '';
})()''';

