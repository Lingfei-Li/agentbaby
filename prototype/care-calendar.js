// Calendar days follow the caregiver's local timezone, including clock changes.
const calendarView={anchor:null,span:"Day",category:"All",compact:false};
let selectedHandoff="";
function calendarDate(value,offset=0){
  const date=new Date(value);
  date.setHours(0,0,0,0);
  date.setDate(date.getDate()+offset);
  return date.getTime();
}
function rememberHandoff(source){
  const handoffs=db.handoffs??=[];
  let record=source && handoffs.find(h=>h.source===source);
  if(!record){
    const entries=Object.keys(labels).map(k=>ordered(db.events).find(e=>e.category===k)).filter(Boolean);
    record={id:uid(),category:"handoff",source,at:now(),caregiver:demoCaregiver,entries:structuredClone(entries),
      routine:db.memoryEnabled && householdMemory()?.text || "",timer:db.timer?.at || demoTimer,
      activity:demoUpdate,checkIns:structuredClone(activeReminders())};
    handoffs.push(record);
    persist();
  }
  return record;
}
function handoffToTimeline(source){
  const record=rememberHandoff(source);
  calendarView.anchor=record.at;
  calendarView.category="All";
  calendarDataControl.value="saved";
  selectedHandoff=record.id;
  route("timeline");
  screen.querySelector('[data-do="handoff-detail"][data-id="'+CSS.escape(record.id)+'"]')?.focus();
}
function snapshotSections(h){
  const sections=[["Shared care",[h.activity,h.timer?"Sleep timer started "+timeLabel(h.timer):"No running sleep timer"]]];
  for(const [category,label] of Object.entries(labels)){
    const e=h.entries.find(item=>item.category===category);
    sections.push([label,e?[e.kind,timeLabel(e.at),e.end?"Ended "+timeLabel(e.end):"",eventNote(e),e.note,e.caregiver].filter(Boolean):["Nothing recorded"]]);
  }
  if(h.routine)sections.push(["Saved routine",[h.routine]]);
  sections.push(["Scheduled reminders",h.checkIns.length?h.checkIns.map(r=>r.title+" · "+timeLabel(r.at)):["None scheduled"]]);
  return sections;
}
function snapshotPage(){
  const h=db.handoffs?.find(item=>item.id===selectedHandoff);
  if(!h)return empty("Handoff unavailable","Return to Timeline to choose another handoff.");
  const feed=h.entries.find(e=>e.category==="feed");
  const next=[...h.checkIns].sort((a,b)=>a.at-b.at)[0];
  const fact=(label,value,detail="")=>'<div><dt>'+esc(label)+'</dt><dd><strong>'+esc(value)+'</strong>'+(detail?'<span>'+esc(detail)+'</span>':'')+'</dd></div>';
  const overview='<dl class="handoff-overview" aria-label="Care at handoff">'+
    fact("Last recorded feed",feed?eventNote(feed)||eventName(feed):"No feed recorded",feed?[eventName(feed),timeLabel(feed.at),feed.caregiver].filter(Boolean).join(" · "):"")+
    fact("Sleep timer",h.timer?"Running since "+timeLabel(h.timer):"No running sleep timer")+
    fact("Next agreed reminder",next?next.title:"None scheduled",next?timeLabel(next.at):"")+'</dl>';
  const details=snapshotSections(h).filter(([name])=>name!==labels.feed && name!=="Shared care" && name!=="Scheduled reminders");
  if(h.checkIns.length>1)details.push(["All agreed reminders",h.checkIns.map(r=>r.title+" · "+timeLabel(r.at))]);
  if(feed?.note)details.unshift(["Feed note",[feed.note]]);
  return title("Caregiver handoff","Saved snapshot · "+day(h.at)+" · "+clock(h.at)+" · "+h.caregiver)+overview+
    '<p class="micro">This snapshot keeps the details recorded at handoff.</p>'+details.map(([name,values])=>
    '<section class="card"><h3>'+esc(name)+'</h3><p>'+values.map(esc).join(" · ")+'</p></section>').join("")+
    '<section class="card"><h3>Shared care</h3><p>'+esc(h.activity)+'</p></section><div class="actions">'+
    button("Copy handoff","copy")+button("Create reminder","add-reminder",{kind:"outline"})+'</div>'+sharedCareDemo();
}
const calendarLabels={All:"All events",feed:"Feeds",sleep:"Sleep",diaper:"Diapers",handoff:"Handoffs",checkin:"Reminders",suggestion:"Suggestions"};
const quickCalendarFilters=["feed","sleep","diaper"];
function calendarFilterControls(active){
  const chips=quickCalendarFilters.map(category=>'<button type="button" class="cal-chip" data-do="cal-quick-filter" data-id="'+category+
    '" aria-pressed="'+(active===category)+'">'+calendarLabels[category]+'</button>').join("");
  const options=["All","handoff","checkin","suggestion"].map(category=>'<option value="'+category+'"'+(active===category && category!=="All"?' selected':'')+'>'+
    calendarLabels[category]+'</option>').join("");
  return '<div class="cal-filters" role="group" aria-label="Filter calendar events">'+chips+
    '<select id="cal-more-filter" aria-label="More event filters" class="'+(["handoff","checkin","suggestion"].includes(active)?"active":"")+'">'+
    '<option value="" disabled'+(active==="All"||quickCalendarFilters.includes(active)?' selected':'')+'>More</option>'+options+'</select></div>';
}
function nightBandStyle(date,end){
  const position=hour=>(new Date(date).setHours(hour)-date)/(end-date)*100;
  return ' style="--day-start:'+position(6)+'%;--day-end:'+position(18)+'%"';
}
function calendarNowMarker(date,axis){
  return '<span class="calendar-now '+axis+'" data-now-date="'+date+'" hidden><time></time></span>';
}
function calendarRelativeTime(at,current=now()){
  if(at>current)return countdown(at,current);
  const minutes=Math.floor((current-at)/60000);
  if(!minutes)return "just now";
  const hours=Math.floor(minutes/60),rest=minutes%60;
  const parts=[];
  if(hours)parts.push(hours+(hours===1?" hour":" hours"));
  if(rest)parts.push(rest+(rest===1?" minute":" minutes"));
  return parts.join(" ")+" ago";
}
function calendarRelativeMarkup(at){
  return '<span class="calendar-relative" data-relative-at="'+at+'">'+esc(calendarRelativeTime(at))+'</span>';
}
function refreshCalendarNow(){
  const current=now(),today=calendarDate(current);
  for(const label of screen.querySelectorAll("[data-relative-at]")){
    const relative=calendarRelativeTime(Number(label.dataset.relativeAt),current);
    if(label.matches("button")){
      const text=label.dataset.eventLabel+" · "+relative;
      label.title=text;
      label.setAttribute("aria-label",text);
    }else label.textContent=relative;
  }
  for(const label of screen.querySelectorAll("[data-reminder-countdown]"))label.textContent=countdown(Number(label.dataset.reminderCountdown),current);
  for(const marker of screen.querySelectorAll("[data-now-date]")){
    marker.hidden=Number(marker.dataset.nowDate)!==today;
    if(marker.hidden)continue;
    const progress=(current-today)/(calendarDate(today,1)-today);
    marker.style.setProperty("--now-position",progress*100+"%");
    const time=marker.querySelector("time");
    time.textContent=clock(current);
    time.dateTime=new Date(current).toISOString();
    time.setAttribute("aria-label","Current time "+clock(current));
  }
}
function calendarBell(){
  return '<svg class="calendar-bell" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 0 0-12 0c0 8-3 8-3 10h18c0-2-3-2-3-10M10 21h4"/></svg>';
}
function calendarDay(date,events){
  const end=calendarDate(date,1);
  const visible=events.filter(e=>e.at<end && (e.at>=date || e.end>date));
  const band=nightBandStyle(date,end);
  const rows=visible.map((e,index)=>{
    const left=Math.max(0,(e.at-date)/(end-date)*100);
    const width=Math.max(0,(Math.min(end,e.end||e.at)-Math.max(date,e.at))/(end-date)*100);
    const {name,action,detail}=eventDisplay(e);
    return '<button class="cal-event" type="button" data-do="'+action+'" data-id="'+esc(e.id)+'"><span><b>'+(e.category==="checkin"?calendarBell():"")+esc(name)+'</b> · '+esc(clock(e.at))+' · '+calendarRelativeMarkup(e.at)+(detail?' <small>'+esc(detail)+'</small>':'')+'</span><span class="cal-track" '+band+'>'+(index===0?calendarNowMarker(date,"across"):"")+'<i class="cal-'+e.category+'" style="left:min('+left+'%,calc(100% - 6px));width:'+width+'%"></i></span></button>';
  }).join("");
  return '<section class="cal-day"><h2>'+esc(new Date(date).toLocaleDateString(undefined,{weekday:"short",month:"short",day:"numeric"}))+'</h2>'+(rows||'<p class="micro">No events</p><div class="cal-track"'+band+'>'+calendarNowMarker(date,"across")+'</div>')+'</section>';
}
function compactCalendarDay(date,events){
  const end=calendarDate(date,1);
  const visible=events.filter(e=>e.at<end && (e.at>=date || e.end>date));
  const markers=visible.map(e=>{
    const from=Math.max(date,e.at);
    const to=Math.min(end,e.end||e.at);
    const position=(from-date)/(end-date)*100;
    const duration=(to-from)/(end-date)*100;
    const {name,action,detail}=eventDisplay(e);
    const label=[name,day(e.at)+" "+clock(e.at),e.end?"until "+day(e.end)+" "+clock(e.end):"",detail].filter(Boolean).join(" · ");
    const style="--position:"+position+"%;--length:"+duration+"%";
    return '<button type="button" class="week-mark block-'+esc(e.category)+(duration?" interval":" point")+'" data-do="'+action+'" data-id="'+esc(e.id)+'" style="'+style+'" data-relative-at="'+e.at+'" data-event-label="'+esc(label)+'" aria-label="'+esc(label)+'" title="'+esc(label)+'">'+(e.category==="checkin"?calendarBell():"")+'</button>';
  }).join("");
  const d=new Date(date);
  const label=d.toLocaleDateString(undefined,{weekday:"long",month:"short",day:"numeric"});
  return '<div class="week-lane"><button class="week-day" data-do="cal-open-day" data-id="'+date+'" aria-label="'+esc("Open "+label)+'"><strong>'+esc(d.toLocaleDateString(undefined,{weekday:"short"}))+'</strong><span>'+d.getDate()+'</span></button>'+
    '<div class="week-bar" role="group" aria-label="'+esc(label)+'"'+nightBandStyle(date,end)+'>'+calendarNowMarker(date,"across")+markers+'</div></div>';
}
function sampleCalendarEvents(){
  const events=[];
  const milk=(amount,detail)=>({category:"feed",kind:"Bottle",amount,unit:"mL",detail});
  const nursing=side=>({category:"feed",kind:"Nursing",detail:side});
  const diaper=kind=>({category:"diaper",kind});
  const sleep=(until,kind="Nap")=>({category:"sleep",kind,until});
  const handoff=(caregiver,note)=>({category:"handoff",caregiver,note});
  const reminder=title=>({category:"checkin",title});
  // Each row follows a different day across the last seven local dates.
  const week=[
    [["06:45",milk(65,"Expressed milk")],["07:08",diaper("Wet")],["08:10",sleep("09:28")],["11:15",nursing("Left")],["14:38",diaper("Dirty")],["19:05",handoff("Alex","Sam is taking the evening shift. The spare bottles are in the fridge.")]],
    [["02:18",milk(60,"Formula")],["06:52",diaper("Both")],["08:35",sleep("09:23")],["10:10",milk(75,"Expressed milk")],["13:40",sleep("15:02")],["17:25",reminder("Pack milk for tomorrow")]],
    [["07:12",nursing("Right")],["07:35",diaper("Wet")],["09:02",sleep("10:20")],["12:18",milk(80,"Expressed milk")],["15:06",diaper("Dirty")],["18:55",handoff("Sam","Alex is on overnight care. The afternoon bottle was expressed milk.")]],
    [["05:46",milk(70,"Formula")],["06:05",diaper("Wet")],["08:42",sleep("09:17")],["10:25",nursing("Left then right")],["13:52",diaper("Both")],["20:18",diaper("Wet")]],
    [["02:20",milk(55,"Expressed milk")],["02:42",diaper("Wet")],["07:30",nursing("Right")],["10:08",sleep("11:34")],["15:12",milk(75,"Formula")],["18:20",reminder("Restock the changing bag")]],
    [["06:38",diaper("Dirty")],["06:50",milk(70,"Expressed milk")],["08:54",sleep("10:06")],["12:03",nursing("Left")],["14:24",sleep("15:10")],["18:43",handoff("Alex","Sam has the evening shift. The changing bag is packed.")]],
    [["08:10",milk(65,"Expressed milk")],["08:45",diaper("Wet")],["09:15",sleep("10:40")],["11:15",reminder("Bottle reminder")],["11:26",milk(80,"Formula")],["12:08",diaper("Both")],["13:05",sleep("13:52")],["15:37",nursing("Right")],["17:50",diaper("Dirty")],["19:00",handoff("Sam","Alex is taking over. My last feed was nursing on the right.")]]
  ];
  const nights=[
    [["00:10","03:30"],["03:55","06:31"],["19:48","23:11"],["23:42","02:07"]],
    [["02:48","06:32"],["19:29","22:16"],["22:48","02:22"]],
    [["03:02","06:38"],["20:22","23:33"],["23:58","04:55"]],
    [["06:18","08:02"],["19:30","22:21"],["22:48","02:12"]],
    [["03:04","07:10"],["19:57","23:20"],["23:46","03:51"]],
    [["04:27","06:22"],["19:24","22:42"],["23:18","03:12"]],
    [["03:51","07:35"],["19:56","23:24"],["23:56","03:39"]]
  ];
  const extraNaps=[
    [["12:02","13:33"],["16:05","16:48"]],
    [["16:13","16:48"]],
    [["13:00","14:34"],["16:09","16:44"]],
    [["11:18","12:44"],["15:40","16:33"]],
    [["12:50","14:05"],["16:51","17:36"]],
    [["11:06","11:37"]],
    [["16:20","17:04"]]
  ];
  week.forEach((entries,index)=>{
    const midnight=calendarDate(now(),index-6);
    const at=(time,offset=0)=>{
      const d=new Date(calendarDate(midnight,offset));
      const [hour,minute]=time.split(":").map(Number);
      return d.setHours(hour,minute,0,0);
    };
    const schedule=[...entries,
      ...nights[index].map(([start,end])=>[start,sleep(end,"Night sleep")]),
      ...extraNaps[index].map(([start,end])=>[start,sleep(end)])];
    for(const [time,{until,...fields}] of schedule){
      const start=at(time);
      const end=until?at(until,until<time?1:0):undefined;
      events.push({...fields,at:start,end,id:"sample-"+start+"-"+fields.category,sample:true});
    }
  });
  // Keep a future reminder available in the default preview even after today's samples pass.
  const tomorrow=new Date(calendarDate(now(),1)).setHours(8,30,0,0);
  events.push({...reminder("Pack a bottle for the morning"),id:"sample-upcoming-bottle",at:tomorrow,sample:true});
  const proposal=sampleProposal??={id:"sample-care-suggestion",category:"suggestion",title:"Pack my changing bag",at:now()+45*60000,sample:true};
  const decision=sampleSuggestionDecisions.get(proposal.id);
  if(decision){
    if(decision.category==="checkin")events.push(decision);
  }else events.push(proposal);
  return events;
}
let sampleProposal;
const sampleSuggestionDecisions=new Map();
function pendingSuggestions(){
  return (db.calendarSuggestions||[]).filter(event=>!event.decision);
}
function proposeCareSuggestion(){
  const latest=ordered(db.events)[0];
  const source=calendarDate(now())+"/"+(latest?.id||"care");
  const title=({feed:"Review my last feed",sleep:"Review my last nap",diaper:"Restock my changing bag"})[latest?.category]||"Review my care log";
  const suggestions=db.calendarSuggestions??=[];
  const previous=suggestions.find(event=>event.source===source);
  if(previous?.decision){say("We already decided about that suggestion.");return;}
  const proposal=previous||{id:uid(),category:"suggestion",title,at:now()+30*60000,source};
  if(!previous)suggestions.push(proposal);
  say("I can put “"+title+"” on my timeline for "+timeLabel(proposal.at)+". It’s a suggestion until you accept it.","cal-suggestion","Review suggestion",proposal.id);
}
function suggestionDetails(id){
  const proposal=pendingSuggestions().find(event=>event.id===id)||sampleCalendarEvents().find(event=>event.id===id && event.category==="suggestion");
  if(!proposal)return;
  const dialog=document.querySelector("#calendar-suggestion");
  dialog.dataset.id=id;
  dialog.querySelector("h2").textContent=proposal.title;
  dialog.querySelector("p").textContent=(proposal.sample?"Sample suggestion · ":"Suggested by Pip · ")+timeLabel(proposal.at);
  dialog.querySelector('[value="accept"]').disabled=proposal.at<=now();
  dialog.showModal();
}
function resolveSuggestion(id,decision){
  const real=pendingSuggestions().find(event=>event.id===id);
  if(!real && sampleSuggestionDecisions.has(id))return false;
  const proposal=real||sampleCalendarEvents().find(event=>event.id===id && event.category==="suggestion");
  if(!proposal || (decision==="accept" && proposal.at<=now()))return false;
  if(real){
    real.decision=decision;
    if(decision==="accept" && !db.reminders.some(r=>r.id===id)){
      db.reminders.push({id,title:real.title,at:real.at,status:"active",notify:false});
    }
    persist();
  }else{
    sampleSuggestionDecisions.set(id,{...proposal,category:decision==="accept"?"checkin":"declined"});
  }
  return proposal;
}
function eventDisplay(e){
  return {
    name:e.category==="handoff"?"Caregiver handoff":/^(checkin|suggestion)$/.test(e.category)?e.title:e.category==="sleep"?e.kind||"Sleep":eventName(e),
    action:e.category==="suggestion"?"cal-suggestion":e.sample?"cal-sample":e.category==="handoff"?"handoff-detail":e.category==="checkin"?"reminder-detail":"edit-event",
    detail:e.category==="handoff"?e.caregiver:e.category==="checkin"?"Scheduled":e.category==="suggestion"?"Tentative":eventNote(e)
  };
}
function verticalDay(date,events,compact){
  const end=calendarDate(date,1),hour=3600000,step=compact?72:100;
  const height=(end-date)/hour*step;
  const visible=events.filter(e=>e.at<end && (e.at>=date || e.end>date));
  const ticks=[];
  for(let at=date;at<end;at+=hour){
    ticks.push('<div class="hour-tick" style="top:'+((at-date)/hour*step)+'px"><span>'+esc(clock(at))+'</span></div>');
  }
  const blocks=[];
  let group=[],laneEnds=[];
  function flush(){
    for(const {e,y,h,lane} of group){
      const {name,action,detail}=eventDisplay(e);
      const duration=clock(e.at)+(e.end?" – "+clock(e.end):"");
      const label=[name,detail,duration].filter(Boolean).join(" · ");
      blocks.push('<button type="button" class="day-block block-'+e.category+'" data-do="'+action+'" data-id="'+esc(e.id)+'" style="top:'+y+'px;height:'+h+'px;left:'+lane/laneEnds.length*100+'%;width:calc('+100/laneEnds.length+'% - 3px)" data-relative-at="'+e.at+'" data-event-label="'+esc(label)+'" aria-label="'+esc(label)+'" title="'+esc(label)+'">'+
        '<strong>'+(e.category==="checkin"?calendarBell():"")+esc(name)+'</strong>'+
        '<small><time datetime="'+new Date(e.at).toISOString()+'">'+esc(clock(e.at))+'</time>'+
        '<span class="day-extra">'+(e.end?' – '+esc(clock(e.end)):'')+(detail?' · '+esc(detail):'')+'</span></small></button>');
    }
    group=[];laneEnds=[];
  }
  for(const e of visible){
    const y=Math.min(height-48,Math.max(0,(e.at-date)/hour*step));
    const h=Math.min(height-y,Math.max(48,(Math.min(e.end||e.at,end)-Math.max(e.at,date))/hour*step));
    if(group.length && laneEnds.every(bottom=>bottom<=y))flush();
    let lane=laneEnds.findIndex(bottom=>bottom<=y);
    if(lane<0)lane=laneEnds.length;
    laneEnds[lane]=y+h;group.push({e,y,h,lane});
  }
  flush();
  const morning=new Date(date).setHours(7,0,0,0);
  const morningCare=visible.find(e=>e.sample && e.at>=morning && ["feed","diaper"].includes(e.category));
  const focus=morningCare && calendarView.category==="All"?morningCare.at:
    visible.length?Math.max(date,visible[0].at):calendarDate(now())===date?now():morning;
  const emptyMessage=visible.length?"":'<p class="day-empty">No events for this day.</p>';
  const start=Math.max(0,(focus-date)/hour*step-step/2);
  return {emptyMessage,start,html:'<div class="day-grid" style="height:'+height+'px">'+ticks.join("")+'<div class="day-blocks">'+calendarNowMarker(date,"down")+blocks.join("")+'</div></div>'};
}
function timelineReminderCards(mode,samples){
  if(mode==="empty")return "";
  const scheduled=activeReminders().filter(reminder=>reminder.at>=now());
  const upcoming=(scheduled.length?scheduled:samples.filter(event=>event.category==="checkin" && event.at>=now()))
    .slice(0,3);
  if(!upcoming.length)return "";
  const cards=upcoming.map(reminder=>
    '<button type="button" class="timeline-reminder" data-do="'+(reminder.sample?"cal-sample":"timeline-reminder")+'" data-id="'+esc(reminder.id)+'">'+
    '<span class="reminder-kicker">'+calendarBell()+'<strong>Next up</strong> <span data-reminder-countdown="'+reminder.at+'">'+esc(countdown(reminder.at))+'</span></span>'+
    '<strong class="reminder-title">'+esc(reminder.title)+'</strong><time datetime="'+new Date(reminder.at).toISOString()+'">'+esc(timeLabel(reminder.at))+'</time></button>');
  return '<section class="timeline-reminders" aria-label="Upcoming reminders" tabindex="0">'+cards.join("")+'</section>';
}
function careTimeline(){
  const c=calendarView, dayMode=c.span==="Day",date=calendarDate(c.anchor??now());
  const start=dayMode?date:calendarDate(date,-((new Date(date).getDay()+6)%7));
  const days=dayMode?1:7,end=calendarDate(start,days);
  const reminders=activeReminders().map(r=>({...r,category:"checkin"}));
  const saved=[...db.events,...(db.handoffs||[]),...reminders];
  const mode=calendarDataControl.value;
  const mock=mode==="mock";
  const samples=mock?sampleCalendarEvents():[];
  const acceptedIDs=new Set((db.calendarSuggestions||[]).filter(event=>event.decision==="accept").map(event=>event.id));
  const rows=mock?[...samples,...reminders.filter(r=>acceptedIDs.has(r.id))]:saved;
  const candidates=mode==="empty"?[]:[...rows,...pendingSuggestions()];
  const events=candidates
    .filter(e=>c.category==="All" || e.category===c.category).sort((a,b)=>a.at-b.at);
  const dateText=dayMode ? new Intl.DateTimeFormat(undefined,{weekday:"short",month:"long",day:"numeric"}).format(date)
    : new Intl.DateTimeFormat(undefined,{month:"short",day:"numeric"}).formatRange(start,end-1);
  const isCurrent=start<=now() && now()<end;
  const displaySwitch=(id,label,checked)=>'<label class="cal-toggle"><input id="'+id+'" type="checkbox" '+(checked?'checked':'')+'><span>'+label+'</span></label>';
  const periodButtons=["Day","Week"].map(v=>'<button type="button" data-do="cal-span" data-id="'+v+'" aria-pressed="'+(c.span===v)+'">'+v+'</button>').join("");
  const toolbar='<div class="cal-controls"><div class="cal-switch" role="group" aria-label="Calendar view">'+periodButtons+'</div>'+
    '<div class="cal-options">'+displaySwitch("cal-compact","Compact",c.compact)+'</div>'+calendarFilterControls(c.category)+'</div>';
  const period='<div class="cal-period"><div class="cal-date"><h1>'+esc(dateText)+'</h1>'+
    '</div><div class="cal-navigation">'+
    (!isCurrent?button("Today","cal-today",{kind:"quiet"}):'')+
    ib("Previous "+c.span,"cal-prev","arrow_back")+ib("Next "+c.span,"cal-next","arrow_forward")+'</div></div>';
  const dayGrid=dayMode?verticalDay(date,events,c.compact):null;
  const weekRow=c.compact?compactCalendarDay:calendarDay;
  const content=dayMode?dayGrid.html:
    '<div class="cal-axis"><span>00</span><span>06</span><span>12</span><span>18</span><span>24</span></div>'+
    Array.from({length:days},(_,i)=>weekRow(calendarDate(start,i),events)).join("");
  const key=c.compact && !dayMode && events.some(e=>e.at<end && (e.end||e.at)>=start)?
    '<ul class="week-key" aria-label="Event colors">'+Object.entries(calendarLabels)
      .filter(([category])=>category!=="All" && (c.category==="All" || c.category===category))
      .map(([category,label])=>'<li class="block-'+category+'">'+label+'</li>').join("")+'</ul>':"";
  const calendarClass=["calendar",dayMode?"day-scroll":"week-scroll",c.compact?"compact":""].join(" ");
  return '<div class="timeline-toolbar">'+toolbar+period+(dayGrid?.emptyMessage||"")+'</div>'+
    '<section class="'+calendarClass+'" tabindex="0" aria-label="'+(dayMode?"Hourly":"Weekly")+' calendar"'+
    (dayMode?' data-start="'+dayGrid.start+'"':"")+'>'+content+key+'</section>'+timelineReminderCards(mode,samples);
}
