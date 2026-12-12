// Recognition stays on-device. A separate local stream powers the optional volume display.
let composerTyping=false;
let heldUtterance=null;

function composerSwitchIcon(typing){
  const path=typing
    ? '<rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 10v2a7 7 0 0 0 14 0v-2M12 19v3"/>'
    : '<rect x="2" y="5" width="20" height="14" rx="3"/><path d="M6 9h1m3 0h1m3 0h1m3 0h.1M6 12h1m3 0h1m3 0h1m3 0h.1M8 15h8"/>';
  return '<svg aria-hidden="true" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-width="1.7">'+path+'</svg>';
}
function setComposerMode(typing,hint="",{focus=true}={}){
  cancelHold();
  composerTyping=typing;
  const form=document.querySelector('form[data-form="home-note"]');
  if(!form)return;
  const input=form.querySelector("#home-note"),hold=form.querySelector(".hold-target"),toggle=form.querySelector("[data-do=composer-mode]");
  input.value=homeNote;
  input.hidden=!typing;hold.hidden=typing;
  toggle.innerHTML=composerSwitchIcon(typing);
  toggle.setAttribute("aria-label",typing?"Switch to hold to talk":"Type a message");
  if(focus)(typing?input:hold).focus({preventScroll:true});
  form.parentElement.querySelector(".voice-hint").textContent=hint;
}
function showVoicePreview(turn){
  const thread=document.querySelector(".camera-thread");
  const preview=document.createElement("div");
  preview.className="chat-turn outgoing hold-preview";
  preview.setAttribute("role","group");
  preview.setAttribute("aria-label","Your voice message in progress");
  const bubble=document.createElement("div");
  bubble.className="message you";
  bubble.innerHTML='<span class="hold-meter-status" role="status">Listening…</span><canvas width="168" height="32" aria-hidden="true" hidden></canvas>';
  preview.append(bubble);
  if(thread)thread.append(preview);
  else{
    preview.classList.add("hold-preview-floating");
    document.querySelector(".phone").append(preview);
  }
  turn.preview=preview;
  turn.bubble=bubble;
  if(thread)scrollTrackToLatest();
  startHoldMeter(turn);
}
function stopHoldMeter(turn){
  cancelAnimationFrame(turn.meterFrame);
  turn.meterMedia?.getTracks().forEach(track=>track.stop());
  turn.meterContext?.close().catch(()=>{});
  turn.meterMedia=null;
  turn.meterContext=null;
}
async function startHoldMeter(turn){
  const Context=window.AudioContext||window.webkitAudioContext;
  if(!Context || !navigator.mediaDevices?.getUserMedia)return;
  try{
    const media=await navigator.mediaDevices.getUserMedia({audio:true,video:false});
    if(heldUtterance!==turn || turn.released || turn.ended || turn.meterComplete){
      media.getTracks().forEach(track=>track.stop());
      return;
    }
    turn.meterMedia=media;
    const context=new Context();
    turn.meterContext=context;
    await context.resume();
    if(heldUtterance!==turn || turn.released || turn.ended || turn.meterComplete)return;
    const analyser=context.createAnalyser();
    analyser.fftSize=256;
    context.createMediaStreamSource(media).connect(analyser);
    const wave=new Float32Array(analyser.fftSize);
    const levels=new Float32Array(28);
    const canvas=turn.bubble.querySelector("canvas");
    const drawing=canvas.getContext("2d");
    if(!drawing){stopHoldMeter(turn);return;}
    turn.bubble.querySelector(".hold-meter-status").hidden=true;
    canvas.hidden=false;
    const color=getComputedStyle(turn.bubble).color;
    function draw(){
      analyser.getFloatTimeDomainData(wave);
      const rms=Math.sqrt(wave.reduce((total,value)=>total+value*value,0)/wave.length);
      levels.copyWithin(0,1);
      levels[levels.length-1]=Math.min(1,rms*6);
      drawing.clearRect(0,0,canvas.width,canvas.height);
      drawing.fillStyle=color;
      levels.forEach((level,index)=>{
        const height=Math.max(2,level*30);
        drawing.fillRect(index*6,(canvas.height-height)/2,3,height);
      });
      turn.meterFrame=requestAnimationFrame(draw);
    }
    draw();
  }catch{
    stopHoldMeter(turn);
  }
}
function updateVoicePreview(turn,transcript){
  if(!turn.bubble || !transcript)return;
  turn.previewText=transcript;
  turn.meterComplete=true;
  stopHoldMeter(turn);
  turn.bubble.textContent=transcript;
  scrollTrackToLatest();
}
function recoverHoldToTyping(hint){
  const words=(heldUtterance?.previewText||heldUtterance?.final||"").trim();
  if(words)homeNote=[homeNote,words].filter(Boolean).join(" ").slice(0,320);
  setComposerMode(true,hint+(words?" Your words are kept below. Check them before sending.":""));
  showCompletions(homeNote);
}
function cancelHold(){
  const turn=heldUtterance;
  if(!turn)return;
  heldUtterance=null;
  clearTimeout(turn.timer);
  stopHoldMeter(turn);
  turn.preview?.remove();
  try{turn.engine?.abort();}catch{}
  turn.button.removeAttribute("data-active");
  turn.button.removeAttribute("aria-pressed");
  turn.label.textContent="Hold to talk";
  showCompletions(homeNote);
}
function completeHold(turn){
  if(heldUtterance!==turn || !turn.released)return;
  const words=turn.final.trim();
  cancelHold();
  if(words)submitComposerMessage(words);
}
function beginHold(button,control){
  if(heldUtterance || composerTyping)return;
  const hint=button.closest(".composer-wrap").querySelector(".voice-hint");
  const turn={button,label:button.querySelector(".hold-label"),control,hint,final:"",released:false,started:false,ended:false};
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
        turn.started=true;
        turn.label.textContent="Listening…";
        button.dataset.active="true";
        button.setAttribute("aria-pressed","true");
        showVoicePreview(turn);
      };
      engine.onresult=event=>{
        if(heldUtterance!==turn)return;
        const results=Array.from(event.results);
        const transcript=results.map(r=>r[0].transcript.trim()).join(" ").trim();
        turn.final=results.filter(r=>r.isFinal).map(r=>r[0].transcript.trim()).join(" ");
        if(transcript){updateVoicePreview(turn,transcript);showCompletions(transcript);}
      };
      engine.onerror=event=>{
        if(heldUtterance!==turn)return;
        if(event.error==="no-speech"){cancelHold();return;}
        const text=event.error==="not-allowed"?"Microphone access was denied. Type your message.":"On-device dictation is unavailable. Type your message.";
        recoverHoldToTyping(text);
      };
      engine.onend=()=>{
        if(heldUtterance!==turn)return;
        turn.ended=true;
        stopHoldMeter(turn);
        if(turn.released)completeHold(turn);
        else turn.label.textContent=turn.final?"Release to send":"Release to finish";
      };
      turn.label.textContent="Starting microphone…";engine.start();
    }catch{setComposerMode(true,"On-device dictation is unavailable. Type your message.");}
  },160);
}
function releaseHold(){
  const turn=heldUtterance;
  if(!turn || turn.released)return;
  if(!turn.started){cancelHold();return;}
  turn.released=true;
  stopHoldMeter(turn);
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
  const target=document.elementFromPoint(event.clientX,event.clientY)?.closest(".hold-target");
  if(target===turn.button)releaseHold();
  else cancelHold();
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
