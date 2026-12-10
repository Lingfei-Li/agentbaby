// Calendar days follow the caregiver's local timezone, including clock changes.
const calendarView={anchor:null,span:"Day",category:"All",compact:false,recommendations:true};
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
  sections.push(["Scheduled check-ins",h.checkIns.length?h.checkIns.map(r=>r.title+" · "+timeLabel(r.at)):["None scheduled"]]);
  return sections;
}
function snapshotPage(){
  const h=db.handoffs?.find(item=>item.id===selectedHandoff);
  if(!h)return empty("Handoff unavailable","Return to Timeline to choose another handoff.");
  return title("Caregiver handoff",day(h.at)+" · "+clock(h.at)+" · "+h.caregiver)+snapshotSections(h).map(([name,values])=>
    '<section class="card"><h3>'+esc(name)+'</h3><p>'+values.map(esc).join(" · ")+'</p></section>').join("")+
    button("Copy handoff","copy")+button("Create check-in","add-reminder",{kind:"outline"})+sharedCareDemo();
}
const calendarLabels={All:"All events",feed:"Feeds",sleep:"Sleep",diaper:"Diapers",handoff:"Handoffs",checkin:"Check-ins"};
function calendarDay(date,events){
  const end=calendarDate(date,1);
  const visible=events.filter(e=>e.at<end && (e.at>=date || e.end>date));
  const rows=visible.map(e=>{
    const left=Math.max(0,(e.at-date)/(end-date)*100);
    const width=Math.max(0,(Math.min(end,e.end||e.at)-Math.max(date,e.at))/(end-date)*100);
    const name=e.category==="handoff"?"Caregiver handoff":e.category==="checkin"?e.title:eventName(e);
    const action=e.category==="handoff"?"handoff-detail":e.category==="checkin"?"reminder-detail":"edit-event";
    const detail=e.category==="handoff"?e.caregiver:e.category==="checkin"?"Scheduled":eventNote(e);
    return '<button class="cal-event" type="button" data-do="'+action+'" data-id="'+esc(e.id)+'"><span><b>'+esc(name)+'</b> · '+esc(clock(e.at))+(detail?' <small>'+esc(detail)+'</small>':'')+'</span><span class="cal-track" aria-hidden="true"><i class="cal-'+e.category+'" style="left:min('+left+'%,calc(100% - 6px));width:'+width+'%"></i></span></button>';
  }).join("");
  return '<section class="cal-day"><h3>'+esc(new Date(date).toLocaleDateString(undefined,{weekday:"short",month:"short",day:"numeric"}))+'</h3>'+(rows||'<p class="micro">No events</p>')+'</section>';
}
function careTimeline(){
  const c=calendarView, dayMode=c.span==="Day",date=calendarDate(c.anchor??now());
  const start=dayMode?date:calendarDate(date,-((new Date(date).getDay()+6)%7));
  const days=dayMode?1:7,end=calendarDate(start,days);
  const events=[...db.events,...(db.handoffs||[]),...activeReminders().map(r=>({...r,category:"checkin"}))]
    .filter(e=>c.category==="All" || e.category===c.category).sort((a,b)=>a.at-b.at);
  const rec=c.recommendations && c.category==="All" && start<=now() && now()<end?nextCard():"";
  return '<div class="cal-controls"><div class="cal-switch">'+["Day","Week"].map(v=>'<button data-do="cal-span" data-id="'+v+'" aria-pressed="'+(c.span===v)+'">'+v+'</button>').join("")+'</div><select aria-label="Show event category" id="cal-filter">'+Object.entries(calendarLabels).map(([k,v])=>'<option value="'+k+'"'+(c.category===k?' selected':'')+'>'+v+'</option>').join("")+'</select><label><input type="checkbox" id="cal-recs" '+(c.recommendations?'checked':'')+'> Recommendations</label><label><input type="checkbox" id="cal-compact" '+(c.compact?'checked':'')+'> Compact</label></div>'+
    '<div class="cal-period">'+ib("Previous "+c.span,"cal-prev","arrow_back")+button("Today","cal-today",{kind:"quiet"})+ib("Next "+c.span,"cal-next","arrow_forward")+'</div>'+
    '<div class="calendar '+(c.compact?"compact":"")+'"><div class="cal-axis"><span>00</span><span>06</span><span>12</span><span>18</span><span>24</span></div>'+
    Array.from({length:days},(_,i)=>calendarDay(calendarDate(start,i),events)).join("")+'</div>'+rec+quiet("Schedule a check-in","add-reminder","add");
}
