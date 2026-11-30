const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const dart = fs.readFileSync('lib/maya_cinema_observer.dart', 'utf8');
const script = dart.match(/r'''([\s\S]*?)''';/)[1];
function source({duration=5400, currentSrc='https://media.example.com/movie.mp4', paused=false, ad=false}={}) {
  const listeners={}, messages=[];
  const video={duration,currentTime:2,currentSrc,paused,readyState:4,mediaKeys:null,closest:()=>ad?{}:null};
  const document={hidden:false, querySelectorAll:()=>[video],addEventListener:(event,handler)=>listeners[event]=handler};
  const context={document, location:{protocol:'https:',href:'https://player.example.com/embed/1'},
    URL, JSON, Number, setInterval:handler=>{context.tick=handler;},
    MayaCinemaMedia:{postMessage:message=>messages.push(JSON.parse(message))},
    fetch:async()=>({url:'https://media.example.com/master.m3u8',headers:{get:()=> 'application/vnd.apple.mpegurl'}})};
  context.window=context;
  vm.runInNewContext(script,context);
  return {context,video,messages,listeners};
}
(async()=>{
  let s=source();s.context.tick();s.context.tick();
  assert.equal(s.messages.length,1);assert.equal(s.messages[0].url,'https://media.example.com/movie.mp4');
  s=source({duration:30});s.context.tick();assert.equal(s.messages.length,0);
  s=source({paused:true});s.context.tick();assert.equal(s.messages.length,0);
  s=source({ad:true});s.context.tick();assert.equal(s.messages.length,0);
  s=source({currentSrc:'blob:https://player.example.com/123'});
  await s.context.fetch('/manifest');s.context.tick();
  assert.equal(s.messages[0].format,'hls');assert.equal(s.messages[0].url,'https://media.example.com/master.m3u8');
  s=source();s.listeners.encrypted();s.context.tick();
  assert.deepEqual(s.messages.map(m=>m.type),['protected']);
  s=source();s.video.mediaKeys={};s.context.tick();
  assert.equal(s.messages[0].type,'protected');
  s=source();s.context.document.hidden=true;s.context.tick();assert.equal(s.messages.length,0);
  s=source({currentSrc:'https://media.example.com/ads/preroll.mp4'});s.context.tick();assert.equal(s.messages.length,0);
  process.stdout.write('Cinema observer: 9 playback, ad and protected-source checks passed.\n');
})().catch(error=>{process.stderr.write(String(error.stack)+'\n');process.exitCode=1;});
