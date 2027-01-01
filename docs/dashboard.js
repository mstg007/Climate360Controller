/* Presentation enhancements keep the existing control elements as the source of truth. */
const tabs=[...document.querySelectorAll("[data-tab]")];
function showPage(name){
  document.querySelectorAll("[data-page]").forEach(page=>{page.hidden=page.dataset.page!==name;});
  tabs.forEach(tab=>{
    if(tab.dataset.tab===name) tab.setAttribute("aria-current","page");
    else tab.removeAttribute("aria-current");
  });
  window.scrollTo({top:0,behavior:"instant"});
}
tabs.forEach(tab=>tab.addEventListener("click",()=>showPage(tab.dataset.tab)));
document.querySelectorAll(".zone-grid section").forEach(section=>{
  section.classList.add("zone-card");
  for(const select of section.querySelectorAll("select")){
    const group=document.createElement("div");
    group.className="segments";
    group.setAttribute("role","group");
    group.setAttribute("aria-label",select.closest("label").firstChild.textContent.trim());
    for(const option of select.options){
      const b=document.createElement("button");
      b.type="button";b.textContent=option.textContent;
      b.addEventListener("click",()=>{
        select.value=option.value;select.dispatchEvent(new Event("change",{bubbles:true}));
      });
      group.append(b);
    }
    const refresh=()=>[...group.children].forEach((b,i)=>b.setAttribute("aria-pressed",String(select.options[i].selected)));
    select.addEventListener("change",refresh);
    select.closest("label").after(group);
    select.closest("label").classList.add("compact-label");
    refresh();
  }
});
