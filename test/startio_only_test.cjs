const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const root=path.join(__dirname,'..');
test('release ad runtime and dependencies contain only Start.io',()=>{
  for(const file of ['lib/maya_ads.dart','android/app/src/main/java/com/mayajaal/online/MayaAdsBridge.java','android/app/src/main/kotlin/com/mayajaal/online/MainActivity.kt','.github/workflows/build.yml']){
    const text=fs.readFileSync(path.join(root,file),'utf8');assert.ok(!/inmobi/i.test(text),file);
  }
  const java=fs.readFileSync(path.join(root,'android/app/src/main/java/com/mayajaal/online/MayaAdsBridge.java'),'utf8');
  assert.match(java,/AdMode\.VIDEO/);assert.match(java,/AdMode\.AUTOMATIC/);assert.match(java,/AdMode\.REWARDED_VIDEO/);
  assert.match(java,/new Banner\(/);assert.match(java,/new Mrec\(/);assert.match(java,/new Cover\(/);
  const dart=fs.readFileSync(path.join(root,'lib/main.dart'),'utf8');
  assert.ok(!/cinema preview complete|_previewAd/.test(dart));
});
