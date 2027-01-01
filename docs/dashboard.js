/* Smart Bed overview and detail navigation. Existing controls remain the source of truth. */
const tabs=[...document.querySelectorAll("[data-tab]")];
function showPage(name){
  document.querySelectorAll("[data-page]").forEach(page=>{page.hidden=page.dataset.page!==name;});
  tabs.forEach(tab=>{
    if(tab.dataset.tab===name) tab.setAttribute("aria-current","page");
    else tab.removeAttribute("aria-current");
  });
  if(name==="settings") document.querySelector('[data-page="settings"]').append($("message"));
  else if(name==="bed") $("bedOverview").append($("message"));
  window.scrollTo(0,0);
}
tabs.forEach(tab=>tab.addEventListener("click",()=>{closeDetail();showPage(tab.dataset.tab);}));
let selectedSide="left", currentDetail="";
const zoneCards=[...document.querySelectorAll("#zones > section")];
const details=$("bedDetails");
const bedSections=[...details.querySelectorAll(":scope > section")];
const sectionFor=title=>bedSections.find(s=>s.querySelector("h2")?.textContent===title);
const bluetooth=sectionFor("Bluetooth"), pressurePanel=sectionFor("Overnight pressure");
const basePanel=sectionFor("Adjustable base"), lightPanel=sectionFor("Under-bed light");
pressurePanel.classList.add("pressure-section");
basePanel.classList.add("base-section");
lightPanel.classList.add("light-section");
document.querySelector('[data-page="settings"]').prepend(bluetooth);
$("bedOverview").append($("message"));
$("quickConnect").onclick=connect;
$("quickSettings").onclick=()=>{closeDetail();showPage("settings");};
const detailSwitch=document.querySelector(".side-switch").cloneNode(true);
$("detailSides").append(detailSwitch);
function selectSide(side){
  selectedSide=side;
  document.querySelectorAll("[data-side]").forEach(b=>b.setAttribute("aria-pressed",String(b.dataset.side===side)));
  document.querySelectorAll("[data-select-side]").forEach(b=>b.classList.toggle("selected",b.dataset.selectSide===side));
  zoneCards.forEach((card,i)=>{card.hidden=["left","right"][i]!==side;});
  $("baseSide").value=side;
  document.querySelector(".left-half").classList.toggle("muted",side!=="left");
  document.querySelector(".right-half").classList.toggle("muted",side!=="right");
  updateOverview();
}
document.querySelectorAll("[data-side]").forEach(b=>b.onclick=()=>selectSide(b.dataset.side));
document.querySelectorAll("[data-select-side]").forEach(b=>b.onclick=()=>selectSide(b.dataset.selectSide));
function closeDetail(){
  currentDetail=""; $("bedOverview").hidden=false; details.hidden=true;
  details.className=""; $("bedOverview").append($("message")); updateOverview();
}
$("backToBed").onclick=closeDetail;
const titles={firmness:"Sleep Number Setting",base:"Adjustable Base",pressure:"Responsive Air",foot:"Foot Warming",temperature:"Temperature",light:"Under-Bed Lighting"};
function openDetail(kind){
  currentDetail=kind; $("bedOverview").hidden=true; details.hidden=false;
  details.className="detail-"+kind;
  details.append($("message"));
  $("detailTitle").textContent=titles[kind];
  zoneCards.forEach(card=>{
    const panels=card.querySelectorAll(".remote-panel");
    panels[0].open=kind==="temperature";panels[1].open=kind==="foot";
  });
  selectSide(selectedSide);window.scrollTo(0,0);
}
const tileInfo=[
  ["firmness","◉","Sleep Number Setting","View details"],
  ["base","▱","Adjustable Base","View details"],
  ["pressure","≈","Responsive Air","Local automation"],
  ["foot","♨","Foot Warming","View details"],
  ["temperature","❄","Temperature","View details"],
  ["light","☼","Under-Bed Lighting","View details"]
];
for(const [kind,icon,title,caption] of tileInfo){
  const tile=document.createElement("button");tile.className="control-tile";tile.type="button";
  const mark=document.createElement("span");mark.className="tile-icon";mark.textContent=icon;
  if(kind==="firmness") mark.id="firmnessIcon";
  const name=document.createElement("strong");name.textContent=title;
  const sub=document.createElement("span");sub.className="tile-caption";sub.textContent=caption;
  tile.append(mark,name,sub);
  if(kind==="pressure"){sub.id="pressureCaption";}
  tile.onclick=()=>openDetail(kind);
  if(kind==="pressure"){
    const wrapper=document.createElement("div");wrapper.className="tile-wrap";
    const toggle=document.createElement("button");toggle.type="button";toggle.className="tile-toggle";
    toggle.setAttribute("role","switch");toggle.setAttribute("aria-label","Overnight pressure automation");
    toggle.onclick=()=>{
      $("pressure").checked=!$("pressure").checked;
      $("pressure").dispatchEvent(new Event("change",{bubbles:true}));
    };
    wrapper.append(tile,toggle);$("controlTiles").append(wrapper);
  } else $("controlTiles").append(tile);
}
function updateOverview(){
  document.querySelectorAll("[data-select-side]").forEach(b=>{b.textContent=targets[b.dataset.selectSide];});
  if($("pressureCaption")) $("pressureCaption").textContent=$("pressure").checked?"On · View details":"Off · View details";
  if($("firmnessIcon")) $("firmnessIcon").textContent=targets[selectedSide];
  document.querySelector(".tile-toggle")?.setAttribute("aria-checked",String($("pressure").checked));
  $("quickConnect").textContent=ready?"Connected":"Connect bed";
  $("quickConnect").disabled=ready;
}
$("pressure").addEventListener("change",updateOverview);
document.querySelectorAll("#zones input.range,#zones .actions button").forEach(el=>el.addEventListener("click",updateOverview));
document.querySelectorAll("#zones input.range").forEach(el=>el.addEventListener("input",updateOverview));
for(const section of zoneCards){
  section.classList.add("zone-card");
  for(const select of section.querySelectorAll("select")){
    const group=document.createElement("div");group.className="segments";group.setAttribute("role","group");
    group.setAttribute("aria-label",select.closest("label").firstChild.textContent.trim());
    for(const option of select.options){
      const b=document.createElement("button");b.type="button";b.textContent=option.textContent;b.dataset.value=option.value;
      b.onclick=()=>{select.value=option.value;select.dispatchEvent(new Event("change",{bubbles:true}));};group.append(b);
    }
    const refresh=()=>[...group.children].forEach((b,i)=>b.setAttribute("aria-pressed",String(select.options[i].selected)));
    select.addEventListener("change",refresh);select.closest("label").after(group);
    select.closest("label").classList.add("compact-label");refresh();
  }
}
new MutationObserver(updateOverview).observe($("status"),{attributes:true,childList:true,subtree:true});
selectSide("left");updateOverview();
