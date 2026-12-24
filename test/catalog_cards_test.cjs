const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync('lib/maya_catalog_card_script.dart','utf8').split("r'''")[1].split("'''")[0];
function fixture({blocked=false,foreign=false}={}){
  let tick=0;
  const location={href:'https://7reels.cc/',origin:'https://7reels.cc'};
  const img={alt:'A public movie',src:'https://7reels.cc/poster.jpg'};
  const card={innerText:'',textContent:'2026',querySelector:()=>img,click(){location.href=foreign?'https://ads.example/movie/123':'https://7reels.cc/movie/123/watch';}};
  function element(tag){return {tag,children:[],append(child){this.children.push(child);},setAttribute(k,v){this[k]=v;},get outerHTML(){return '<'+tag+'>'+this.children.map(c=>c.outerHTML||'').join('')+'</'+tag+'>';}};}
  const context={URL,Set,Array,Date:{now:()=>tick},location,document:{title:'Movies',body:{innerText:''},querySelector:()=>blocked?{}:null,querySelectorAll:()=>[card],createElement:element},history:{back(){location.href='https://7reels.cc/';}}};
  context.window=context;
  return {context,run(){tick+=250;return vm.runInNewContext(source,context);}};
}
test('card ingestion uses actual clicked route and preserves poster',()=>{
  const f=fixture();let output='';for(let i=0;i<8&&!output;i++)output=f.run();
  const rows=f.context.__mayaPublicCards.output.children;
  assert.equal(rows.length,1);assert.match(rows[0].children.map(c=>c.textContent||'').join(''),/\b2026\b/);assert.equal(rows[0].children[2].textContent,'2026');assert.equal(rows[0].href,'https://7reels.cc/movie/123/watch');
  assert.equal(rows[0].children[0].src,'https://7reels.cc/poster.jpg');assert.equal(f.context.location.href,'https://7reels.cc/');
});
test('challenge pages do not click movie cards',()=>{const f=fixture({blocked:true});assert.equal(f.run(),'');assert.equal(f.context.__mayaPublicCards,undefined);});
test('outbound advertising navigation is never converted into a movie',()=>{const f=fixture({foreign:true});for(let i=0;i<8;i++)f.run();assert.equal(f.context.__mayaPublicCards.output.children.length,0);});

test('7Reels reads 40 linked cards without clicks and merges watch links',()=>{
 const element=()=>({children:[],append(c){this.children.push(c)},setAttribute(k,v){this[k]=v},getAttribute(k){return this[k]},get outerHTML(){return JSON.stringify(this.children.map(a=>a.href))}});
 const cards=Array.from({length:40},(_,i)=>({href:'/movie/'+(i+1),querySelector:()=>({...element(),alt:'Film '+i,src:'https://example.org/a.jpg'})}));
 cards.push({...cards[0],href:'/movie/1/watch'},{...cards[0],href:'https://other.example/movie/123'});
 const context={URL,location:new URL('https://7reels.cc/'),window:{},document:{title:'',querySelector:()=>null,querySelectorAll:()=>cards,createElement:element}};
 let output='';
 for(let i=0;i<9&&!output;i++)output=vm.runInNewContext(source,context);
 const rows=JSON.parse(output);
 assert.equal(rows.length,40);assert.equal(rows[39],'https://7reels.cc/movie/40');
});
