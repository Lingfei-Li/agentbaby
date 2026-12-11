// On-device SpeechRecognition owns its microphone. A second media stream is unnecessary.
let composerTyping=false;
let heldUtterance=null;

function composerSwitchIcon(typing){
  const path=typing
    ? '<rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 10v2a7 7 0 0 0 14 0v-2M12 19v3"/>'
    : '<rect x="2" y="5" width="20" height="14" rx="3"/><path d="M6 9h1m3 0h1m3 0h1m3 0h.1M6 12h1m3 0h1m3 0h1m3 0h.1M8 15h8"/>';
  return '<svg aria-hidden="true" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-width="1.7">'+path+'</svg>';
}
function setComposerMode(typing,hint=""){
  cancelHold();
  composerTyping=typing;
  const form=document.querySelector('form[data-form="home-note"]');
  if(!form)return;
  const input=form.querySelector("#home-note"),hold=form.querySelector(".hold-target"),toggle=form.querySelector("[data-do=composer-mode]");
  input.hidden=!typing;hold.hidden=typing;
  toggle.innerHTML=composerSwitchIcon(typing);
  toggle.setAttribute("aria-label",typing?"Switch to hold to talk":"Type a message");
  (typing?input:hold).focus({preventScroll:true});
  form.parentElement.querySelector(".voice-hint").textContent=hint;
}
function cancelHold(){
  const turn=heldUtterance;
  if(!turn)return;
  heldUtterance=null;
  clearTimeout(turn.timer);
  try{turn.engine?.abort();}catch{}
  turn.button.removeAttribute("data-active");
  turn.button.removeAttribute("aria-pressed");
  turn.button.textContent="Hold to talk";
  const chips=turn.button.closest(".composer-wrap")?.querySelector(".recommendations");
  if(chips)chips.hidden=true;
}
function completeHold(turn){
  if(heldUtterance!==turn || !turn.released)return;
  const words=turn.final.trim();
  cancelHold();
  if(!words){
    turn.hint.textContent="No speech captured. Hold again or type.";
    return;
  }
  submitComposerMessage(words);
}
function beginHold(button,control){
  if(heldUtterance || composerTyping)return;
  const hint=button.closest(".composer-wrap").querySelector(".voice-hint");
  const turn={button,control,hint,final:"",released:false,started:false,ended:false};
  heldUtterance=turn;
  hint.textContent="";
  turn.timer=setTimeout(()=>{
    if(heldUtterance!==turn)return;
    const Engine=window.SpeechRecognition||window.webkitSpeechRecognition;
    if(!Engine || !("processLocally" in Engine.prototype)){
      setComposerMode(true,"On-device dictation is unavailable. Type your message.");
      return;
    }
    try{
      const engine=new Engine();
      turn.engine=engine;
      engine.processLocally=true;
      engine.lang="en-US";
      engine.continuous=true;
      engine.interimResults=true;
      engine.onstart=()=>{
        if(heldUtterance!==turn){try{engine.abort();}catch{}return;}
        turn.started=true;button.textContent="Listening…";button.dataset.active="true";button.setAttribute("aria-pressed","true");
      };
      engine.onresult=event=>{
        if(heldUtterance!==turn)return;
        const results=Array.from(event.results);
        const transcript=results.map(r=>r[0].transcript.trim()).join(" ").trim();
        turn.final=results.filter(r=>r.isFinal).map(r=>r[0].transcript.trim()).join(" ");
        if(transcript){button.textContent=transcript;button.scrollLeft=button.scrollWidth;showCompletions(transcript);}
      };
      engine.onerror=event=>{
        if(heldUtterance!==turn)return;
        const text=event.error==="not-allowed"?"Microphone access was denied. Type your message.":"On-device dictation is unavailable. Type your message.";
        setComposerMode(true,text);
      };
      engine.onend=()=>{
        if(heldUtterance!==turn)return;
        turn.ended=true;
        if(turn.released)completeHold(turn);
        else button.textContent=turn.final||"Release to finish";
      };
      button.textContent="Starting microphone…";engine.start();
    }catch{setComposerMode(true,"On-device dictation is unavailable. Type your message.");}
  },160);
}
function releaseHold(){
  const turn=heldUtterance;
  if(!turn || turn.released)return;
  if(!turn.started){cancelHold();return;}
  turn.released=true;
  if(turn.ended){completeHold(turn);return;}
  try{
    turn.timer=setTimeout(()=>completeHold(turn),1200);
    turn.engine.stop();
  }catch{cancelHold();}
}
document.addEventListener("pointerdown",event=>{
  const button=event.target.closest(".hold-target");
  if(!button || !event.isPrimary || event.button!==0)return;
  event.preventDefault();
  button.focus({preventScroll:true});button.setPointerCapture(event.pointerId);
  beginHold(button,event.pointerId);
});
document.addEventListener("pointerup",event=>{
  const turn=heldUtterance;
  if(!turn || turn.control!==event.pointerId)return;
  const r=turn.button.getBoundingClientRect();
  if(event.clientX<r.left || event.clientX>r.right || event.clientY<r.top || event.clientY>r.bottom)cancelHold();
  else releaseHold();
});
document.addEventListener("pointercancel",event=>{if(heldUtterance?.control===event.pointerId)cancelHold();});
document.addEventListener("lostpointercapture",event=>{if(heldUtterance?.control===event.pointerId && !heldUtterance.released)cancelHold();});
document.addEventListener("contextmenu",event=>{if(event.target.closest(".hold-target"))event.preventDefault();});
document.addEventListener("keydown",event=>{
  if(event.key==="Escape" && heldUtterance){event.preventDefault();cancelHold();return;}
  if(!event.target.closest(".hold-target") || ![" ","Enter"].includes(event.key))return;
  event.preventDefault();if(!event.repeat)beginHold(event.target,event.code);
});
document.addEventListener("keyup",event=>{
  if(heldUtterance?.control===event.code){event.preventDefault();releaseHold();}
});
document.addEventListener("focusout",event=>{if(event.target===heldUtterance?.button)cancelHold();});
window.addEventListener("blur",cancelHold);
