/// Follow a bounded set of the site's public movie cards through their ordinary
/// click routes. Never read private React state, API keys or credential storage.
const mayaCatalogCardScript = r'''(()=>{
  const blocked=()=>document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]') || /just a moment|attention required.*cloudflare/i.test(document.title) || /sorry,? you have been blocked/i.test(document.body?.innerText||'');
  if(blocked())return '';
  const root=window.__mayaPublicCards;
  if(root){
    if(root.done)return root.output.outerHTML;
    const here=location.href;
    if(root.waiting){
      if(here!==root.home){
        const url=new URL(here);
        if(url.origin===root.origin && /^\/(movie|tv)\/\d+(?:\/watch)?\/?$/.test(url.pathname)){
          const a=document.createElement('a');a.href=url.href;a.setAttribute('aria-label',root.waiting.name);
          const img=document.createElement('img');img.src=root.waiting.poster;img.alt=root.waiting.name;a.append(img);
          const heading=document.createElement('h3');heading.textContent=root.waiting.name+' ';a.append(heading);
          const year=document.createElement('span');year.textContent=root.waiting.year;a.append(year);root.output.append(a);
        }
        root.waiting=null;root.returning=true;history.back();return '';
      }
      if(Date.now()-root.started<1400)return '';
      root.waiting=null;
    }
    if(root.returning){if(here!==root.home)return '';root.returning=false;}
    if(root.index>=root.cards.length || Date.now()-root.created>14000){root.done=true;return root.output.outerHTML;}
    const item=root.cards[root.index++];
    const card=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).find(e=>e.querySelector('img')?.alt===item.name);
    if(card){root.waiting=item;root.started=Date.now();card.click();}return '';
  }
  const cards=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).filter(e=>e.querySelector('img')?.alt);
  if(!cards.length)return '';
  const output=document.createElement('main');
  const unique=new Set();
  window.__mayaPublicCards={home:location.href,origin:location.origin,created:Date.now(),index:0,waiting:null,returning:false,done:false,output,
    cards:cards.map(e=>{const img=e.querySelector('img');return {name:img.alt,poster:img.currentSrc||img.src,year:((e.textContent||'').match(/\b(?:19|20)\d{2}\b/)||[''])[0]};}).filter(e=>{const key=e.name+'|'+e.poster;if(unique.has(key))return false;unique.add(key);return true;}).slice(0,12)};
  return '';
})()''';
