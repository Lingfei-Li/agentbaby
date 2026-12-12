const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const assert=require('node:assert/strict');
const {JSDOM,VirtualConsole}=require('jsdom');
const root=process.argv[2]||path.resolve(__dirname,'../prototype');
const html=fs.readFileSync(path.join(root,'index.html'),'utf8');
const key='agentbaby-voice-welcome-v1';
const results=[];
function launch(saved={},seedCare){
 const errors=[];const console=new VirtualConsole();
 console.on('jsdomError',e=>{if(!String(e.message).includes('navigation'))errors.push(e.message)});
 const dom=new JSDOM(html.replace(/<style>[\s\S]*?<\/style>/g,''),{url:'https://agentbaby-care-studio.normalislet64.chatgpt.site/',runScripts:'outside-only',virtualConsole:console,pretendToBeVisual:true});
 const w=dom.window;let mediaRequests=0;
 w.structuredClone=structuredClone;
 w.matchMedia=()=>({matches:false,addEventListener(){},removeEventListener(){}});
 w.ResizeObserver=class{observe(){}disconnect(){}};
 w.CSS={escape:x=>String(x)};
 w.HTMLElement.prototype.scrollIntoView=function(){};
 w.HTMLDialogElement.prototype.showModal=function(){this.open=true;this.querySelector('button')?.focus()};
 w.HTMLDialogElement.prototype.close=function(){this.open=false;this.dispatchEvent(new w.Event('close'))};
 w.navigator.mediaDevices={getUserMedia:async()=>{mediaRequests++;throw Error('No devices in DOM checks')}};
 for(const [k,v] of Object.entries(saved))w.localStorage.setItem(k,v);
 if(seedCare)w.localStorage.setItem('agentbaby-prototype-v1',JSON.stringify(seedCare));
 const context=dom.getInternalVMContext();
 for(const script of w.document.querySelectorAll('script')){
  const src=script.getAttribute('src');
  const code=src?fs.readFileSync(path.join(root,src),'utf8'):script.textContent;
  vm.runInContext(code,context,{filename:src||'index-inline.js'});
 }
 const q=s=>{const e=w.document.querySelector(s);assert(e,`Missing element ${s}`);return e};
 return {w,dom,q,errors,click:s=>q(s).click(),snapshot:()=>JSON.parse(w.localStorage.getItem(key)),media:()=>mediaRequests,close:()=>dom.window.close()};
}
function choice(t,name){t.click(`[data-voice-action="${name}"]`)}
function state(t,microphone,recognition){
 for(const [name,value] of Object.entries({microphone,recognition})){
  const el=t.q(`.voice-preview-controls [name="${name}"]`);el.value=value;el.dispatchEvent(new t.w.Event('change',{bubbles:true}));
 }
}
function checkNoErrors(t){assert.deepEqual(t.errors,[]);}
{
 const t=launch();
 assert.equal(t.q('.voice-welcome').hidden,false);
 assert.equal(t.w.document.activeElement.id,'voice-welcome-title');
 assert.equal(t.q('#screen').inert,true);
 assert.equal(t.media(),0);
 assert.equal(t.q('.voice-welcome .voice-actions').querySelectorAll('button').length,2);
 choice(t,'type-welcome');
 assert.equal(t.q('.voice-welcome').hidden,true);
 assert.equal(t.q('#home-note').hidden,false);
 assert.notEqual(t.w.document.activeElement.id,'home-note');
 assert.equal(t.snapshot().microphone,'undetermined');
 assert.equal(t.snapshot().recognition,'undetermined');assert.equal(t.media(),0);
 const saved=t.w.localStorage.getItem(key);checkNoErrors(t);t.close();
 const again=launch({[key]:saved});assert.equal(again.q('.voice-welcome').hidden,true);assert.equal(again.q('#home-note').hidden,false);checkNoErrors(again);again.close();
 results.push('First open, heading focus, inactive Chat, permission-free typing, closed keyboard focus, and completion persistence.');
}
{
 const t=launch();choice(t,'enable-welcome');
 assert.equal(t.snapshot().microphone,'allowed');assert.equal(t.snapshot().recognition,'allowed');
 assert.equal(t.q('.hold-target').hidden,false);assert.equal(t.media(),0);
 checkNoErrors(t);t.close();results.push('Enable voice reaches Hold to talk without starting microphone or camera.');
}
{
 const t=launch();choice(t,'type-welcome');
 const input=t.q('#home-note');input.value='60 mL formula just now';input.dispatchEvent(new t.w.Event('input',{bubbles:true}));
 t.q('form[data-form="home-note"]').dispatchEvent(new t.w.Event('submit',{bubbles:true,cancelable:true}));
 assert.equal(JSON.parse(t.w.localStorage.getItem('agentbaby-prototype-v1')).events.length,1);
 assert.match(t.q('#screen').textContent,/60 mL/);
 t.click('[data-do="chat-undo"]');
 assert.equal(JSON.parse(t.w.localStorage.getItem('agentbaby-prototype-v1')).events.length,0);
 assert.equal(t.media(),0);checkNoErrors(t);t.close();results.push('The typing path logs a bottle and Undo removes it without opening a sensor.');
}
for(const [mic,speech] of [['denied','allowed'],['allowed','denied'],['denied','denied']]){
 const t=launch({[key]:JSON.stringify({completed:true,microphone:mic,recognition:speech})});
 assert.equal(t.q('#home-note').hidden,false);
 const input=t.q('#home-note');input.value='Unsent bottle note';input.dispatchEvent(new t.w.Event('input',{bubbles:true}));
 t.click('[data-do="composer-mode"]');
 assert.equal(t.q('.voice-permission-dialog').open,true);
 assert.match(t.q('.voice-permission-dialog').textContent,/Open Settings/);
 choice(t,'keep-typing');assert.equal(t.q('#home-note').value,'Unsent bottle note');
 t.click('[data-do="composer-mode"]');choice(t,'settings');
 const dialog=t.q('.voice-permission-dialog');assert.match(dialog.textContent,/Settings preview/);
 dialog.querySelector('[name="microphone"]').value='allowed';dialog.querySelector('[name="recognition"]').value='allowed';
 choice(t,'return-from-settings');assert.equal(t.q('.hold-target').hidden,false);assert.equal(t.q('#home-note').value,'Unsent bottle note');assert.equal(t.media(),0);
 t.click('[data-do="composer-mode"]');assert.equal(t.q('#home-note').value,'Unsent bottle note');
 checkNoErrors(t);t.close();
 results.push(`Denied state ${mic}/${speech}: typing fallback, Keep typing, Settings recovery, retained draft, and no sensor start.`);
}
{
 const t=launch({[key]:JSON.stringify({completed:true,microphone:'allowed',recognition:'restricted'})});
 t.click('[data-do="composer-mode"]');
 assert.match(t.q('.voice-permission-dialog').textContent,/restricted/);
 assert.equal(t.q('.voice-permission-dialog').querySelector('[data-voice-action="settings"]'),null);
 choice(t,'keep-typing');assert.equal(t.q('#home-note').hidden,false);checkNoErrors(t);t.close();
 results.push('Restricted speech keeps typing available and avoids an unusable Settings action.');
}
{
 const care={calendarData:'saved',events:[{id:'existing-care',category:'feed',kind:'Bottle',at:Date.now()-600000,amount:'60',unit:'mL',caregiver:'Alex'}],reminders:[],handoffs:[]};
 const t=launch({[key]:JSON.stringify({completed:true,microphone:'allowed',recognition:'allowed'})},care);
 t.click('[data-do="composer-mode"]');const input=t.q('#home-note');input.value='Keep this draft';input.dispatchEvent(new t.w.Event('input',{bubbles:true}));
 state(t,'denied','denied');choice(t,'replay');
 assert.equal(t.q('.voice-welcome').hidden,false);choice(t,'enable-welcome');
 assert.equal(t.q('#home-note').hidden,false);assert.equal(t.q('#home-note').value,'Keep this draft');
 assert.equal(JSON.parse(t.w.localStorage.getItem('agentbaby-prototype-v1')).events[0].id,'existing-care');
 state(t,'undetermined','undetermined');t.click('[data-do="composer-mode"]');
 assert.match(t.q('.voice-permission-dialog').textContent,/Enable voice input/);choice(t,'enable-later');
 assert.equal(t.q('.hold-target').hidden,false);
 t.click('[data-do="nav-settings"]');t.click('[data-do="voice-permissions"]');choice(t,'replay');choice(t,'type-welcome');
 assert.equal(t.q('#home-note').value,'Keep this draft');assert.equal(t.media(),0);
 checkNoErrors(t);t.close();results.push('Replay and Settings access preserve care and unsent drafts; skipped voice can be enabled later.');
}
{
 const t=launch({[key]:'{broken json'});assert.equal(t.q('.voice-welcome').hidden,false);choice(t,'type-welcome');checkNoErrors(t);t.close();results.push('Corrupt welcome state recovers to the welcome without blocking typing.');
}
const css=fs.readFileSync(path.join(root,'design-polish.css'),'utf8');
const base=css.match(/\.voice-welcome,\.voice-permission-dialog\s*\{([^}]+)\}/)[1];
const night=css.match(/\.night :is\(\.voice-welcome,\.voice-permission-dialog\)\s*\{([^}]+)\}/)[1];
function colors(text){return Object.fromEntries([...text.matchAll(/(--voice-[\w-]+):\s*(#[\da-f]{6})/gi)].map(x=>[x[1],x[2]]))}
function luminance(hex){const rgb=hex.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4);return rgb.reduce((s,x,i)=>s+x*[.2126,.7152,.0722][i],0)}
function contrast(a,b){const l=[luminance(a),luminance(b)].sort((a,b)=>a-b);return(l[1]+.05)/(l[0]+.05)}
const duskAtmosphere=css.match(/:root\[data-theme=dusk\] \.phone\s*\{[^}]*--app-atmosphere:([^;]+);/)[1];
const forestAtmosphere=css.match(/\.night \.phone\s*\{[^}]*--app-atmosphere:([^;]+);/)[1];
for(const [theme,text,atmosphere] of [['Dusk',base,duskAtmosphere],['Forest',night,forestAtmosphere]]){
 const backgrounds=atmosphere.match(/#[\da-f]{6}/gi);
 const c={...colors(base),...colors(text)};const primary=contrast(c['--voice-primary-ink'],c['--voice-primary']);const secondary=Math.min(...backgrounds.map(bg=>contrast(c['--voice-secondary'],bg)));
 assert(primary>=4.5);assert(secondary>=4.5);assert(contrast(c['--voice-ink'],c['--voice-secondary-fill'])>=4.5);
 results.push(`${theme} source colors: primary ${primary.toFixed(2)}:1; explanation minimum ${secondary.toFixed(2)}:1 across gradient stops.`);
}
assert.match(css,/\.voice-welcome[\s\S]*overflow:auto/);
assert.match(css,/min-height:52px/);
console.log(JSON.stringify({passed:results.length,results,verification:'DOM and source-color checks; no browser rendering or native iOS verification'},null,2));
