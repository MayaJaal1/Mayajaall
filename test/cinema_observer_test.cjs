const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../lib/maya_cinema_observer.dart'), 'utf8').split("r'''")[1].split("'''")[0];

function frame(overrides = {}, response = {}, preferredAudio = '', requestedLabel = '') {
  const events = new Map(), messages = [];
  const video = {currentSrc: 'https://media.example.com/master.m3u8', duration: 5400,
    currentTime: 0, paused: true, readyState: 1, mediaKeys: null,
    closest: () => null, ...overrides};
  const context = {
    URL, JSON, Set, Number, String,
    location: {protocol: 'https:', href: 'https://player.example.com/embed/42'},
    document: {hidden: false, querySelector: () => null, querySelectorAll: () => [video],
      addEventListener: (name, callback) => events.set(name, callback)},
    MayaCinemaMedia: {postMessage: raw => messages.push(JSON.parse(raw))},
    fetch: async url => ({ok: true, url, headers: {get: () => 'application/vnd.apple.mpegurl'}, ...response}),
    setInterval: callback => { events.set('interval', callback); },
  };
  context.window = context;
  vm.runInNewContext(source.replace("const preferredAudio = '';",'const preferredAudio = '+JSON.stringify(preferredAudio)+';').replace("const requestedLabel = '';",'const requestedLabel = '+JSON.stringify(requestedLabel)+';'), context);
  return {context, video, messages, tick: () => events.get('loadedmetadata')(), events};
}

test('metadata at position zero prepares paused media without a second source Play tap', () => {
  const f = frame();
  f.tick();
  assert.equal(f.messages.length, 1);
  assert.equal(f.messages[0].type, 'media');
  assert.equal(f.messages[0].position, 0);
  assert.equal(f.messages[0].format, 'hls');
  assert.equal(f.video.muted, true);
  f.events.get('interval')();
  assert.equal(f.messages.length, 1);
});

test('short ads and known ad containers are excluded', () => {
  for (const overrides of [{duration: 30}, {closest: () => ({})},
    {currentSrc: 'https://media.example.com/ads/preroll.m3u8'}]) {
    const f = frame(overrides);
    f.tick();
    assert.equal(f.messages.length, 0);
  }
});

test('direct MP4, WebM and MKV sources retain their native format', () => {
  for (const format of ['mp4', 'webm', 'mkv']) {
    const f = frame({currentSrc: 'https://media.example.com/video.' + format});
    f.tick();
    assert.equal(f.messages[0].format, format);
    assert.equal(f.messages[0].url, f.video.currentSrc);
  }
});

test('DRM and encrypted events are reported without a media handoff', () => {
  const f = frame({mediaKeys: {}});
  f.tick();
  assert.equal(f.messages[0].type, 'protected');
  assert.equal(f.messages.some(m => m.type === 'media'), false);
  const other = frame();
  other.events.get('encrypted')();
  other.tick();
  assert.equal(other.messages[0].type, 'protected');
  assert.equal(other.messages.length, 1);
});

test('a rejected playlist can be replaced by the next observed candidate in its own frame', async () => {
  const f = frame({currentSrc: 'blob:https://player.example.com/video'});
  await f.context.fetch('https://media.example.com/first');
  await f.context.fetch('https://media.example.com/second');
  f.tick();
  assert.equal(f.messages[0].url, 'https://media.example.com/second');
  f.context.MayaCinemaMedia.onmessage({data: f.messages[0].url});
  assert.equal(f.messages[1].url, 'https://media.example.com/first');
  f.context.MayaCinemaMedia.onmessage({data: f.messages[1].url});
  f.tick();
  assert.equal(f.messages.length, 2);
});

test('failed HTTP fetches do not create media candidates', async () => {
  const f = frame({currentSrc: 'blob:https://player.example.com/video'}, {ok: false});
  await f.context.fetch('https://media.example.com/master.m3u8');
  f.tick();
  assert.equal(f.messages.length, 0);
});

test('redirects retain the observed request URL if the final URL cannot be matched natively', async () => {
  const f = frame({currentSrc: 'blob:https://player.example.com/video'},
    {url: 'https://cdn.example.com/final'});
  await f.context.fetch('https://media.example.com/original');
  f.tick();
  assert.equal(f.messages[0].url, 'https://cdn.example.com/final');
  f.context.MayaCinemaMedia.onmessage({data: f.messages[0].url});
  assert.equal(f.messages[1].url, 'https://media.example.com/original');
});

test('hidden preparation still resolves while Android owns its foreground lifecycle', () => {
  const f = frame();
  f.context.document.hidden = true;
  f.tick();
  assert.equal(f.messages.length, 1);
});
test('the video master is preferred over a later audio-only playlist', async () => {
  const f=frame({currentSrc:'blob:https://player.example.com/video'});
  await f.context.fetch('https://media.example.com/master.m3u8');
  await f.context.fetch('https://media.example.com/audio/eng.m3u8');
  f.tick();
  assert.equal(f.messages[0].url,'https://media.example.com/master.m3u8');
});


test('an already selected audio track retains its observed master without another source switch', async () => {
  const f=frame({currentSrc:'blob:https://player.example.com/video'}, {}, 'hi');
  await f.context.fetch('https://media.example.com/master.m3u8');
  let clicks=0;
  const choice={textContent:'Hindi',selected:true,click:()=>clicks++};
  f.context.document.querySelectorAll=selector=>selector==='video'?[f.video]:[choice];
  f.tick();f.tick();
  assert.equal(clicks,0);assert.equal(f.messages[0].url,'https://media.example.com/master.m3u8');
});

test('changing audio discards the old master before handing off the new stream', async () => {
  const f=frame({currentSrc:'blob:https://player.example.com/video'}, {}, 'hi');
  await f.context.fetch('https://media.example.com/english.m3u8');
  let clicks=0, now=1000;
  const choice={textContent:'Hindi',tagName:'BUTTON',click:()=>clicks++};
  f.context.Date={now:()=>now};
  f.context.document.querySelectorAll=selector=>selector==='video'?[f.video]:[choice];
  f.tick();assert.equal(clicks,1);assert.equal(f.messages.length,0);
  now=1600;f.tick();assert.equal(f.messages.length,0);
  await f.context.fetch('https://media.example.com/hindi.m3u8');
  f.tick();assert.equal(f.messages[0].url,'https://media.example.com/hindi.m3u8');
});


test('explicit unsupported player errors fail promptly without changing source protections',()=>{
  const f=frame();f.context.location.href='https://vidcore.io/movie/1726';
  f.context.document.querySelector=selector=>selector==='h1,h2'?{textContent:'Please Disable Sandbox'}:null;
  f.tick();f.tick();assert.equal(f.messages.length,1);assert.equal(f.messages[0].type,'sourceError');
  assert.equal(f.messages[0].frame,f.context.location.href);
});

test('an unrelated frame cannot trigger a server switch using a copied error message',()=>{
  const f=frame({duration:30});
  f.context.document.querySelector=selector=>selector==='h1,h2'?{textContent:'Please Disable Sandbox'}:null;
  f.tick();assert.equal(f.messages.length,0);
});

function audioButton(textContent, on = false) {
  return {textContent, classList:{contains: name=>name==='act' && on}, click() {}};
}
test('Cineverse reads the current title only, including non-Latin names and commentary',()=>{
  for (const labels of [['हिन्दी','தமிழ்'],['English','తెలుగు','বাংলা','English commentary'],['日本語']]) {
    const f=frame();
    f.context.document.querySelectorAll=selector=>selector==='video'?[f.video]:
        selector.includes('#aL button.pi')?[...labels.map((l,i)=>audioButton(l,i===0)),
          audioButton(labels[0]),{disabled:true,textContent:'German'}]:[];
    f.tick();
    assert.deepEqual(f.messages[0].audioLabels,labels);
    assert.equal(f.messages[0].activeAudio,labels[0]);
  }
});
test('opens a lazy audio menu once and ignores unrelated subtitle controls',()=>{
  const f=frame();
  let opens=0;
  f.context.document.querySelector=s=>s.includes('#aBtn')?{click(){opens++;}}:null;
  f.context.document.querySelectorAll=s=>s==='video'?[f.video]:
    s.includes('#aL')&&opens?[audioButton('हिन्दी',true),audioButton('தமிழ்')]:[];
  f.tick();assert.equal(f.messages.length,0);
  f.tick();assert.equal(opens,1);
  assert.deepEqual(f.messages[0].audioLabels,['हिन्दी','தமிழ்']);
});
test('exact requested site track needs active confirmation and a fresh source',()=>{
  const f=frame({}, {}, '', 'தமிழ்');
  let active=false,now=1000;
  f.context.Date={now:()=>now};
  f.context.document.querySelector=s=>s==='video'?f.video:null;
  f.context.document.querySelectorAll=s=>s==='video'?[f.video]:
    [audioButton('हिन्दी',!active),audioButton('தமிழ்',active)];
  f.tick();now=1800;f.tick();assert.equal(f.messages.length,0);
  active=true;f.tick();assert.equal(f.messages.length,0);
  f.video.currentSrc='https://media.example.com/ta.m3u8';f.tick();
  assert.equal(f.messages[0].activeAudio,'தமிழ்');
  assert.equal(f.messages[0].url,f.video.currentSrc);
});
test('missing requested language does not silently deliver a different one',()=>{
  const f=frame({}, {}, '', 'English');
  f.context.document.querySelectorAll=s=>s==='video'?[f.video]:[audioButton('हिन्दी',true)];
  f.tick();f.tick();assert.equal(f.messages.length,0);
});

test('adaptive audio changes retain a verified shared HLS master when only the rendition changes',async()=>{
  let now=1000;
  const f=frame({currentSrc:'blob:https://player.example.com/video'},
    {clone:()=>({text:async()=>'#EXTM3U\n#EXT-X-STREAM-INF:RESOLUTION=1280x720\nvideo.m3u8'})},'hi');
  f.context.Date={now:()=>now};
  await f.context.fetch('https://media.example.com/shared.m3u8');
  f.context.document.querySelectorAll=s=>s==='video'?[f.video]:[audioButton('हिन्दी',now>1000)];
  f.tick();now=3100;f.tick();
  assert.equal(f.messages[0].url,'https://media.example.com/shared.m3u8');
  assert.equal(f.messages[0].activeAudio,'हिन्दी');
});

test('only the audio player receives a muted start when metadata needs playback',()=>{
  let starts=0;
  const f=frame({readyState:0,play:async()=>{assert.equal(f.video.muted,true);starts++;}});
  f.context.document.querySelector=s=>s.includes('#aBtn')?{}:null;
  f.tick();f.tick();
  assert.equal(starts,1);
  assert.equal(f.messages.length,0);
});
test('nested MultiMovies selector only switches stalled named mirrors on the advertised origin',()=>{
 const actions=[];
 const context={URL,location:new URL('https://example.org/embed'),setInterval(){},document:{addEventListener(){},querySelector:()=>null,querySelectorAll:()=>[]}};
 context.window=context;
 const code=source.slice(source.indexOf('  const mirrorOrigin'),source.indexOf('  const tick =')).replace("const mirrorOrigin = '';","const mirrorOrigin = 'https://example.org';");
 let now=0;
 context.Date={now:()=>now};
 const names=['FileSunny','TodayFiles','Vidara','StreamHG','HDPlay4u','VidShared','Download'];
 const buttons=names.map(textContent=>({textContent,getAttribute:()=>null,closest:()=>null,getClientRects:()=>[1],hasAttribute:()=>false,matches:q=>q.includes('.active')&&textContent==='FileSunny',click:()=>actions.push(textContent)}));
 let playing=true;
 context.document.querySelectorAll=q=>q==='video'?(playing?[{readyState:3}]:[]):buttons;
 vm.runInNewContext(code+';window.check=checkMirror',context);
 now=3100;context.check();assert.deepEqual(actions,[]);
 playing=false;context.location=new URL('https://other.example/');context.check();assert.deepEqual(actions,[]);
 context.location=new URL('https://example.org/');
 for(let i=0;i<7;i++){now+=3100;context.check()}
 assert.deepEqual(actions,names.slice(1,6));
});
