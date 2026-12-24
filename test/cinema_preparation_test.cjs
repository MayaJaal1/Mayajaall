const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const dart = fs.readFileSync('lib/maya_catalog_player_script.dart', 'utf8');
const extract = name => dart.split('const ' + name + " = r'''")[1].split("'''")[0];
const player = extract('_playerScript').replaceAll('__MAYA_ORIGIN__', JSON.stringify('https://m1.multimovies.living'))
  .replaceAll('__MAYA_SEASON__', '1').replaceAll('__MAYA_EPISODE__', '1').replaceAll('__MAYA_SERVER__', '3');
const bootstrap = extract('_bootstrapScript').replaceAll('__MAYA_ORIGIN__', JSON.stringify('https://m1.multimovies.living'))
  .replace('__MAYA_PREPARE__', player);

function fixture({embedded = false, foreign = false} = {}) {
  let ready = false, visible = false, plays = 0, switched = 0, cleared = false;
  let tick;
  const events = new Map(), styles = new Map();
  const stage = {};
  const chip = {dataset:{serverIndex:'3'}, classList:{contains:()=>switched>0},
    click(){switched++;}, querySelector:()=>({textContent:'Vidrift'})};
  const context = {
    location:{origin:foreign?'https://other.example':'https://m1.multimovies.living'},
    document:{
      getElementById:id=>id==='cinejoyPlayerArea'?(ready?stage:null):styles.get(id),
      querySelector:()=>ready?({click(){plays++;visible=true;}}):null,
      querySelectorAll:()=>ready?[chip]:[],
      createElement:()=>({}), head:{appendChild(style){styles.set(style.id,style);}},
      addEventListener:(name,callback)=>events.set(name,callback),
    },
    getComputedStyle:()=>({display:visible?'block':'none'}),
    setInterval:callback=>{tick=callback;return 1;}, clearInterval:()=>{cleared=true;},
  };
  context.window=context;context.top=embedded?{}:context;
  vm.runInNewContext(bootstrap,context);
  return {ready(){ready=true;events.get('DOMContentLoaded')?.();}, tick:()=>tick?.(),
    counts:()=>({plays,switched,cleared}), hasTimer:()=>typeof tick==='function'};
}

test('slow iframe loads do not prevent DOM-ready playback controls and preparation is bounded', () => {
  const f=fixture();
  assert.equal(f.hasTimer(),true);
  assert.equal(f.counts().plays,0);
  f.ready();
  assert.equal(f.counts().plays,1);
  assert.equal(f.counts().switched,1);
  for(let i=0;i<50;i++)f.tick();
  assert.deepEqual(f.counts(),{plays:1,switched:1,cleared:true});
});

test('source preparation never runs normal controls inside an unrelated or embedded frame', () => {
  for(const options of [{embedded:true},{foreign:true}]) {
    const f=fixture(options);f.ready();f.tick();
    assert.equal(f.hasTimer(),false);assert.equal(f.counts().plays,0);
  }
});

test('GhostFlix selects the requested server once and leaves disabled choices alone',()=>{
 const script=player.replaceAll('m1.multimovies.living','ghostflix.st');
 const clicks=[];
 const buttons=['A','B','C','D'].map(textContent=>({textContent,closest:()=>null,getAttribute:()=>null,classList:{contains:()=>false},click:()=>clicks.push(textContent)}));
 const ctx={window:{},location:{origin:'https://ghostflix.st',hostname:'ghostflix.st'},document:{getElementById:()=>null,querySelector:()=>null,querySelectorAll:q=>q.includes('[data-server]')?buttons:[]}};
 buttons[3].disabled=true;
 vm.runInNewContext(script,ctx);
 assert.deepEqual(clicks,[]);
 buttons[3].disabled=false;
 vm.runInNewContext(script,ctx);
 vm.runInNewContext(script,ctx);
 assert.deepEqual(clicks,['D']);
});
