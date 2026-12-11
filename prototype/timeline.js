// Store each new message independently so an older app tab cannot overwrite it.
const timeline = (() => {
  const prefix = "agentbaby-timeline-v1/";
  const memory = new Map();
  let lastTime = 0;
  const samples = {
    bottle: ["Bottle feed", "It’s time for my reminder."],
    sleep: ["Sleep reminder", "It’s time for my reminder."],
    handoff: ["Caregiver handoff", "My handoff is ready to review."],
    timer: ["Timer reminder", "It’s time to check my timer."],
    reminder: ["Routine reminder", "It’s time for my reminder."]
  };
  function append(message, key = globalThis.crypto?.randomUUID?.() || Date.now()+"-"+Math.random().toString(36).slice(2)) {
    const storageKey = prefix + key;
    if (memory.has(storageKey)) return;
    lastTime = Math.max(lastTime + 0.001, performance.timeOrigin + performance.now());
    const entry = {time: lastTime, ...message};
    try {
      if (localStorage.getItem(storageKey)) return;
      localStorage.setItem(storageKey, JSON.stringify(entry));
    } catch {}
    memory.set(storageKey, entry);
  }
  function entries() {
    const rows = new Map(memory);
    try {
      for (const key of Object.keys(localStorage)) {
        if (key.startsWith(prefix)) rows.set(key, JSON.parse(localStorage.getItem(key)));
      }
    } catch {}
    return [...rows.values()].sort((a, b) => a.time - b.time);
  }
  function delivery({kind, id, reminder, time}) {
    if (!Object.hasOwn(samples, kind)) return;
    append({role: "notification", text: samples[kind][1], label: "Open " + samples[kind][0].toLowerCase(),
      action: "open-notice", kind, id, reminder, time}, "notice/" + id);
  }
  function clear(){
    for(const key of Object.keys(localStorage))if(key.startsWith(prefix))localStorage.removeItem(key);
    memory.clear();
  }
  return {append, entries, delivery, samples, clear};
})();
