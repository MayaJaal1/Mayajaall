const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../lib/maya_cinema_observer.dart'), 'utf8').split("r'''")[1].split("'''")[0];

function frame(overrides = {}, response = {}, preferredAudio = '') {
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
  vm.runInNewContext(source.replace("const preferredAudio = '';",'const preferredAudio = '+JSON.stringify(preferredAudio)+';'), context);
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
