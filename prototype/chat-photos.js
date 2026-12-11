// Photos stay on this device. Store resized pixels without the source file's metadata.
const chatPhotos = (() => {
  const phone = document.querySelector(".phone");
  const dialog = document.querySelector("#photo-picker");
  const picker = dialog.querySelector("input");
  const status = dialog.querySelector("[role=status]");
  let urls = [], index = 0, rotation, connection;
  function database(){
    if (!connection) connection = new Promise((resolve,reject)=>{
      const request=indexedDB.open("agentbaby-chat-photos",1);
      request.onupgradeneeded=()=>request.result.createObjectStore("photos",{autoIncrement:true});
      request.onsuccess=()=>resolve(request.result);
      request.onerror=()=>reject(request.error);
    });
    return connection;
  }
  async function access(mode, operation){
    const db=await database();
    return new Promise((resolve,reject)=>{
      const tx=db.transaction("photos",mode);
      const request=operation(tx.objectStore("photos"));
      tx.oncomplete=()=>resolve(request?.result);
      tx.onabort=()=>reject(tx.error);
    });
  }
  async function resize(file){
    const bitmap=await createImageBitmap(file);
    try {
      const scale=Math.min(1,1200/Math.max(bitmap.width,bitmap.height));
      const canvas=document.createElement("canvas");
      canvas.width=Math.max(1,Math.round(bitmap.width*scale));
      canvas.height=Math.max(1,Math.round(bitmap.height*scale));
      canvas.getContext("2d").drawImage(bitmap,0,0,canvas.width,canvas.height);
      return await new Promise((resolve,reject)=>canvas.toBlob(blob=>blob?resolve(blob):reject(Error()),"image/jpeg",0.84));
    } finally {bitmap.close();}
  }
  function paint(){
    phone.classList.toggle("has-chat-photo",urls.length>0);
    phone.style.setProperty("--chat-photo",urls.length?'url("'+urls[index]+'")':"none");
  }
  function schedule(){
    const active=urls.length>1 && !document.hidden && phone.querySelector(".camera-thread") && !matchMedia("(prefers-reduced-motion: reduce)").matches;
    if(active && !rotation)rotation=setInterval(()=>{index=(index+1)%urls.length;paint();},10000);
    if(!active){clearInterval(rotation);rotation=null;}
  }
  async function refresh(){
    const blobs=await access("readonly",store=>store.getAll());
    urls.forEach(url=>URL.revokeObjectURL(url));urls=blobs.map(blob=>URL.createObjectURL(blob));index=0;
    paint();schedule();
    status.textContent=urls.length?urls.length+" photo"+(urls.length===1?"":"s")+" saved on this device.":"";
    dialog.querySelector("[data-clear]").hidden=!urls.length;
  }
  async function clear(){await access("readwrite",store=>store.clear());await refresh();}
  async function update(task){
    const controls=dialog.querySelectorAll("button,input");
    controls.forEach(el=>el.disabled=true);
    try{await task();}catch{status.textContent="Couldn’t save that change. Try a smaller JPEG or PNG.";}
    controls.forEach(el=>el.disabled=false);picker.value="";
  }
  picker.onchange=()=>update(async()=>{
    const blobs=[];
    for(const file of picker.files)blobs.push(await resize(file));
    await access("readwrite",store=>{for(const blob of blobs)store.add(blob);});
    await refresh();
  });
  dialog.querySelector("[data-clear]").onclick=()=>update(clear);
  dialog.querySelector("[data-done]").onclick=()=>dialog.close();
  document.addEventListener("visibilitychange",schedule);
  matchMedia("(prefers-reduced-motion: reduce)").addEventListener("change",schedule);
  refresh().catch(()=>{status.textContent="Photo storage is unavailable on this device.";});
  return {open:()=>dialog.showModal(),clear,schedule};
})();
