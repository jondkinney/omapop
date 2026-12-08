import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const source = readFileSync(new URL('../Service.qml', import.meta.url), 'utf8');
// The real rules for what is offered and where a result goes.
const realActions = vm.createContext({});
vm.runInContext(readFileSync(new URL('../Actions.js', import.meta.url), 'utf8').replace(/^\.pragma library\s*/, ''), realActions);
const names = ['runJavascriptAction','handleRunnerCall','setExtensionEnabled','setExtensionOption','extensionPreferences','setExtensionCommandKey','installFromDirectory','populateVerifiedModule',
  'actionButton','extensionButtons','optionValues','applyAfter','handleResultClick','showCopied'];
const declared = [...source.matchAll(/^    function (\w+)\([^]*?^    \}/gm)];
const pick = wanted => declared.filter(m => wanted.includes(m[1])).map(m => m[0]).join('\n');
// `real` names service functions to run as written in place of the stubs.
function harness(real = []) {
  const events = [], pending = [], writes = [];
  let spec, exit, done = 0;
  const c = vm.createContext({
    current: { input: {text:'selection'}, context: {canReplace:true,canPaste:true,clipboardText:'plain',windowAddress:'0x123'} },
    runtimeCommand: () => ['fake-runtime'], runnerRequest: () => '{}', parseJson: JSON.parse, busyTask:null, busy:false,
    popup: {showBusy(){},visible:true}, rearm: {restart(){}}, autoHide: {restart(){}}, commandKey:'super',
    Actions: {oneLine:String,extensionCommandKey:(global,local)=>local==='ctrl'||local==='super'?local:global,
      parseKeyCombo:(text,key)=>({text,key}),
      resultTarget:realActions.resultTarget,editingKind:realActions.editingKind,
      appAllowed:realActions.appAllowed,checkRequirements:realActions.checkRequirements,applyRegex:realActions.applyRegex},
    finishAction(){events.push(['finish'])},hidePopup(){events.push(['hide'])},
    spawn(s, cb){spec=s;exit=cb;return {cancel(){}}},
    pasteText(text,restore,cb){events.push(['paste',text]);pending.push(cb)},
    copyText(text,cb){events.push(['copy',text]);pending.push(cb)},
    performCommand(text,cb){events.push(['command',text]);pending.push(cb)},
    sendKeys(keys,target,cb){events.push(['keys',JSON.parse(JSON.stringify(keys))]);pending.push(cb)},
    openUrl(url){events.push(['url',url])}, showResult(text){events.push(['result',text])},
    showStatus(){},log(){},warn(){},scriptFailed(text){events.push(['error',text])},
    extensions:[],writeSettings(value){writes.push(JSON.parse(JSON.stringify(value)))},
    extensionDownloads:false,directoryInstalling:{},directoryStatus:'',
    populatedIds:{},moduleActions:{},readGeneration:3,tagModuleAction(){},
  });
  vm.runInContext(pick(names.concat(real)), c);
  return {c,events,pending,writes,start(){c.runJavascriptAction({ext:{dir:'/tmp/example',name:'Test',commandKey:'ctrl'},action:{},path:[0]}, {},()=>done++)},
    populate(selection){c.populateVerifiedModule({dir:'/tmp/example',identifier:'example',entitlements:['dynamic']},()=>done++,selection)},
    line(msg){spec.onLine(JSON.stringify(msg))},exit(result={ok:true}){exit(result)},get done(){return done}};
}
test('paste, copy and key effects wait for prior completion; preview does not copy',()=>{
  const h=harness();h.start();
  h.line({call:'pasteText',args:['first',{}]});
  h.line({call:'copyText',args:['second',{notify:false}]});
  h.line({call:'pressKeys',args:[['command b'],{}]});
  h.line({call:'showText',args:['preview',{preview:true}]});
  h.line({done:true,result:null});
  assert.deepEqual(h.events,[]);
  h.exit();assert.deepEqual(h.events,[['paste','first']]);assert.equal(h.done,0);
  h.pending.shift()();assert.deepEqual(h.events.at(-1),['copy','second']);
  h.pending.shift()();assert.deepEqual(h.events.at(-1),['keys',[{text:'command b',key:'ctrl'}]]);
  h.pending.shift()();assert.deepEqual(h.events.at(-1),['result','preview']);assert.equal(h.done,1);
});
test('failed, truncated, excessive or stale actions perform no queued effects',()=>{
  for (const failure of ['error','truncated','overflow','stale']) {
    const h=harness();h.start();h.line({call:'pasteText',args:['must not paste',{}]});
    if(failure==='overflow') for(let i=0;i<128;i++)h.line({call:'openUrl',args:['https://example.com']});
    h.line({done:true,...(failure==='error'?{error:{message:'failed'}}:{result:null})});
    if(failure==='stale') h.c.current={};
    h.exit(failure==='truncated'?{ok:false,truncated:true}:{ok:true});
    assert(!h.events.some(e=>['paste','copy','url','keys'].includes(e[0])),failure);
  }
});
test('plain-paste transform uses captured plain clipboard before Return',()=>{
  const h=harness();h.start();h.line({call:'performCommand',args:['paste',{transform:'plain'}]});
  h.line({call:'pressKeys',args:[['return'],{}]});h.line({done:true});h.exit();
  assert.deepEqual(h.events,[['paste','plain']]);h.pending.shift()();assert.equal(h.events.at(-1)[0],'keys');
});
test('per-extension key preference preserves approval and other options',()=>{
  const h=harness();h.c.extensions=[{identifier:'first',enabled:true,usable:true,contentSha256:'a'.repeat(64),commandKey:'inherit',optionValues:{keep:'yes'}},
    {identifier:'second',enabled:false,usable:true,contentSha256:'b'.repeat(64),commandKey:'super',optionValues:{}}];
  h.c.setExtensionCommandKey('first','ctrl');
  assert.deepEqual(h.writes[0].enabled,{first:'a'.repeat(64)});
  assert.deepEqual(h.writes[0].commandKeys,{first:'ctrl',second:'super'});
  assert.equal(h.writes[0].options.first.keep,'yes');
  h.c.setExtensionCommandKey('second','inherit');assert(!('second' in h.writes[1].commandKeys));
});
test('download opt-in gate rejects install before spawning',()=>{
  const h=harness();h.c.installFromDirectory('abc123');assert.match(h.c.directoryStatus,/settings/i);
});
test('failed or stale module population never publishes actions or options',()=>{
  for(const failure of ['truncated','session','generation']) {
    const h=harness(); h.c.extensions=[{identifier:'example',options:[]}];
    h.populate({session:h.c.current,generation:h.c.readGeneration});
    h.line({done:true,actions:[{title:'stale'}],options:[{identifier:'wrong'}]});
    if(failure==='session') h.c.current={};
    if(failure==='generation') h.c.readGeneration++;
    h.exit(failure==='truncated'?{ok:false,truncated:true}:{ok:true});
    assert.equal(h.c.moduleActions.example,undefined,failure);
    assert.equal(h.c.extensions[0].options.length,0,failure);
  }
});
test('successful module population exposes declared options',()=>{
  const h=harness();h.c.extensions=[{identifier:'example',options:[{identifier:'existing'}]}];h.populate();
  h.line({done:true,actions:[{title:'current'}],options:[{identifier:'new',type:'boolean',defaultValue:true}]});h.exit();
  assert.equal(h.c.moduleActions.example[0].title,'current');
  assert.equal(h.c.extensions[0].options.length,2);
  assert.equal(h.c.extensions[0].options[1].defaultValue,true);
});
const editableField={canReplace:true,canCut:true,canPaste:true,terminal:false,appIdentifier:'org.gnome.TextEditor'};
const webPage={canReplace:false,canCut:false,canPaste:false,terminal:false,appIdentifier:'chromium'};
const terminalOutput={canReplace:false,canCut:false,canPaste:true,terminal:true,appIdentifier:'foot'};
test('an action that reworks the selection is offered on text that cannot be edited; one that cuts is not',()=>{
  const h=harness();
  h.c.extensions=[
    {identifier:'upper',name:'Uppercase',enabled:true,actions:[{after:'paste-result',title:'Uppercase'}]},
    {identifier:'cutter',name:'Cutter',enabled:true,actions:[{before:'cut',after:'paste-result',title:'Cutter'}]},
    {identifier:'needs-cut',name:'Needs cut',enabled:true,actions:[{requirements:['text','cut'],title:'Needs cut'}]},
    {identifier:'paster',name:'Paster',enabled:true,actions:[{requirements:['paste'],title:'Paster'}]},
  ];
  const offered=context=>Array.from(h.c.extensionButtons({text:'some words'},context),button=>button.ext.identifier);
  assert.deepEqual(offered(editableField),['upper','cutter','needs-cut','paster']);
  assert.deepEqual(offered(webPage),['upper']);
  assert.deepEqual(offered(terminalOutput),['upper','paster']);
});
test('paste-result pastes over an editable selection and copies, saying so, anywhere else',()=>{
  const button={action:{after:'paste-result'}};
  let h=harness();h.c.current.context=editableField;
  h.c.applyAfter(button,'SOME WORDS');
  assert.deepEqual(h.events,[['paste','SOME WORDS']]);
  h.pending.shift()();assert.deepEqual(h.events.at(-1),['finish']);
  for(const context of [webPage,terminalOutput]){
    h=harness();h.c.current.context=context;
    h.c.applyAfter(button,'SOME WORDS');
    assert.deepEqual(h.events,[['copy','SOME WORDS']],context.appIdentifier);
    h.pending.shift()();assert.deepEqual(h.events.at(-1),['result','Copied'],context.appIdentifier);
  }
});
test('a script that pastes a reworked selection has it copied where the text cannot be edited',()=>{
  for(const context of [webPage,terminalOutput]){
    const h=harness();h.c.current.context=context;h.start();
    h.line({call:'pasteText',args:['lowered',{}]});h.line({done:true,result:null});h.exit();
    assert.deepEqual(h.events,[['copy','lowered']],context.appIdentifier);
    h.pending.shift()();assert.deepEqual(h.events.at(-1),['result','Copied'],context.appIdentifier);
    assert.equal(h.done,1);
  }
});
test('a script about pasting still pastes into a terminal, and anything pastes with nothing selected',()=>{
  let h=harness();h.c.current.context=terminalOutput;
  h.c.runJavascriptAction({ext:{dir:'/tmp/example',name:'Test',commandKey:'ctrl'},action:{requirements:['paste']},path:[0]},{},()=>{});
  h.line({call:'pasteText',args:['from the clipboard',{}]});h.line({done:true,result:null});h.exit();
  assert.deepEqual(h.events,[['paste','from the clipboard']]);
  h=harness();h.c.current.context=terminalOutput;h.c.current.input={text:''};h.start();
  h.line({call:'pasteText',args:['typed',{}]});h.line({done:true,result:null});h.exit();
  assert.deepEqual(h.events,[['paste','typed']]);
});
test('clicking a previewed result pastes it only where the selection can be replaced',()=>{
  let h=harness();h.c.popup.resultPreview=true;h.c.current.context=editableField;h.c.current.lastResult='preview';
  h.c.handleResultClick();assert.deepEqual(h.events,[['paste','preview']]);
  h=harness();h.c.popup.resultPreview=true;h.c.current.context=webPage;h.c.current.lastResult='preview';
  h.c.handleResultClick();assert.deepEqual(h.events,[['hide']]);
});
test('a module action whose result is copied leaves the Copied notice up when it finishes',()=>{
  // Underscore and Lowercase are this shape: no `after`, the script calls pasteText itself.
  const click=context=>{
    const h=harness(['runVerifiedExtensionAction','runSteps','finishAction']);h.c.current.context=context;
    h.c.runVerifiedExtensionAction({ext:{dir:'/tmp/example',name:'Underscore'},action:{type:'module',hasCode:true},path:[0]},{});
    return h;
  };
  for(const effect of [['pasteText',['under_scored',{}]],['copyText',['under_scored',{notify:true}]]]){
    const h=click(webPage);
    h.line({call:effect[0],args:effect[1]});h.line({done:true,result:null});h.exit();
    assert.deepEqual(h.events,[['copy','under_scored']],effect[0]);
    h.pending.shift()();
    assert.deepEqual(h.events.slice(1),[['result','Copied']],effect[0]+' must not close the popup');
    assert.equal(h.c.current.actionResultVisible,true,effect[0]);
  }
  // Pasted over an editable selection, there is nothing to say and the popup closes.
  const h=click(editableField);
  h.line({call:'pasteText',args:['under_scored',{}]});h.line({done:true,result:null});h.exit();
  assert.deepEqual(h.events,[['paste','under_scored']]);
  h.pending.shift()();assert.deepEqual(h.events.slice(1),[['hide']]);
  // A script that copies without a notice closes the popup as before.
  const quiet=click(webPage);
  quiet.line({call:'copyText',args:['silent',{notify:false}]});quiet.line({done:true,result:null});quiet.exit();
  quiet.pending.shift()();assert.deepEqual(quiet.events,[['copy','silent'],['hide']]);
});
