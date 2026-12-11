// Journal changes by record ID so editing a message leaves unrelated care intact.
const messageCollections=["events","memory","reminders","handoffs","chatDrafts"];
const messageFields=["conversationLog","lastChatEvent","timer","ignoredMemory"];
function messageState(){
  return structuredClone(Object.fromEntries([...messageCollections,...messageFields].map(key=>[key,db[key]])));
}
const sameMessageValue=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
function messageItems(state,key){
  return key==="chatDrafts"?state[key]||{}:Object.fromEntries((state[key]||[]).map(entry=>[entry.id,entry]));
}
function journalMessage(turn){
  const after=messageState();
  const changes=[];
  for(const key of messageCollections){
    const beforeItems=messageItems(turn.before,key),afterItems=messageItems(after,key);
    for(const id of new Set([...Object.keys(beforeItems),...Object.keys(afterItems)])){
      if(!sameMessageValue(beforeItems[id],afterItems[id]))changes.push({key,id,before:beforeItems[id],after:afterItems[id]});
    }
  }
  for(const key of messageFields){
    if(!sameMessageValue(turn.before[key],after[key]))changes.push({key,before:turn.before[key],after:after[key]});
  }
  const journal=(db.messageActions??={});
  journal[turn.id]=[...(journal[turn.id]||[]),...changes];
  persist();
}
function runMessageTurn(text,id=uid(),at=now(),editing=false,undoId){
  const turn={id,at,before:messageState(),editing};
  messageTurn=turn;
  try{sendChatMessage(text,undoId);}
  finally{messageTurn=null;journalMessage(turn);}
}
function appendUserMessage(text){
  if(messageTurn?.editing)return;
  timeline.append({role:"you",text,messageId:messageTurn?.id,submittedAt:messageTurn?.at});
}
function rollbackMessage(id){
  const state=messageState();
  for(const change of [...(db.messageActions?.[id]||[])].reverse()){
    const {key,id:recordId,before,after}=change;
    if(recordId){
      const items=messageItems(state,key);
      if(!sameMessageValue(items[recordId],after)){
        // A confirmed draft consumes its pending action; the later journal entries restore it first.
        if(key==="chatDrafts" && items[recordId]===undefined)continue;
        return false;
      }
      if(before===undefined)delete items[recordId];else items[recordId]=before;
      state[key]=key==="chatDrafts"?items:Object.values(items);
    }else{
      if(!sameMessageValue(state[key],after)){
        if(key==="lastChatEvent" || key==="ignoredMemory")continue;
        return false;
      }
      state[key]=before;
    }
  }
  Object.assign(db,state);
  delete db.messageActions[id];
  return true;
}

const messageDialog=document.querySelector("#edit-message");
const revisedMessage=messageDialog.querySelector("[name=revised]");
const messageMenu=document.querySelector("#message-menu");
let selectedMessage=null;
let press=null;
function messageForBubble(bubble){
  return timeline.entries()[Number(bubble.dataset.messageIndex)];
}
function openMessageMenu(bubble){
  selectedMessage=messageForBubble(bubble);
  if(!selectedMessage)return;
  messageMenu.querySelector('[data-message-action="edit"]').hidden=!selectedMessage.messageId;
  const rect=bubble.getBoundingClientRect();
  messageMenu.style.left=Math.max(8,Math.min(rect.right-152,innerWidth-160))+"px";
  messageMenu.style.top=Math.max(8,Math.min(rect.bottom+4,innerHeight-110))+"px";
  if(!messageMenu.matches(":popover-open"))messageMenu.showPopover();
  messageMenu.querySelector("button").focus({preventScroll:true});
}
screen.addEventListener("contextmenu",event=>{
  const bubble=event.target.closest("[data-message-index]");
  if(bubble){event.preventDefault();openMessageMenu(bubble);}
});
screen.addEventListener("pointerdown",event=>{
  const bubble=event.target.closest("[data-message-index]");
  if(bubble && event.button===0)press={x:event.clientX,y:event.clientY,timer:setTimeout(()=>openMessageMenu(bubble),500)};
});
function cancelMessagePress(){clearTimeout(press?.timer);press=null;}
screen.addEventListener("pointermove",event=>{
  if(press && Math.hypot(event.clientX-press.x,event.clientY-press.y)>10)cancelMessagePress();
});
for(const event of ["pointerup","pointercancel","pointerleave"])screen.addEventListener(event,cancelMessagePress);
screen.addEventListener("keydown",event=>{
  const bubble=event.target.closest("[data-message-index]");
  if(bubble && (event.key==="ContextMenu" || event.key==="Enter" || (event.shiftKey && event.key==="F10"))){
    event.preventDefault();openMessageMenu(bubble);
  }
});
messageMenu.addEventListener("click",async event=>{
  const action=event.target.closest("[data-message-action]")?.dataset.messageAction;
  if(!action || !selectedMessage)return;
  const text=db.messageEdits?.[selectedMessage.messageId]??selectedMessage.text;
  messageMenu.hidePopover();
  if(action==="edit"){
    revisedMessage.value=text;
    messageDialog.querySelector("[role=alert]").textContent="";
    messageDialog.showModal();
  }else{
    try{await navigator.clipboard.writeText(text);changedWithoutRender("Message copied.");}
    catch{
      const field=document.createElement("textarea");
      field.value=text;document.body.append(field);field.select();
      const copied=document.execCommand("copy");field.remove();
      changedWithoutRender(copied?"Message copied.":"Couldn’t copy the message.");
    }
  }
});
messageDialog.addEventListener("submit",event=>{
  event.preventDefault();
  if(event.submitter?.value==="cancel"){messageDialog.close();return;}
  const text=revisedMessage.value.trim(),id=selectedMessage.messageId;
  if(!text)return;
  if(text===(db.messageEdits?.[id]??selectedMessage.text)){messageDialog.close();return;}
  if(!rollbackMessage(id)){
    messageDialog.querySelector("[role=alert]").textContent="This message’s record changed later. Edit the latest message or update the record in Timeline.";
    return;
  }
  (db.messageEdits??={})[id]=text;
  messageDialog.close();
  runMessageTurn(text,id,selectedMessage.submittedAt,true);
});
document.addEventListener("pointerdown",event=>{
  if(messageMenu.matches(":popover-open") && !messageMenu.contains(event.target))messageMenu.hidePopover();
});
messageMenu.addEventListener("keydown",event=>{
  if(event.key==="Escape"){
    messageMenu.hidePopover();
    const bubble=[...screen.querySelectorAll("[data-message-index]")].find(item=>messageForBubble(item)?.time===selectedMessage?.time);
    bubble?.focus({preventScroll:true});
  }
});
