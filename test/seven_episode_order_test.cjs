const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const code=fs.readFileSync('lib/maya_catalog_player_script.dart','utf8').split("const _playerScript = r'''")[1].split("    if(location.hostname==='nightflix.st'")[0]
 .replaceAll('__MAYA_ORIGIN__',"'https://7reels.cc'").replaceAll('__MAYA_SERVER__','1')
 .replaceAll('__MAYA_SEASON__','2').replaceAll('__MAYA_EPISODE__','4')
 .replace('__SEVEN_NAMES__',"['VidEasy','VidFast']")+'}})()';
test('7Reels waits for requested episode before selecting a server',()=>{
 const clicks=[];
 const button=(textContent,ep)=>({textContent,click(){clicks.push(textContent)},getAttribute:()=>null,
   setAttribute(){},querySelector:()=>!!ep,querySelectorAll:()=>ep?[{textContent:'E '+ep}]:[]});
 const buttons=[button('VidFast'),button('Other',3)];
 const ctx={location:new URL('https://7reels.cc/tv/222/watch?s=2&e=4'),window:{},document:{
  getElementById:()=>null,documentElement:{setAttribute(){}},
  querySelectorAll:q=>q==='h2'?[{textContent:'Season 2'}]:buttons}};
 const tick=()=>vm.runInNewContext(code,ctx);
 tick();assert.deepEqual(clicks,[]);
 buttons.push(button('Target',4));tick();assert.deepEqual(clicks,['Target']);
 tick();tick();assert.deepEqual(clicks,['Target','VidFast']);
});
