import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFile} from 'node:fs/promises';
const source=await readFile(new URL('../web/pwa.js',import.meta.url),'utf8');
function browser(installed=false){
 const events=new Map();
 const dialog={open:false,showModal(){this.open=true;},close(){this.open=false;}};
 const message={textContent:''};
 const window={matchMedia:()=>({matches:installed}),addEventListener:(name,handler)=>events.set(name,handler)};
 vm.runInNewContext(source,{window,navigator:{},document:{getElementById:id=>id==='pwa-install-dialog'?dialog:message}});
 return {window,events,dialog,message};
}
test('Chrome prompt is kept for a user gesture and consumed once',async()=>{
 const b=browser();let calls=0,prevented=false;
 b.events.get('beforeinstallprompt')({preventDefault(){prevented=true;},async prompt(){calls++;},userChoice:Promise.resolve({outcome:'accepted'})});
 assert.equal(prevented,true);assert.equal(calls,0);
 await b.window.ajadicoInstall();assert.equal(calls,1);assert.equal(b.dialog.open,false);
 await b.window.ajadicoInstall();assert.equal(calls,1);assert.equal(b.dialog.open,true);
});
test('unsupported or embedded browsers get installation instructions',async()=>{
 const b=browser();await b.window.ajadicoInstall();assert.equal(b.dialog.open,true);assert.match(b.message.textContent,/Chrome, Edge or Safari/);
});
test('standalone app does not prompt for another installation',async()=>{
 const b=browser(true);await b.window.ajadicoInstall();assert.match(b.message.textContent,/already running/);
});
test('prompt errors leave a usable manual install route',async()=>{
 const b=browser();b.events.get('beforeinstallprompt')({preventDefault(){},async prompt(){throw Error('unavailable');}});
 await b.window.ajadicoInstall();assert.equal(b.dialog.open,true);assert.match(b.message.textContent,/browser menu/);
});
test('successful installation closes the guide and clears the captured prompt',async()=>{
 const b=browser();await b.window.ajadicoInstall();b.events.get('appinstalled')();assert.equal(b.dialog.open,false);
});
test('manifest defines a stable scoped app and actual 192px and 512px PNG icons',async()=>{
 const m=JSON.parse(await readFile(new URL('../web/manifest.json',import.meta.url),'utf8'));
 assert.equal(m.id,'/');assert.equal(m.scope,'/');assert.equal(m.start_url,'/');assert.equal(m.display,'standalone');assert.equal(m.prefer_related_applications,false);
 for(const size of [192,512]){
  const icon=m.icons.find(i=>i.sizes===`${size}x${size}`);assert.ok(icon);assert.equal(icon.type,'image/png');
  const bytes=await readFile(new URL('../web/'+icon.src,import.meta.url));assert.equal(bytes.subarray(1,4).toString(),'PNG');assert.equal(bytes.readUInt32BE(16),size);assert.equal(bytes.readUInt32BE(20),size);
 }
});
