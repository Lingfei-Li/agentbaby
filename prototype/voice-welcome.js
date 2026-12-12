// iOS permission states are simulated here. Real browser audio starts only on Hold to talk.
const voiceWelcome = (() => {
  const storageKey="agentbaby-voice-welcome-v1";
  const values=["undetermined","allowed","denied","restricted"];
  let state={completed:false,microphone:"undetermined",recognition:"undetermined"};
  try{
    const saved=JSON.parse(localStorage.getItem(storageKey));
    if(saved){
      state.completed=saved.completed===true;
      for(const key of ["microphone","recognition"])if((key==="microphone"?values.slice(0,3):values).includes(saved[key]))state[key]=saved[key];
    }
  }catch{}
  let welcome,dialog,controls;
  const inertChildren=new Set();
  const canSpeak=()=>state.microphone==="allowed" && state.recognition==="allowed";
  const save=()=>{try{localStorage.setItem(storageKey,JSON.stringify(state));}catch{}};
  function focusScreen(){document.querySelector("#screen")?.focus({preventScroll:true});}
  function applyMode(typing=!canSpeak(),hint=""){
    setComposerMode(typing,hint,{focus:false});
    updateControls();
  }
  function updateControls(){
    if(!controls)return;
    for(const key of ["microphone","recognition"])controls.querySelector('[name="'+key+'"]').value=state[key];
  }
  function closeDialog(){if(dialog?.open)dialog.close();}
  function finish(typing){
    if(!typing){
      for(const key of ["microphone","recognition"])if(state[key]==="undetermined")state[key]="allowed";
    }
    state.completed=true;save();
    welcome.hidden=true;
    for(const child of inertChildren)child.inert=false;
    inertChildren.clear();
    applyMode(typing || !canSpeak(),!typing && !canSpeak()?"Voice access is off. You can keep typing.":"");
    focusScreen();
  }
  function replay(){
    if(multimodal){
      controls.querySelector('[role="status"]').textContent="Exit capture to replay the welcome. Your pending cards are still available.";
      return;
    }
    closeDialog();stopSpeech();
    welcome.hidden=false;welcome.scrollTop=0;
    for(const child of welcome.parentElement.children){
      if(child!==welcome && !child.inert){child.inert=true;inertChildren.add(child);}
    }
    welcome.querySelector("h1").focus({preventScroll:true});
  }
  function showHelp(){
    const restricted=state.recognition==="restricted";
    const denied=state.microphone==="denied" || state.recognition==="denied";
    dialog.innerHTML='<h2 id="voice-permission-title">Hold to talk needs permission</h2><p id="voice-permission-description">'+
      (restricted?"Speech Recognition is restricted on this device. You can keep typing.":denied?"In your device settings, allow Microphone and Speech Recognition for agentbaby. Your typed draft stays here.":"Allow Microphone and Speech Recognition to talk to Pip. You can keep typing without either permission.")+
      '</p><div class="voice-actions">'+(!restricted?'<button type="button" class="voice-primary" data-voice-action="'+(denied?"settings":"enable-later")+'">'+(denied?"Open Settings":"Enable voice input")+'</button>':"")+
      '<button type="button" class="voice-secondary" data-voice-action="keep-typing">Keep typing</button></div>';
    dialog.showModal();
  }
  function permissionOptions(selected,restricted=false){
    return [["undetermined","Not requested"],["allowed","Allowed"],["denied","Denied"],...(restricted?[["restricted","Restricted"]]:[])].map(([value,label])=>
      '<option value="'+value+'"'+(selected===value?' selected':'')+'>'+label+'</option>').join("");
  }
  function showSettings(){
    closeDialog();
    dialog.innerHTML='<p class="voice-preview-label">Settings preview</p><h2 id="voice-permission-title">Voice permissions</h2><p id="voice-permission-description">Choose permission states to try returning from device settings. This preview keeps your care and typed draft.</p>'+
      '<div class="voice-permission-fields"><label>Microphone<select name="microphone">'+permissionOptions(state.microphone)+'</select></label>'+
      '<label>Speech Recognition<select name="recognition">'+permissionOptions(state.recognition,true)+'</select></label></div>'+
      '<div class="voice-actions"><button type="button" class="voice-primary" data-voice-action="return-from-settings">Return to Chat</button><button type="button" class="voice-secondary" data-voice-action="replay">Show welcome</button></div>';
    dialog.showModal();
  }
  function toggleComposer(){
    if(!composerTyping){setComposerMode(true);return;}
    if(canSpeak())setComposerMode(false);
    else showHelp();
  }
  function start(){
    const phone=document.querySelector(".phone");
    welcome=document.createElement("section");
    welcome.className="voice-welcome";welcome.hidden=true;
    welcome.setAttribute("aria-labelledby","voice-welcome-title");
    welcome.innerHTML='<h1 id="voice-welcome-title" tabindex="-1">Welcome to agentbaby</h1><p class="voice-introduction">Talk to Pip or type a message to log care.</p>'+
      '<section class="voice-explanation"><h2>Microphone</h2><p>Pip listens while you hold to talk.</p></section>'+
      '<section class="voice-explanation"><h2>Speech Recognition</h2><p>Your speech becomes text on this device.</p></section>'+
      '<div class="voice-actions"><button type="button" class="voice-primary" data-voice-action="enable-welcome">Enable voice input</button><button type="button" class="voice-secondary" data-voice-action="type-welcome">Continue with typing</button></div>';
    phone.append(welcome);
    dialog=document.createElement("dialog");dialog.className="voice-permission-dialog";
    dialog.setAttribute("aria-labelledby","voice-permission-title");
    dialog.setAttribute("aria-describedby","voice-permission-description");
    dialog.addEventListener("cancel",()=>{if(!canSpeak())applyMode(true);});
    document.body.append(dialog);
    controls=document.createElement("section");controls.className="recommendation-controls voice-preview-controls";
    controls.setAttribute("aria-label","Test voice permissions");
    controls.innerHTML='<h2>Voice welcome</h2><p>These controls simulate iOS permissions. Browser microphone access starts only when you hold to talk.</p>'+
      '<label>Microphone<select name="microphone">'+permissionOptions(state.microphone)+'</select></label>'+
      '<label>Speech Recognition<select name="recognition">'+permissionOptions(state.recognition,true)+'</select></label>'+
      '<button type="button" class="btn outline" data-voice-action="replay">Replay welcome</button><p role="status"></p>';
    document.querySelector(".panel").insertBefore(controls,document.querySelector(".reset-all"));
    controls.addEventListener("change",event=>{
      if(!["microphone","recognition"].includes(event.target.name))return;
      state[event.target.name]=event.target.value;save();
      if(heldUtterance && !canSpeak())recoverHoldToTyping("Voice access is off. You can keep typing.");
      else applyMode();
    });
    document.addEventListener("click",event=>{
      if(event.target.closest('[data-do="voice-permissions"]')){showSettings();return;}
      const action=event.target.closest("[data-voice-action]")?.dataset.voiceAction;
      if(action==="enable-welcome")finish(false);
      if(action==="type-welcome")finish(true);
      if(action==="keep-typing"){closeDialog();applyMode(true);focusScreen();}
      if(action==="settings")showSettings();
      if(action==="replay")replay();
      if(action==="enable-later"){
        for(const key of ["microphone","recognition"])if(state[key]==="undetermined")state[key]="allowed";
        save();closeDialog();applyMode();focusScreen();
      }
      if(action==="return-from-settings"){
        for(const key of ["microphone","recognition"])state[key]=dialog.querySelector('[name="'+key+'"]').value;
        save();closeDialog();applyMode();focusScreen();
      }
    });
    applyMode();
    if(!state.completed)replay();
  }
  return {start,toggleComposer,canSpeak,replay,storageKey};
})();
