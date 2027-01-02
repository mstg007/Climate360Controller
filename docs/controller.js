/* Browser transport follows BedBluetoothManager's session read and BamKey readback. */
const $ = id => document.getElementById(id);
const bridgeMode=location.port==="8080" && location.protocol==="http:";
const bridgeKey=new URLSearchParams(location.search).get("key")||"";
const sides=["left","right"], levels=["off","low","medium","high"];
const store={
  get(key, fallback){try {return JSON.parse(localStorage.getItem("climate360."+key)) ?? fallback;} catch{return fallback;}},
  set(key,value){try {localStorage.setItem("climate360."+key,JSON.stringify(value));} catch {message("Storage unavailable; settings may not persist.");}}
};
let device, server, bam, ready=false, wanted=false, reconnectTimer, connecting=false;
let pending=null, queue=[], draining=false, generation=0, wakeLock=null;
const backend={left:null,right:null}, lastAdjust={left:0,right:0};
const thermalProbe={left:null,right:null};
const targets=store.get("targets",{left:50,right:50});
const favorites=store.get("favorites",{left:50,right:50});
let steps=store.get("steps",[]), scheduleEnabled=store.get("scheduleEnabled",false);
let pressure=store.get("pressure",false), lastPoll=0, fired=new Set();
let pressureSides=store.get("pressureSides",{left:pressure,right:pressure});
let pressureSlot="";
const logLines=[];
let logTimer=null;
function log(direction, detail){
  logLines.push(new Date().toLocaleTimeString()+" "+direction+" "+detail);
  if(logLines.length>250) logLines.shift();
  if(logTimer===null) logTimer=setTimeout(()=>{
    logTimer=null;
    $("log").textContent=logLines.join("\n");
  },300);
}
function message(text){$("message").textContent=text;}
function status(text, connected=false){
  $("status").textContent=text; $("status").classList.toggle("connected",connected);
  document.dispatchEvent(new Event("connection-status"));
}
function fail(error){message(error.message || String(error)); log("ERROR",error.message || String(error));}
function invalidate(reason){
  ready=false; generation++; queue.forEach(item=>item.reject(Error(reason))); queue=[]; bam=null; server=null;
  for(const side of sides) backend[side]=null;
  if(pending){clearTimeout(pending.timer); pending.reject(Error(reason)); pending=null;}
}
async function connect(){
  if(bridgeMode){wanted=true;await bridgeRefresh();return;}
  if(connecting) return;
  if(!navigator.bluetooth){status("Bluetooth unavailable");message("Web Bluetooth is unavailable. Open this HTTPS page in Bluefy."); return;}
  connecting=true; wanted=true; clearTimeout(reconnectTimer);
  try{
    status("Connecting…");
    message("Opening the Bluetooth device list…");
    if(!device) {
      device=await navigator.bluetooth.requestDevice({
        filters:[{name:"Smart bed 00CB2E"},{services:[Fuzion.ids.service]}],
        optionalServices:[Fuzion.ids.service]
      });
      device.addEventListener("gattserverdisconnected",onDisconnected);
    }
    server=await device.gatt.connect();
    const service=await server.getPrimaryService(Fuzion.ids.service);
    try {
      const config=await service.getCharacteristic(Fuzion.ids.config);
      log("GATT",config.uuid+" configuration characteristic available");
    } catch(error){log("GATT",Fuzion.ids.config+" unavailable: "+error.message);}
    const auth=await service.getCharacteristic(Fuzion.ids.auth);
    const token=await auth.readValue(), bytes=new Uint8Array(token.buffer,token.byteOffset,token.byteLength);
    log("RX",Fuzion.ids.auth+" "+Fuzion.hex(bytes));
    if(!Fuzion.validSession(bytes)) throw Error("Invalid bed session; check Bluetooth pairing.");
    for(const uuid of Fuzion.ids.telemetry){
      try{
        const ch=await service.getCharacteristic(uuid);
        if(uuid===Fuzion.ids.bamkey) bam=ch;
        ch.addEventListener("characteristicvaluechanged",onNotification);
        await ch.startNotifications();
      } catch(error){
        log("NOTIFY ERROR",uuid+" "+error.message);
        if(uuid===Fuzion.ids.bamkey) throw error;
      }
    }
    if(!bam) throw Error("BamKey characteristic unavailable.");
    ready=true; status("Connected to Smart bed 00CB2E",true); message("Connected. Choose a control to test the bed.");
  } catch(error){
    invalidate("Connection failed");
    if(device?.gatt?.connected) device.gatt.disconnect();
    status("Connection failed"); fail(error);
    if(wanted && device) scheduleReconnect();
    else wanted=false;
  } finally {connecting=false;}
}
function scheduleReconnect(){
  if(!wanted || !device) return;
  status("Reconnecting…"); clearTimeout(reconnectTimer);
  reconnectTimer=setTimeout(()=>connect(),5000);
}
function onDisconnected(){
  invalidate("Bluetooth disconnected");
  status("Disconnected"); message("Bluetooth link lost.");
  if(wanted) scheduleReconnect();
}
function disconnect(){
  if(bridgeMode){wanted=false;ready=false;status("Hub paused");message("Tap Connect bed to resume this phone.");return;}
  wanted=false; clearTimeout(reconnectTimer);
  if(device?.gatt?.connected) device.gatt.disconnect();
  invalidate("Disconnected"); status("Disconnected"); message("Disconnected by user.");
}
function replyValues(reply){return reply.replace(/^PASS:ACK\s*/,"").replace(/^PASS:\s*/,"").trim().split(/\s+/);}
function identifyThermal(side){
  if(backend[side]) return Promise.resolve(backend[side]);
  if(thermalProbe[side]) return thermalProbe[side];
  thermalProbe[side]=(async()=>{
    message("Checking the "+side+" temperature module…");
    for(const [key,name] of [["THPG","heidi"],["CLPG","frosty"]]){
      try{
        const reply=await send(key,side);
        if(reply.startsWith("PASS:") && replyValues(reply)[0]==="true") return backend[side]=name;
      } catch(error){log("PROBE ERROR",key+" "+error.message);}
    }
    throw Error("Temperature module not identified for "+side);
  })().finally(()=>{thermalProbe[side]=null;});
  return thermalProbe[side];
}
function handleReply(text, reply){
  log("REPLY",reply);
  document.dispatchEvent(new CustomEvent("bed-reply",{detail:{text,reply}}));
  const [key,side]=text.split(" ");
  if(key==="SNCG" && sides.includes(side) && reply.startsWith("PASS:")){
    const [adjusting,ambient,target]=replyValues(reply);
    const a=Number(ambient), t=Number(target);
    if(Number.isFinite(a) && Number.isFinite(t)){
      $("reading-"+side).textContent="Bed target "+t+" · ambient "+a+(adjusting==="1"?" · adjusting":"");
      if(pressure && overnight() && adjusting!=="1" && Math.abs(a-targets[side])>=5) rebalance(side,true);
    }
  }
}
async function onNotification(event){
  const v=event.target.value;
  if(!v) return;
  const bytes=new Uint8Array(v.buffer,v.byteOffset,v.byteLength);
  log("RX",event.target.uuid+" "+Fuzion.hex(bytes));
  if(event.target.uuid!==Fuzion.ids.bamkey || !pending || pending.reading || !bam) return;
  pending.reading=true;
  const current=pending, characteristic=bam;
  try{
    let collected=new Uint8Array();
    for(let n=0;n<256;n++){
      const v=await characteristic.readValue();
      if(pending!==current) return;
      const chunk=new Uint8Array(v.buffer,v.byteOffset,v.byteLength);
      log("RX READ",characteristic.uuid+" "+Fuzion.hex(chunk));
      const next=new Uint8Array(collected.length+chunk.length);
      next.set(collected); next.set(chunk,collected.length); collected=next;
      const length=Fuzion.length(collected);
      if(length!==null && (length<14 || length>65536)) throw Error("Invalid response length");
      if(length!==null && collected.length>=length){
        const reply=Fuzion.decode(collected);
        handleReply(current.text,reply);
        clearTimeout(current.timer); pending=null;
        if(reply.startsWith("FAIL:")) current.reject(Error(reply)); else current.resolve(reply);
        return;
      }
      if(!chunk.length) throw Error("Empty response");
    }
    throw Error("Response exceeded read limit");
  } catch(error){
    if(pending===current){clearTimeout(current.timer); pending=null; current.reject(error);}
  }
}
function send(key,...args){
  if(bridgeMode){
    if(!ready) return Promise.reject(Error("iPad bed connection is unavailable."));
    Fuzion.command(key,args);
    return fetch("/api/command?key="+encodeURIComponent(bridgeKey),{
      method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({key,args:args.map(String)})
    }).then(async response=>{
      const result=await response.json();
      if(!response.ok) throw Error(result.error||"iPad command failed");
      log("TX HUB",key+" "+args.join(" "));
      setTimeout(bridgeRefresh,1200);
      return "QUEUED";
    });
  }
  if(!ready) return Promise.reject(Error("Bed is disconnected."));
  const text=Fuzion.command(key,args);
  return new Promise((resolve,reject)=>{queue.push({text,resolve,reject}); drain();});
}
async function drain(){
  if(draining) return;
  draining=true;
  try{
    while(queue.length && ready && bam){
      const item=queue.shift(), characteristic=bam, gen=generation;
      try{
        const replyPromise=new Promise((resolve,reject)=>{
          pending={text:item.text,resolve,reject,reading:false,timer:setTimeout(()=>{
            pending=null; reject(Error("No response for "+item.text));
          },10000)};
        });
        // Attach rejection handling before writing, including on disconnect.
        const result=replyPromise.then(value=>({value}),error=>({error}));
        const frame=Fuzion.frame(item.text);
        for(let i=0;i<frame.length;i+=20){
          if(gen!==generation) throw Error("Connection changed");
          const chunk=frame.subarray(i,i+20);
          log("TX",characteristic.uuid+" "+Fuzion.hex(chunk));
          if(characteristic.properties.writeWithoutResponse && characteristic.writeValueWithoutResponse)
            await characteristic.writeValueWithoutResponse(chunk);
          else if(characteristic.writeValueWithResponse) await characteristic.writeValueWithResponse(chunk);
          else await characteristic.writeValue(chunk);
          if(i+20<frame.length) await new Promise(r=>setTimeout(r,50));
        }
        const outcome=await result;
        if(outcome.error) throw outcome.error;
        item.resolve(outcome.value);
      } catch(error){
        if(pending){clearTimeout(pending.timer); pending.reject(error); pending=null;}
        item.reject(error);
      }
    }
  } finally {draining=false; if(queue.length && ready) drain();}
}
function issue(key,...args){message("Sending "+key+" to the bed…");send(key,...args).then(reply=>message("Bed replied: "+reply)).catch(fail);}
function climate(side,mode,level,minutes){
  identifyThermal(side).then(module=>{
    if(mode==="warm" && module!=="heidi") throw Error("Heating unavailable for this module");
    const key=module==="frosty"?"CLMS":"THMS";
    const raw=mode==="off"?"off":(mode==="warm"?"heating_push_":"cooling_pull_")+(level==="medium"?"med":level);
    issue(key,side,raw,mode==="off"?0:minutes);
  }).catch(fail);
}
function foot(side,level,minutes){issue("FWTS",side,level,level==="off"?0:minutes);}
function rebalance(side,automatic=false){
  if(!ready || (automatic && (!pressureSides[side] || Date.now()-lastAdjust[side]<1800000))) return;
  const target=Number(targets[side]);
  if(!Number.isInteger(target) || target<5 || target>100 || target%5) return;
  lastAdjust[side]=Date.now(); issue("PSNS",side,target);
}
function overnight(){const h=new Date().getHours();return h>=22 || h<6;}
function button(label,action,cls=""){
  const b=document.createElement("button"); b.type="button";b.textContent=label;b.className=cls;
  b.addEventListener("click",action);return b;
}
function zone(side){
  const section=document.createElement("section");
  section.innerHTML=`
    <h2>Sleep Number</h2>
    <div class="dial" aria-hidden="true">
      <svg viewBox="0 0 180 180"><circle class="dial-track" cx="90" cy="90" r="72"/>
        <circle class="dial-progress" cx="90" cy="90" r="72" pathLength="100"/></svg>
      <div class="dial-value"><strong class="number"></strong><span>Target</span></div>
    </div>
    <div class="dial-scale"><span>Soft</span><span>Firm</span></div>
    <input class="range" type="range" min="5" max="100" step="5" aria-label="${side} Sleep Number">
    <div class="row actions"></div><p id="reading-${side}">No bed reading yet</p>
    <details class="remote-panel" open><summary><span class="panel-icon">◉</span> Temperature</summary>
      <label>Core <select class="mode"><option>off</option><option>cool</option><option>warm</option></select></label>
      <label>Intensity <select class="level"><option>low</option><option selected>medium</option><option>high</option></select></label>
      <label>Timer (minutes) <input class="minutes" type="number" min="1" max="360" value="120"></label>
      <div class="coreAction"></div>
    </details>
    <details class="remote-panel"><summary><span class="panel-icon">♨</span> Foot warming</summary>
      <label>Level <select class="foot">${levels.map(l=>'<option>'+l+'</option>').join("")}</select></label>
      <div class="footAction"></div>
    </details>`;
  const find=cls=>section.querySelector("."+cls);
  const minutes=()=>Math.max(1,Math.min(360,Number(find("minutes").value)||120));
  find("coreAction").append(button("Apply core",()=>climate(side,find("mode").value,find("level").value,minutes())));
  find("footAction").append(button("Apply foot warmer",()=>foot(side,find("foot").value,minutes())));
  const range=find("range"), number=find("number");
  function update(value){targets[side]=Number(value);range.value=value;number.textContent=value;section.style.setProperty("--dial-fill",String(Number(value)));store.set("targets",targets);}
  update(targets[side]);
  range.addEventListener("input",()=>update(range.value));
  const actions=find("actions");
  actions.append(button("−5",()=>update(Math.max(5,targets[side]-5))),button("+5",()=>update(Math.min(100,targets[side]+5))),
    button("Apply",()=>rebalance(side)),button("Save favorite",()=>{favorites[side]=targets[side];store.set("favorites",favorites);message("Favorite saved.");}),
    button("Favorite",()=>{update(favorites[side]);rebalance(side);}));
  return section;
}
$("zones").className="zone-grid"; sides.forEach(side=>$("zones").append(zone(side)));
$("connect").onclick=connect; $("quickConnect").onclick=connect; $("disconnect").onclick=disconnect;
$("pressure").checked=pressure; $("pressure").onchange=()=>{pressure=$("pressure").checked;store.set("pressure",pressure);};
$("rebalance").onclick=()=>sides.forEach(side=>rebalance(side));
function stop(){
  if(bridgeMode){
    send("ACHA").catch(fail);
    return;
  }
  // Drop queued movements before sending the stop. An in-flight frame must finish first.
  const discarded=queue.filter(item=>item.text.startsWith("ACTS "));
  queue=queue.filter(item=>!item.text.startsWith("ACTS "));
  discarded.forEach(item=>item.reject(Error("Movement cancelled")));
  if(!ready) return;
  // Finish any frame already being written, then send stop ahead of other work.
  const text=Fuzion.command("ACHA");
  queue.unshift({text,resolve:()=>{},reject:fail});
  if(pending && pending.text.startsWith("ACTS ")){
    clearTimeout(pending.timer); pending.reject(Error("Movement stopped")); pending=null;
  }
  drain();
}
$("stop").onclick=stop;
for(const actuator of ["head","foot"]) for(const direction of ["up","down"]){
  const b=button(actuator+" "+direction,()=>{},"move");
  let held=false;
  b.addEventListener("pointerdown",event=>{
    if(held) return; held=true; b.setPointerCapture(event.pointerId);
    issue("ACTS",$("baseSide").value,actuator,direction==="up"?100:0);
  });
  const release=()=>{if(held){held=false;stop();}};
  b.addEventListener("pointerup",release);b.addEventListener("pointercancel",release);b.addEventListener("lostpointercapture",release);
  $("movement").append(b);
}
for(const [label,value] of [["Flat","flat"],["Zero Gravity","zero_g"],["Snore","snore"],["Watch TV","watch_tv"],["Read","read"]])
  $("presets").append(button(label,()=>issue("ACSP",$("baseSide").value,value,0)));
