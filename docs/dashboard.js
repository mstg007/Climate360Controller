const tabButtons=[...document.querySelectorAll("[data-tab]")];
function showPage(name){
  document.querySelectorAll("[data-page]").forEach(p=>p.hidden=p.dataset.page!==name);
  tabButtons.forEach(t=>{if(t.dataset.tab===name)t.setAttribute("aria-current","page");else t.removeAttribute("aria-current")});
  if(name==="settings") document.querySelector('[data-page="settings"]').append($("message"));
  else $("sharedBed").append($("message"));
  window.scrollTo(0,0);
}
tabButtons.forEach(t=>t.onclick=()=>showPage(t.dataset.tab));
const detailRoot=$("bedDetails");
const bluetooth=[...detailRoot.querySelectorAll(":scope > section")].find(s=>s.querySelector("h2")?.textContent==="Bluetooth");
document.querySelector('[data-page="settings"]').prepend(bluetooth);
detailRoot.hidden=true;
$("quickSettings").onclick=()=>showPage("settings");
const sideUI={left:{mode:"off",level:"off",foot:"off",footEnd:0,tempKnown:false,footKnown:false,reading:null,head:null,footPosition:null},right:{mode:"off",level:"off",foot:"off",footEnd:0,tempKnown:false,footKnown:false,reading:null,head:null,footPosition:null}};
const timerState={left:{core:120,foot:120},right:{core:120,foot:120}};
const firmnessFavorites=store.get("firmnessFavorites",{left:[35,60],right:[35,60]});
let lastLight=null,lastChecked=0,wasConnected=false;
function el(tag,cls,textValue){
  const result=document.createElement(tag);result.className=cls;
  if(textValue!==undefined)result.textContent=textValue;
  return result;
}
function action(label,handler,cls=""){const b=button(label,handler,cls);b.type="button";return b;}
function actions(...buttons){const r=el("div","visual-actions");r.append(...buttons);return r;}
function movementButton(label,side,part,target){
  const b=action(label,()=>{},"move");
  let held=false,timer=null,startPromise=null;
  const release=()=>{
    if(!held)return;
    held=false;clearTimeout(timer);b.classList.remove("holding");
    $("movementReading").textContent="Stop requested; check the bed.";
    if(bridgeMode)Promise.resolve(startPromise).finally(stop);
    else stop();
  };
  b.addEventListener("pointerdown",event=>{
    if(held)return;
    held=true;b.classList.add("holding");b.setPointerCapture(event.pointerId);
    $("movementReading").textContent="Holding "+label+"; release to stop.";
    startPromise=sendUI("ACTS",side,part,target);
    timer=setTimeout(release,3000);
  });
  for(const name of ["pointerup","pointercancel","lostpointercapture"])b.addEventListener(name,release);
  return b;
}
function card(parent,title){
  const c=el("section","visual-card");c.append(el("h2","",title));parent.append(c);return c;
}
function sendUI(key,...args){message("Sending "+key+" to the bed…");return send(key,...args).then(reply=>{message("Bed replied: "+reply);return reply}).catch(fail);}
function thermal(side,mode,level){
  identifyThermal(side).then(module=>{
    if(mode==="warm"&&module!=="heidi") throw Error("Heating unavailable for this side");
    const raw=mode==="off"?"off":(mode==="warm"?"heating_push_":"cooling_pull_")+(level==="medium"?"med":level);
    return sendUI(module==="frosty"?"CLMS":"THMS",side,raw,mode==="off"?0:timerState[side].core);
  }).catch(fail);
}
function footCommand(side,level){sendUI("FWTS",side,level,level==="off"?0:timerState[side].foot);}
function setFirm(side,value){
  targets[side]=Math.min(100,Math.max(5,value));store.set("targets",targets);
  sendUI("PSNS",side,targets[side]);render();
}
function mattress(cls){
  const svg=document.createElementNS("http://www.w3.org/2000/svg","svg");
  svg.setAttribute("viewBox","0 0 220 112");svg.setAttribute("class","mattress-art "+cls);
  svg.setAttribute("role","img");svg.setAttribute("aria-label","Mattress zone preview");
  for(const [pathClass,d] of [["bed-frame","M14 53 143 19 207 57 207 70 76 105 14 66Z"],["mattress-top","M14 48 143 14 207 52 76 88Z"],["foot-glow","M54 73 179 39 207 52 76 88Z"],["under-glow","M17 68 76 105 207 70"]]){
    const path=document.createElementNS("http://www.w3.org/2000/svg","path");
    path.setAttribute("class",pathClass);path.setAttribute("d",d);svg.append(path);
  }
  return svg;
}
function profile(){
  const svg=document.createElementNS("http://www.w3.org/2000/svg","svg");
  svg.setAttribute("viewBox","0 0 240 92");svg.setAttribute("class","profile-art");svg.setAttribute("role","img");
  svg.setAttribute("aria-label","Side position preview");
  for(const [cls,d] of [["bed-frame","M12 67H228V77H12Z"],["profile-mattress","M12 50H228V64H12Z"]]){
    const path=document.createElementNS("http://www.w3.org/2000/svg","path");
    path.setAttribute("class",cls);path.setAttribute("d",d);svg.append(path);
  }
  return svg;
}
function levelBars(cls){
  const bar=el("div","level-bars "+cls);
  for(let n=0;n<3;n++)bar.append(el("i",""));return bar;
}
function timerPills(side,kind,values){
  const r=actions(...values.map(minutes=>action(minutes/60+"h",()=>{timerState[side][kind]=minutes;render();})));
  r.classList.add("timer-pills");r.dataset.side=side;r.dataset.kind=kind;
  for(let i=0;i<values.length;i++)r.children[i].dataset.minutes=values[i];
  return r;
}
const originalStatus=$("status"),originalConnect=$("quickConnect");
const originalMessage=$("message");
const originalTapFeedback=$("tapFeedback");
const overview=$("bedOverview"),grid=$("controlTiles");
const oldConnectionLine=originalStatus.closest(".connection-line");
overview.querySelector(".bed-hero").hidden=true;
overview.querySelector(".side-switch").hidden=true;
const shared=el("section","visual-card shared-bed");shared.id="sharedBed";
shared.append(el("h2","","Shared Bed Controls"));
const connection=el("div","connection-line");connection.append(originalStatus,originalConnect);shared.append(connection);
shared.append(originalMessage);
shared.append(originalTapFeedback);
shared.append(el("h3","","Under-Bed Lighting"));
const lightPreview=mattress("light-preview");shared.append(lightPreview);
const lightLabel=el("p","", "No confirmed light setting");lightLabel.id="lightReading";shared.append(lightLabel);
shared.append(actions(...levels.map(l=>action(l==="medium"?"Med":l,()=>sendUI("UBLS",l,l==="off"?0:15)))));
const sharedBase=card(shared,"Shared Base Position");
sharedBase.append(el("p","","Ric and Anna have separate heads. Foot elevation and these presets move both sides. Hold to move, release to stop; 3-second safety stop."));
sharedBase.append(actions(movementButton("Foot Up","right","foot",100),movementButton("Foot Down","right","foot",0)));
const movementReading=el("p","status-badge","Hold a movement button; release to stop.");
movementReading.id="movementReading";sharedBase.append(movementReading);
sharedBase.append(actions(...[["Flat","flat"],["Zero G","zero_g"],["Snore","snore"]].map(([label,value])=>action(label,()=>sendUI("ACSP","right",value,0)))));
sharedBase.append(action("Emergency Stop All Movement",stop,"danger"));
shared.append(actions(
  action("All Flat & Off",()=>{
    stop();
    for(const side of sides){thermal(side,"off","off");footCommand(side,"off")}
    sendUI("ACSP","right","flat",0);
    sendUI("UBLS","off",0);
  },"danger"),
  action("Start Overnight Routine",()=>{
    if(!steps.length){message("Add an overnight step in Routines first.");return}
    scheduleEnabled=true;$("scheduleEnabled").checked=true;store.set("scheduleEnabled",true);
    const ordered=[...steps].sort((a,b)=>((Number(a.time.slice(0,2))*60+Number(a.time.slice(3))+360)%1440)-((Number(b.time.slice(0,2))*60+Number(b.time.slice(3))+360)%1440));
    const first=ordered[0].time;
    for(const step of ordered.filter(s=>s.time===first)){thermal(step.side,step.mode,step.level);footCommand(step.side,step.foot)}
    message("Overnight routine enabled. Keep the control page active for later steps.");
  })
));
overview.insertBefore(shared,grid);
oldConnectionLine?.remove();
grid.className="side-columns";grid.replaceChildren();
for(const side of sides){
  const column=el("div","side-column");column.id="column-"+side;
  column.append(el("h2","side-header",side==="left"?"RIC • Left Side":"ANNA • Right Side"));
  grid.append(column);
  const firm=card(column,"Sleep Number Firmness");
  const ring=el("div","number-ring");ring.append(el("strong","firm-number","50"),el("span","","Target"));
  firm.append(ring,el("p","firm-reading","Last sent target"));
  firm.append(actions(action("−5 Softer",()=>setFirm(side,targets[side]-5)),action("+5 Firmer",()=>setFirm(side,targets[side]+5))));
  firm.append(actions(...[0,1].map(n=>action("Favorite "+(n+1),()=>setFirm(side,firmnessFavorites[side][n])))));
  firm.append(actions(...[0,1].map(n=>action("Save "+(n+1),()=>{firmnessFavorites[side][n]=targets[side];store.set("firmnessFavorites",firmnessFavorites);message("Favorite saved for "+side+".")}))));
  const temp=card(column,"Core Temperature");
  temp.append(el("strong","large-readout temp-reading","No confirmed setting"),levelBars("cool-bars"),levelBars("warm-bars"));
  temp.append(actions(...["cool","warm","off"].map(mode=>action(mode[0].toUpperCase()+mode.slice(1),()=>thermal(side,mode,mode==="off"?"off":"low"),"temp-"+mode))));
  temp.append(actions(...["low","medium","high"].map(level=>action(level==="medium"?"Med":level,()=>{
    const mode=sideUI[side].mode;
    if(mode==="off"){message("Choose Cool or Warm first.");return}thermal(side,mode,level);
  }))));
  temp.append(el("p","timer-label","Auto-off timer"),timerPills(side,"core",[60,120,240,480]));
  const foot=card(column,"Foot Warming");
  foot.append(mattress("foot-preview"),levelBars("foot-bars"),el("p","foot-reading","No confirmed setting"));
  foot.append(actions(...levels.map(level=>action(level==="medium"?"Med":level,()=>footCommand(side,level)))));
  foot.append(el("p","timer-label","Auto-off timer"),timerPills(side,"foot",[60,120,240,360]));
  const base=card(column,"Head Position");
  base.append(profile(),el("p","base-reading","Position not reported"));
  base.append(actions(movementButton("Head Up",side,"head",100),movementButton("Head Down",side,"head",0)));
  const responsive=card(column,"Responsive Air");
  responsive.append(el("p","status-badge pressure-reading","Off"));
  const toggle=action("Turn On",()=>{
    pressureSides[side]=!pressureSides[side];store.set("pressureSides",pressureSides);
    pressure=pressureSides.left||pressureSides.right;
    $("pressure").checked=pressure;store.set("pressure",pressure);render();
  });
  toggle.setAttribute("role","switch");toggle.classList.add("pressure-switch");
  responsive.append(toggle,action("Re-Balance Now",()=>rebalance(side)));
}
function render(){
  const now=Date.now();
  if(wasConnected&&!ready){
    for(const side of sides)Object.assign(sideUI[side],{mode:"off",level:"off",foot:"off",footEnd:0,tempKnown:false,footKnown:false,reading:null,head:null,footPosition:null});
    lastLight=null;lastChecked=0;
  }
  wasConnected=ready;
  originalConnect.textContent=ready?"Connected":"Connect bed";originalConnect.disabled=ready;
  for(const side of sides){
    const root=$("column-"+side),s=sideUI[side];
    root.querySelector(".firm-number").textContent=targets[side];
    root.querySelector(".firm-reading").textContent=s.reading==null?"Last sent target: "+targets[side]:"Bed-reported target: "+s.reading;
    root.querySelector(".temp-reading").textContent=s.tempKnown?s.mode+" · "+s.level:"No confirmed setting";
    for(const mode of ["cool","warm"])root.querySelectorAll("."+mode+"-bars i").forEach((bar,i)=>bar.classList.toggle("lit",s.mode===mode&&i<levels.indexOf(s.level)));
    root.querySelector(".foot-preview").style.setProperty("--heat",String(levels.indexOf(s.foot)/3));
    root.querySelectorAll(".foot-bars i").forEach((bar,i)=>bar.classList.toggle("lit",i<levels.indexOf(s.foot)));
    const mins=Math.max(0,Math.ceil((s.footEnd-now)/60000));
    root.querySelector(".foot-reading").textContent=s.footKnown?"Last confirmed: "+s.foot+(mins?" · "+mins+" min remaining (estimate)":""):"No confirmed setting";
    for(const group of root.querySelectorAll(".timer-pills"))for(const b of group.children)b.classList.toggle("active",Number(b.dataset.minutes)===timerState[side][group.dataset.kind]);
    const h=s.head??0,f=s.footPosition??0,svg=root.querySelector(".profile-art");
    svg.querySelector(".profile-mattress").setAttribute("d","M12 "+(50-h*.3)+" L75 50 H165 L228 "+(50-f*.25)+" L228 "+(63-f*.25)+" L165 64 H75 L12 "+(63-h*.3)+"Z");
    root.querySelector(".base-reading").textContent=s.head==null||s.footPosition==null?"Position not reported":"Last commanded position";
    const on=Boolean(pressureSides[side]);
    root.querySelector(".pressure-reading").textContent=on?"Active · "+(lastChecked?Math.floor((now-lastChecked)/60000)+"m since check":"No check yet"):"Off";
    const switcher=root.querySelector(".pressure-switch");switcher.textContent=on?"Turn Off":"Turn On";switcher.setAttribute("aria-checked",String(on));
  }
  lightPreview.style.setProperty("--light",String(Math.max(0,levels.indexOf(lastLight))/3));
  lightLabel.textContent=lastLight?"Last confirmed: "+lastLight:"No confirmed light setting";
}
document.addEventListener("bed-reply",({detail:{text,reply}})=>{
  if(!reply.startsWith("PASS:"))return;
  const [key,side,value,level,minutes]=text.split(" ");
  if(key==="SNCG"&&sides.includes(side)){const values=replyValues(reply);sideUI[side].reading=Number(values[2]);lastChecked=Date.now()}
  if(sides.includes(side)){
    const state=sideUI[side];
    if(key==="FWTS"){state.foot=value;state.footKnown=true;state.footEnd=value==="off"?0:Date.now()+Number(level)*60000}
    if((key==="THMG"&&backend[side]==="heidi")||(key==="CLMG"&&backend[side]==="frosty")){
      const raw=replyValues(reply)[0];
      state.mode=raw.startsWith("heating")?"warm":raw.startsWith("cooling")?"cool":"off";
      state.level=raw.endsWith("med")?"medium":raw.split("_").pop();
      if(state.mode==="off")state.level="off";
      state.tempKnown=true;
      log("TEMP","Bed reported "+side+" "+state.mode+" "+state.level+" via "+key);
    }
    if(key==="ACTS"){
      if(value==="head")state.head=Number(level);
      else for(const physicalSide of sides)sideUI[physicalSide].footPosition=Number(level);
    }
    if(key==="ACSP"){
      for(const physicalSide of sides)sideUI[physicalSide].footPosition=value==="flat"?0:null;
      state.head=value==="flat"?0:null;
    }
  }
  if(key==="UBLS")lastLight=side;
  render();
});
document.addEventListener("bed-reply",({detail:{text,reply}})=>{
  if(bridgeMode||!reply.startsWith("PASS:")||!text.startsWith("THMS ")&&!text.startsWith("CLMS "))return;
  for(const side of sides)identifyThermal(side).then(module=>send(module==="frosty"?"CLMG":"THMG",side)).catch(fail);
});
document.addEventListener("bridge-status",({detail:data})=>{
  if(data.movementStatus)$("movementReading").textContent=data.movementStatus;
  for(const side of sides){
    const incoming=data[side],state=sideUI[side];
    state.mode=incoming.mode;state.level=incoming.level;state.foot=incoming.foot;
    state.footEnd=Number(incoming.footEnd)*1000;
    state.tempKnown=incoming.tempKnown;state.footKnown=incoming.footKnown;
    state.reading=incoming.reading;state.head=incoming.head;state.footPosition=incoming.footPosition;
  }
  lastLight=data.light;lastChecked=Number(data.checked)*1000;render();
});
function renderTimeline(){
  const timeline=$("routineTimeline");timeline.replaceChildren();
  const guide=el("div","timeline-guide");for(const textValue of ["☾ Bedtime","❄ Asleep","☀ Wake Up"])guide.append(el("span","",textValue));timeline.append(guide);
  const ordered=[...steps].sort((a,b)=>a.time.localeCompare(b.time));
  if(!ordered.length){timeline.append("Add a schedule step to see your overnight timeline.");return}
  for(const step of ordered){
    const item=el("div","routine-step");
    item.append(el("strong","",step.time+" · "+step.side));
    item.append(el("p","",(step.foot!=="off"?"♨ Foot "+step.foot+" · ":"")+(step.mode==="cool"?"❄ Cool":step.mode==="warm"?"☀ Warm":"Core off")+" · "+step.minutes+" min"));
    timeline.append(item);
  }
}
$("scheduleForm").addEventListener("submit",renderTimeline);
$("scheduleList").addEventListener("click",renderTimeline);
document.addEventListener("connection-status",render);
setInterval(render,30000);
renderTimeline();render();
