const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync('lib/maya_catalog_card_script.dart','utf8').split("r'''")[1].split("'''")[0];
function fixture({blocked=false,foreign=false,count=1,offset=0,next=false,sameNames=false,stalled=false,returnDelay=0}={}){
  let tick=0,ready=0;const nextClicks=[];
  const home='https://7reels.cc/movies?sort=recent&page=1';
  const location={href:home,origin:'https://7reels.cc',hostname:'7reels.cc',pathname:'/movies'};
  const cards=Array.from({length:count},(_,index)=>{
    const img={alt:sameNames?'Same name':count===1?'A public movie':'Movie '+index,src:'https://7reels.cc/poster'+index+'.jpg'};
    return {innerText:'',textContent:'2026',querySelector:()=>img,click(){if(!stalled)location.href=foreign?'https://ads.example/movie/123':'https://7reels.cc/movie/'+(123+index)+'/watch';}};
  });
  const nextButton={textContent:'Next',disabled:!next,getAttribute:()=>null,click(){nextClicks.push({at:tick,ready});location.href='https://7reels.cc/movies?sort=recent&page=9';}};
  function element(tag){return {tag,children:[],attrs:{},append(child){this.children.push(child);},setAttribute(k,v){this.attrs[k]=v;},get outerHTML(){return '<'+tag+' '+Object.entries(this.attrs).map(([k,v])=>k+'="'+v+'"').join(' ')+'>'+this.children.map(c=>c.outerHTML||c.textContent||'').join('')+'</'+tag+'>';}};}
  const context={URL,Set,Array,String,Date:{now:()=>tick},location,document:{title:'Movies',body:{innerText:''},querySelector:selector=>selector==='h1'?{textContent:tick<ready?'Watch view':'Movies'}:selector.startsWith('.cf-')&&blocked?{}:null,querySelectorAll:selector=>selector==='button'?[nextButton]:cards,createElement:element},history:{back(){location.href=home;ready=tick+returnDelay;}}};
  context.window=context;
  return {context,nextClicks,run(){tick+=250;return vm.runInNewContext(source.replace('const offset = 0;','const offset = '+offset+';'),context);},finish(){let out='';for(let i=0;i<100&&!out;i++)out=this.run();assert.ok(out,'The bounded read must finish.');return context.__mayaPublicCards.output;}};
}
test('card ingestion uses actual clicked route, year and poster',()=>{
  const f=fixture();const output=f.finish(),rows=output.children;
  assert.equal(output.attrs['data-maya-complete'],'1');assert.equal(rows.length,1);
  assert.match(rows[0].children.map(c=>c.textContent||'').join(''),/\b2026\b/);
  assert.equal(rows[0].href,'https://7reels.cc/movie/123/watch');assert.equal(rows[0].children[0].src,'https://7reels.cc/poster0.jpg');
});
test('challenge pages do not click movie cards',()=>{const f=fixture({blocked:true});assert.equal(f.run(),'');assert.equal(f.context.__mayaPublicCards,undefined);});
test('outbound advertising navigation is never converted into a movie',()=>{const f=fixture({foreign:true});const output=f.finish();assert.equal(output.children.length,0);assert.equal(output.attrs['data-maya-complete'],'0');});
test('all 49 cards remain reachable across batches before the actual page nine',()=>{
  const all=[];
  for(const offset of [0,12,24,36,48]){
    const output=fixture({count:49,offset,next:true}).finish();
    const movies=output.children.filter(a=>a.rel!=='next');all.push(...movies.map(a=>a.href));
    assert.equal(output.attrs['data-maya-offset'],String(offset));
    if(offset<48)assert.equal(output.attrs['data-maya-next-offset'],String(offset+12));
    else assert.equal(output.children.find(a=>a.rel==='next').href,'https://7reels.cc/movies?sort=recent&page=9');
  }
  assert.equal(all.length,49);assert.equal(new Set(all).size,49);
});
test('matching titles with different posters navigate to their own cards',()=>{
  const rows=fixture({count:2,sameNames:true}).finish().children;
  assert.deepEqual(rows.map(a=>a.href),['https://7reels.cc/movie/123/watch','https://7reels.cc/movie/124/watch']);
});
test('a card that does not navigate is retryable rather than silently skipped',()=>{
  const output=fixture({count:20,stalled:true}).finish();
  assert.equal(output.attrs['data-maya-complete'],'0');assert.equal(output.children.length,0);
});
test('a source without more cards or an enabled Next button terminates',()=>{
  const output=fixture({count:13,offset:12}).finish();assert.equal(output.attrs['data-maya-complete'],'1');
  assert.equal(output.attrs['data-maya-next-offset'],undefined);assert.equal(output.children.some(a=>a.rel==='next'),false);
});

test('the last card waits for the catalog heading before clicking source Next',()=>{
  const f=fixture({count:13,offset:12,next:true,returnDelay:1250});const output=f.finish();
  assert.equal(output.attrs['data-maya-complete'],'1');assert.equal(f.nextClicks.length,1);assert.ok(f.nextClicks[0].at>=f.nextClicks[0].ready);
});
