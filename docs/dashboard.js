/* Inline Smart Bed dashboard. Values are marked as targets unless reported by the bed. */
const tabs=[...document.querySelectorAll("[data-tab]")];
const preview={left:{mode:"off",level:"off",foot:"off",footEnd:0,known:false},right:{mode:"off",level:"off",foot:"off",footEnd:0,known:false},light:null,head:null,baseFoot:null,checked:0};
let selectedSide="left";
const sideState=()=>preview[selectedSide];
function showPage(name){
  document.querySelectorAll("[data-page]").forEach(p=>p.hidden=p.dataset.page!==name);
  tabs.forEach(t=>{if(t.dataset.tab===name)t.setAttribute("aria-current","page");else t.removeAttribute("aria-current");});
  if(name==="settings") document.querySelector('[data-page="settings"]').append($("message"));
  else $("bedOverview").append($("message"));
  window.scrollTo(0,0);
}
tabs.forEach(t=>t.onclick=()=>showPage(t.dataset.tab));
const details=$("bedDetails");
const bluetooth=[...details.querySelectorAll(":scope > section")].find(s=>s.querySelector("h2")?.textContent==="Bluetooth");
document.querySelector('[data-page="settings"]').prepend(bluetooth);
details.hidden=true;
$("quickSettings").onclick=()=>showPage("settings");
$("quickConnect").onclick=connect;
$("bedOverview").append($("message"));
$("detailSides").append(document.querySelector(".side-switch").cloneNode(true));
function selectSide(side){
  selectedSide=side;
  document.querySelectorAll("[data-side]").forEach(b=>b.setAttribute("aria-pressed",String(b.dataset.side===side)));
  document.querySelectorAll("[data-select-side]").forEach(b=>b.classList.toggle("selected",b.dataset.selectSide===side));
  document.querySelector(".left-half").classList.toggle("muted",side!=="left");
  document.querySelector(".right-half").classList.toggle("muted",side!=="right");
  $("baseSide").value=side; render();
}
document.querySelectorAll("[data-side]").forEach(b=>b.onclick=()=>selectSide(b.dataset.side));
document.querySelectorAll("[data-select-side]").forEach(b=>b.onclick=()=>selectSide(b.dataset.selectSide));
$("backToBed").onclick=()=>showPage("bed");
const sendUI=(key,...args)=>send(key,...args).catch(fail);
function btn(label,fn,cls=""){const b=button(label,fn,cls);return b;}
function row(...items){const el=document.createElement("div");el.className="visual-actions";el.append(...items);return el;}
function node(tag,cls,html){const el=document.createElement(tag);el.className=cls;el.innerHTML=html;return el;}
function card(title,art){
  const el=node("section","visual-card","<h2>"+title+"</h2>"+art);
  $("controlTiles").append(el);return el;
}
const profile='<svg class="profile-art" viewBox="0 0 240 92" role="img" aria-label="Mattress side profile"><path class="bed-frame" d="M12 67H228V77H12Z"/><path class="profile-mattress" d="M12 50H228V64H12Z"/></svg>';
function mattress(cls){return '<svg class="mattress-art '+cls+'" viewBox="0 0 220 112" role="img" aria-label="Mattress zone preview"><path class="bed-frame" d="M14 53 143 19 207 57 207 70 76 105 14 66Z"/><path class="mattress-top" d="M14 48 143 14 207 52 76 88Z"/><path class="mattress-seam" d="M45 67 174 33"/><path class="foot-glow" d="M54 73 179 39 207 52 76 88Z"/><path class="under-glow" d="M17 68 76 105 207 70" fill="none" stroke-width="5" stroke-linecap="round"/></svg>';}
$("controlTiles").className="visual-grid";$("controlTiles").replaceChildren();
const firmnessCard=card("Sleep Number",'<div class="number-ring"><strong id="liveNumber">—</strong><span>Target</span></div>');
function setTarget(value){
  targets[selectedSide]=Math.max(5,Math.min(100,value));store.set("targets",targets);
  sendUI("PSNS",selectedSide,targets[selectedSide]);render();
}
firmnessCard.append(row(btn("−5 Softer",()=>setTarget(targets[selectedSide]-5)),btn("+5 Firmer",()=>setTarget(targets[selectedSide]+5))));
firmnessCard.append(node("p","reading","<span id='liveFirmness'>Bed reading unavailable</span>"));
const baseCard=card("Adjustable Base",profile+'<p id="baseReading">Position not reported</p>');
const presetButtons=[["Flat","flat"],["Zero G","zero_g"],["Snore","snore"],["Read","read"],["Watch TV","watch_tv"]]
  .map(([label,value])=>btn(label,()=>sendUI("ACSP",selectedSide,value,0)));
