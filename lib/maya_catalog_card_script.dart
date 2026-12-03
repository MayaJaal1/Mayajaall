/// Public card navigation stays bounded per request, with an explicit cursor
/// for the rest of the cards and the site's real Next route.
String mayaCatalogCardsAt(int offset) {
  if(offset<0)throw ArgumentError.value(offset,'offset');
  return mayaCatalogCardScript.replaceFirst('const offset = 0;', 'const offset = $offset;');
}

const mayaCatalogCardScript = r'''(()=>{
  const offset = 0;
  const blocked=()=>document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]') || /just a moment|attention required.*cloudflare/i.test(document.title) || /sorry,? you have been blocked/i.test(document.body?.innerText||'');
  if(blocked())return '';
  const root=window.__mayaPublicCards;
  const finish=(r,complete=true)=>{r.done=true;r.output.setAttribute('data-maya-complete',complete?'1':'0');return r.output.outerHTML;};
  if(root){
    if(root.done)return root.output.outerHTML;
    const here=location.href;
    if(root.findingNext){
      if(here!==root.home){
        const next=new URL(here);
        if(next.origin===root.origin&&next.pathname===root.path){const a=document.createElement('a');a.rel='next';a.href=next.href;a.textContent='Next';root.output.append(a);return finish(root);}
        return finish(root,false);
      }
      return Date.now()-root.started>2500?finish(root,false):'';
    }
    if(root.waiting){
      if(here!==root.home){
        const url=new URL(here);
        if(url.origin!==root.origin || !/^\/(movie|tv)\/\d+(?:\/watch)?\/?$/.test(url.pathname))return finish(root,false);
        const a=document.createElement('a');a.href=url.href;a.setAttribute('aria-label',root.waiting.name);
        const img=document.createElement('img');img.src=root.waiting.poster;img.alt=root.waiting.name;a.append(img);
        const heading=document.createElement('h3');heading.textContent=root.waiting.name+' ';a.append(heading);
        const year=document.createElement('span');year.textContent=root.waiting.year;a.append(year);root.output.append(a);
        root.index++;root.waiting=null;root.returning=true;history.back();return '';
      }
      return Date.now()-root.started<1800?'':finish(root,false);
    }
    if(root.returning){
      if(here!==root.home)return '';
      if(root.strictHeading && (document.querySelector('h1')?.textContent||'').trim()!==root.heading)return '';
      root.returning=false;
    }
    if(root.index>=root.cards.length || Date.now()-root.created>14000){
      const cursor=offset+root.index;
      if(cursor<root.total){if(!root.index)return finish(root,false);root.output.setAttribute('data-maya-next-offset',String(cursor));return finish(root);}
      const anchor=document.querySelector('a[rel="next"][href]');
      if(anchor){const a=document.createElement('a');a.rel='next';a.href=anchor.href;a.textContent='Next';root.output.append(a);return finish(root);}
      const next=Array.from(document.querySelectorAll('button')).find(b=>(b.textContent||'').trim()==='Next');
      if(next&&!next.disabled&&next.getAttribute('aria-disabled')!=='true'){root.findingNext=true;root.started=Date.now();next.click();return '';}
      if(!root.endProbe){root.endProbe=Date.now();return '';}
      if(Date.now()-root.endProbe<750)return '';
      return finish(root);
    }
    const item=root.cards[root.index];
    const card=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).find(e=>{const img=e.querySelector('img');return img?.alt===item.name&&(img.currentSrc||img.src)===item.poster;});
    if(card){root.waiting=item;root.started=Date.now();card.click();}return '';
  }
  const cards=Array.from(document.querySelectorAll('[data-movie-card="true"],.media-card')).filter(e=>e.querySelector('img')?.alt);
  if(!cards.length){
    if(/no (?:results|movies|shows)(?: found)?|nothing found/i.test(document.body?.innerText||''))return '<main data-maya-catalog="1" data-maya-offset="'+offset+'" data-maya-total-cards="0" data-maya-complete="1">No results</main>';
    return '';
  }
  const output=document.createElement('main');output.setAttribute('data-maya-catalog','1');output.setAttribute('data-maya-offset',String(offset));
  const unique=new Set();
  const all=cards.map(e=>{const img=e.querySelector('img');return {name:img.alt,poster:img.currentSrc||img.src,year:((e.textContent||'').match(/\b(?:19|20)\d{2}\b/)||[''])[0]};}).filter(e=>{const key=e.name+'|'+e.poster;if(unique.has(key))return false;unique.add(key);return true;});
  output.setAttribute('data-maya-total-cards',String(all.length));
  window.__mayaPublicCards={heading:(document.querySelector('h1')?.textContent||'').trim(),strictHeading:location.hostname==='7reels.cc'&&['/movies','/series','/search'].includes(location.pathname),home:location.href,path:location.pathname,origin:location.origin,created:Date.now(),index:0,waiting:null,returning:false,findingNext:false,done:false,output,total:all.length,cards:all.slice(offset,offset+12)};
  return '';
})()''';