for(const level of levels) $("lights").append(button(level,()=>issue("UBLS",level,Math.max(1,Math.min(360,Number($("lightMinutes").value)||15)))));
$("clearLog").onclick=()=>{logLines.length=0;$("log").textContent="";};
function renderSteps(){
  const list=$("scheduleList"); list.replaceChildren();
  steps.forEach((step,index)=>{
    const li=document.createElement("li");
    li.append(document.createTextNode(step.time+" · "+step.side+" · "+step.mode+" "+step.level+" · foot "+step.foot+" · "+step.minutes+" min "));
    li.append(button("Remove",()=>{steps.splice(index,1);store.set("steps",steps);renderSteps();}));
    list.append(li);
  });
}
$("scheduleForm").onsubmit=event=>{
  event.preventDefault();
  steps.push({time:$("scheduleTime").value,side:$("scheduleSide").value,mode:$("scheduleMode").value,
    level:$("scheduleLevel").value,minutes:Number($("scheduleMinutes").value),foot:$("scheduleFoot").value});
  store.set("steps",steps);renderSteps();
};
$("scheduleEnabled").checked=scheduleEnabled;
$("scheduleEnabled").onchange=()=>{scheduleEnabled=$("scheduleEnabled").checked;store.set("scheduleEnabled",scheduleEnabled);};
renderSteps();
async function requestWake(){
  if(!navigator.wakeLock){message("Screen Wake Lock is unavailable in this browser.");$("wake").checked=false;return;}
  try{
    wakeLock=await navigator.wakeLock.request("screen");
    wakeLock.addEventListener("release",()=>{wakeLock=null;});
    log("INFO","Screen wake lock acquired");
  }catch(error){fail(error);$("wake").checked=false;}
}
$("wake").onchange=async()=>{
  if($("wake").checked) await requestWake();
  else if(wakeLock){await wakeLock.release();wakeLock=null;}
};
document.addEventListener("visibilitychange",()=>{
  if(document.visibilityState==="visible" && $("wake").checked && !wakeLock) requestWake();
  if(document.visibilityState==="hidden") log("INFO","Page hidden; automation may be suspended.");
});
function tick(){
  if(!ready || document.visibilityState!=="visible") return;
  const now=new Date(), day=now.getFullYear()+"-"+(now.getMonth()+1)+"-"+now.getDate();
  const time=String(now.getHours()).padStart(2,"0")+":"+String(now.getMinutes()).padStart(2,"0");
  if(scheduleEnabled) steps.forEach((step,index)=>{
    const token=day+"/"+index+"/"+step.time;
    if(step.time!==time || fired.has(token)) return;
    fired.add(token);
    climate(step.side,step.mode,step.level,step.minutes); foot(step.side,step.foot,step.minutes);
  });
  if(fired.size>200) fired.clear();
  if(pressure && overnight() && Date.now()-lastPoll>=900000){
    lastPoll=Date.now(); sides.forEach(side=>issue("SNCG",side));
  }
  if(pressure && overnight() && now.getMinutes()===0 && now.getHours()%2===0){
    const slot=day+"/"+now.getHours();
    if(slot!==pressureSlot){pressureSlot=slot;sides.forEach(side=>rebalance(side,true));}
  }
}
setInterval(tick,15000);
async function bridgeRefresh(){
  if(!bridgeMode || !wanted) return;
  try{
    const response=await fetch("/api/status?key="+encodeURIComponent(bridgeKey),{cache:"no-store"});
    const data=await response.json();
    if(!response.ok) throw Error(data.error||"iPad bridge unavailable");
    ready=Boolean(data.connected);
    backend.left=data.left.backend;backend.right=data.right.backend;
    status(ready?"iPad connected":"iPad: "+data.status,ready);
    message(ready?"Controlling bed through the iPad on home Wi-Fi.":"The iPad is reachable, but its bed Bluetooth is disconnected.");
    document.dispatchEvent(new CustomEvent("bridge-status",{detail:data}));
  } catch(error){ready=false;status("iPad unavailable");fail(error);}
}
if(bridgeMode){
  wanted=true;bridgeRefresh();setInterval(bridgeRefresh,15000);
} else if(!navigator.bluetooth) message("Web Bluetooth is unavailable here. Open this HTTPS page in Bluefy.");
