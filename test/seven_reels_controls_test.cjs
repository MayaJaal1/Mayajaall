const vm=require('node:vm'), assert=require('node:assert/strict');
const source=require('node:fs').readFileSync('lib/maya_catalog_player_script.dart','utf8').split("const _playerScript = r'''")[1].split("'''")[0];
const script=source.replaceAll('__MAYA_ORIGIN__','"https://7reels.cc"').replaceAll('__MAYA_SERVER__','1').replaceAll('__SEVEN_NAMES__','["VidEasy","VidFast"]').replaceAll('__MAYA_SEASON__','2').replaceAll('__MAYA_EPISODE__','3');
const clicks=[];
function node(textContent,attrs={},kids=[],spans=[]){
 return {textContent,childNodes:kids,getAttribute:k=>attrs[k]??null,setAttribute:(k,v)=>attrs[k]=v,
 hasAttribute:k=>k in attrs,querySelector:()=>null,querySelectorAll:s=>s==='span'?spans:[],click:()=>clicks.push(textContent)};
}
const season=node('Season 226ep',{},[node('Season 2'),node('26 ep')]);
const episode=node('E3',{},[],[node('E3')]);
const server=node('VidFast'),root=node('');
let buttons=[season,server],heading=node('Season 1');
const document={readyState:'complete',documentElement:root,getElementById:()=>null,querySelector:()=>null,
 querySelectorAll:s=>s==='button'?buttons:s.startsWith('h2')?[heading]:[]};
const ctx={window:{},document,location:{hostname:"7reels.cc",origin:'https://7reels.cc',pathname:'/tv/123/watch'}};
const tick=()=>vm.runInNewContext(script,ctx);
tick();tick();assert.deepEqual(clicks,['Season 226ep']);
heading=node('Season 2');buttons.push(episode);
tick();assert.deepEqual(clicks,['Season 226ep','E3']);
tick();tick();assert.deepEqual(clicks,['Season 226ep','E3','VidFast']);
assert.equal(root.getAttribute('data-maya-episode-ready'),'1');
ctx.location.pathname='/movie/123/watch';ctx.window={};clicks.length=0;
document.readyState='loading';tick();assert.deepEqual(clicks,[]);
document.readyState='complete';buttons=[node('VidFast',{'aria-pressed':'true'})];tick();assert.deepEqual(clicks,[]);
buttons=[node('Choose',{'aria-label':'VidFast'})];tick();tick();assert.deepEqual(clicks,['Choose']);
console.log('PASS');