baseCard.append(row(...presetButtons));
baseCard.append(row(btn("Save favorite",()=>{store.set("baseFavorite",{head:preview.head,foot:preview.baseFoot});message("Position saved.");}),btn("Favorite",()=>{
  const fav=store.get("baseFavorite",null);
  if(!fav || fav.head===null || fav.foot===null){message("No known position saved.");return;}
  sendUI("ACTS",selectedSide,"head",fav.head);sendUI("ACTS",selectedSide,"foot",fav.foot);
})));
for(const part of ["head","foot"]){
  const buttons=["Up","Down"].map((direction,i)=>{
    const b=btn(part+" "+direction,()=>{},"move");
    let held=false;
    b.addEventListener("pointerdown",e=>{held=true;b.setPointerCapture(e.pointerId);sendUI("ACTS",selectedSide,part,i?0:100);});
    for(const event of ["pointerup","pointercancel","lostpointercapture"]) b.addEventListener(event,()=>{if(held){held=false;stop();}});
    return b;
  });
  baseCard.append(row(...buttons));
}
baseCard.append(btn("Stop movement",stop,"danger"));
const footCard=card("Foot Warming",mattress("foot-preview")+'<div class="level-bars foot-bars"><i></i><i></i><i></i></div><p id="footReading">No confirmed setting</p>');
function footLevel(level){sendUI("FWTS",selectedSide,level,level==="off"?0:120);}
footCard.append(row(btn("− Cooler",()=>footLevel(levels[Math.max(0,levels.indexOf(sideState().foot)-1)])),btn("+ Warmer",()=>footLevel(levels[Math.min(3,levels.indexOf(sideState().foot)+1)]))));
footCard.append(row(...levels.map(l=>btn(l==="medium"?"Med":l,()=>footLevel(l)))));
const tempCard=card("Temperature",'<div class="temperature-bars"><div class="level-bars cool-bars"><i></i><i></i><i></i></div><div class="level-bars warm-bars"><i></i><i></i><i></i></div></div><p id="tempReading">No confirmed setting</p>');
function temperature(mode,level){
  if(mode!=="off" && !backend[selectedSide]){fail(Error("Thermal module not identified."));return;}
  if(mode==="warm" && backend[selectedSide]!=="heidi"){fail(Error("Heating unavailable."));return;}
  const key=backend[selectedSide]==="frosty"?"CLMS":"THMS";
  const raw=mode==="off"?"off":(mode==="warm"?"heating_push_":"cooling_pull_")+(level==="medium"?"med":level);
  sendUI(key,selectedSide,raw,mode==="off"?0:120);
}
tempCard.append(row(...["cool","warm","off"].map(m=>btn(m,()=>temperature(m,sideState().level==="off"?"low":sideState().level),"temp-"+m))));
tempCard.append(row(btn("− Intensity",()=>temperature(sideState().mode,levels[Math.max(1,levels.indexOf(sideState().level)-1)])),btn("+ Intensity",()=>temperature(sideState().mode,levels[Math.min(3,levels.indexOf(sideState().level)+1)]))));
const lightCard=card("Under-Bed Lighting",mattress("light-preview")+'<p id="lightReading">No confirmed setting</p>');
lightCard.append(row(...levels.map(l=>btn(l==="medium"?"Med":l,()=>sendUI("UBLS",l,l==="off"?0:15)))));
const pressureCard=card("Responsive Air",'<p id="pressureReading" class="status-badge">Off</p><p>Local overnight re-balance</p>');
const pressureToggle=btn("Enable",()=>{$("pressure").checked=!$("pressure").checked;$("pressure").dispatchEvent(new Event("change",{bubbles:true}));});
pressureToggle.setAttribute("role","switch");pressureCard.append(pressureToggle,btn("Re-Balance Now",()=>sides.forEach(s=>rebalance(s))));
$("pressure").addEventListener("change",render);
function updateProfile(){
  const svg=baseCard.querySelector("svg");
  const head=preview.head??0,foot=preview.baseFoot??0;
  const hy=50-head*.30,fy=50-foot*.25;
  svg.querySelector(".profile-mattress").setAttribute("d","M12 "+hy+" L75 50 H165 L228 "+fy+" L228 "+(fy+13)+" L165 64 H75 L12 "+(hy+13)+"Z");
  $("baseReading").textContent=preview.head===null||preview.baseFoot===null?"Position not reported · flat preview":"Last commanded position";
}
function render(){
  if(!$("liveNumber")) return;
  if(wasReady && !ready){
    for(const side of sides) Object.assign(preview[side],{mode:"off",level:"off",foot:"off",footEnd:0,footKnown:false,tempKnown:false,reading:null});
    preview.light=null;preview.head=null;preview.baseFoot=null;preview.checked=0;
  }
  wasReady=ready;
  document.querySelectorAll("[data-select-side]").forEach(b=>b.textContent=targets[b.dataset.selectSide]);
  $("liveNumber").textContent=targets[selectedSide];
  const s=sideState(),now=Date.now();
  $("liveFirmness").textContent=s.reading==null?"Bed reading unavailable":"Bed target "+s.reading;
  footCard.querySelector(".foot-preview").style.setProperty("--heat",String(levels.indexOf(s.foot)/3));
  footCard.querySelectorAll(".foot-bars i").forEach((el,i)=>el.classList.toggle("lit",i<levels.indexOf(s.foot)));
  const mins=Math.max(0,Math.ceil((s.footEnd-now)/60000));
  $("footReading").textContent=s.footKnown?"Last confirmed "+s.foot+(mins?" · "+mins+" min remaining":s.footEnd?" · timer elapsed":""):"No confirmed setting";
  for(const mode of ["cool","warm"]) tempCard.querySelectorAll("."+mode+"-bars i").forEach((el,i)=>el.classList.toggle("lit",s.mode===mode && i<levels.indexOf(s.level)));
  $("tempReading").textContent=s.tempKnown?"Last confirmed "+s.mode+" · "+s.level:"No confirmed setting";
  lightCard.querySelector(".light-preview").style.setProperty("--light",String(Math.max(0,levels.indexOf(preview.light))/3));
  $("lightReading").textContent=preview.light?"Last confirmed "+preview.light:"No confirmed setting";
  pressureToggle.textContent=$("pressure").checked?"Turn Off":"Turn On";
  pressureToggle.setAttribute("aria-checked",String($("pressure").checked));
  const age=preview.checked?Math.floor((now-preview.checked)/60000):null;
  $("pressureReading").textContent=$("pressure").checked?"Active · "+(age===null?"Not checked yet":age===0?"Checked just now":"Last checked "+age+"m ago"):"Off";
  $("quickConnect").textContent=ready?"Connected":"Connect bed";$("quickConnect").disabled=ready;
  updateProfile();
}
document.addEventListener("bed-reply",({detail:{text,reply}})=>{
  if(!reply.startsWith("PASS:")) return;
  const [key,side,value,level,minutes]=text.split(" ");
  if(key==="SNCG" && sides.includes(side)){
    const vals=replyValues(reply);preview[side].reading=Number(vals[2]);preview.checked=Date.now();
  }
  if(sides.includes(side)){
    const s=preview[side];
    if(key==="FWTS"){s.foot=value;s.footKnown=true;s.footEnd=value==="off"?0:Date.now()+Number(level)*60000;}
    if(key==="THMS"||key==="CLMS"){
      s.mode=value==="off"?"off":value.startsWith("heating")?"warm":"cool";
      s.level=value==="off"?"off":value.endsWith("med")?"medium":value.split("_").pop();s.tempKnown=true;
    }
    if(key==="ACTS"){if(value==="head")preview.head=Number(level);else preview.baseFoot=Number(level);}
    if(key==="ACSP"){preview.head=value==="flat"?0:null;preview.baseFoot=value==="flat"?0:null;}
  }
  if(key==="UBLS")preview.light=side;
  render();
});
document.addEventListener("bridge-status",({detail:data})=>{
  for(const side of sides){
    const s=data[side],p=preview[side];
    p.mode=s.mode;p.level=s.level;p.foot=s.foot;
    p.footEnd=Number(s.footEnd)*1000;
    p.tempKnown=s.tempKnown;p.footKnown=s.footKnown;
    p.reading=s.reading;
  }
  preview.light=data.light;
  preview.head=data.head;preview.baseFoot=data.baseFoot;
  preview.checked=Number(data.checked)*1000;
  render();
});
let wasReady=false;
new MutationObserver(render).observe($("status"),{attributes:true,childList:true,subtree:true});
setInterval(render,15000);
selectSide("left");
function renderTimeline(){
  const timeline=$("routineTimeline");timeline.replaceChildren();
  const ordered=[...steps].sort((a,b)=>a.time.localeCompare(b.time));
  const guide=node("div","timeline-guide","<span>☾ Bedtime</span><span>❄ Asleep</span><span>☀ Wake Up</span>");
  timeline.append(guide);
  if(!ordered.length){timeline.append(document.createTextNode("Add a schedule step to see your overnight timeline."));return;}
  for(const step of ordered){
    const item=node("div","routine-step","");
    const title=document.createElement("strong");title.textContent=step.time+" · "+step.side;
    const description=document.createElement("p");
    description.textContent=(step.foot!=="off"?"♨ Foot "+step.foot+" · ":"")+
      (step.mode==="cool"?"❄ Cool":step.mode==="warm"?"☀ Warm":"Core off")+" · "+step.minutes+" min";
    item.append(title,description);timeline.append(item);
  }
}
$("scheduleForm").addEventListener("submit",renderTimeline);
$("scheduleList").addEventListener("click",renderTimeline);
renderTimeline();
