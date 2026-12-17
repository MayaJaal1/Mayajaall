const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

test('hidden frame silences audio and video before play and after replacement', () => {
  const script = fs.readFileSync('lib/maya_cinema_observer.dart','utf8').split("'''")[1];
  const media = [{tagName:'VIDEO', readyState:0}, {tagName:'AUDIO'}];
  const handlers = {};
  let tick, clicks = 0;
  const document = {
    addEventListener(type, fn) { (handlers[type] ??= []).push(fn); },
    querySelectorAll(selector) {
      return selector === 'video,audio' ? media : selector === 'video' ? [media[0]] : [];
    },
    querySelector(selector) {
      return selector.includes('.vjs-big-play-button') ? {click() {
        clicks++;
        assert.ok(media.every(node => node.muted && node.defaultMuted));
      }} : null;
    }
  };
  vm.runInNewContext(script, {
    window:{}, document, URL, location:new URL('https://example.org/'),
    setInterval(fn) { tick = fn; }
  });
  tick();
  assert.equal(clicks,1);
  for (const type of ['loadstart','play','playing','volumechange']) {
    const target = {tagName:'AUDIO',muted:false};
    for (const fn of handlers[type]) fn({target});
    assert.equal(target.muted,true);
  }
});
