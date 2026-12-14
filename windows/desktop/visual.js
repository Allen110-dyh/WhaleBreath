'use strict';
const DesktopVisual=(()=>{
 function column(available){
  const width=2*Math.floor(Math.min(1100,Math.max(0,available-48))/2);
  return {width,leading:Math.floor((available-width)/2)};
 }
 function palette(){
  if(typeof db==='undefined'||!db||!MacContract.palettes)return;
  const dark=document.body.classList.contains('dark'),scheme=dark?'dark':'light',all=MacContract.palettes;
  const selected=all[Math.max(0,Math.min(all.length-1,p().theme))][scheme],style=document.body.style;
  const rgb=hex=>hex.slice(1).match(/../g).map(v=>parseInt(v,16)).join(' ');
  for(const [key,value]of Object.entries(selected))style.setProperty('--'+(key==='accent'?'brand':key==='button'?'action':key),value);
  style.setProperty('--rgb',rgb(selected.accent));
  all.forEach((theme,i)=>style.setProperty('--theme-'+i,rgb(theme[scheme].accent)));
 }
 function apply(){palette();
  const root=document.documentElement,tokens=MacContract.typography||{};
  for(const [key,value]of Object.entries(tokens))root.style.setProperty('--type-'+key,value+'px');
  const workspace=document.querySelector('#workspace');
  if(workspace){
   const layout=column(workspace.getBoundingClientRect().width);
   root.style.setProperty('--column-width',layout.width+'px');
   root.style.setProperty('--column-leading',layout.leading+'px');
  }
  if(typeof tab!=='undefined')document.body.dataset.page=String(tab);
 }
 function choose(el){
  const key=el.dataset.pref,value=el.dataset.value;
  if(!['dark','avatar','pet'].includes(key))return;
  change('已更新设置',()=>p()[key]=value);
  queueMicrotask(()=>document.querySelector('[data-pref="'+key+'"][data-value="'+CSS.escape(value)+'"]')?.focus());
 }
 function observe(){
  if(typeof document==='undefined')return;
  const workspace=document.querySelector('#workspace');
  if(workspace)new ResizeObserver(apply).observe(workspace);
  addEventListener('resize',apply);
  document.addEventListener('click',event=>{const el=event.target.closest('[data-pref]');if(el){event.preventDefault();choose(el)}});
  document.addEventListener('keydown',event=>{const el=event.target.closest('[data-pref]');if(!el||!['ArrowLeft','ArrowRight'].includes(event.key))return;event.preventDefault();const all=[...el.parentElement.querySelectorAll('[data-pref]')],i=all.indexOf(el),next=all[(i+(event.key==='ArrowRight'?1:all.length-1))%all.length];choose(next)});
  requestAnimationFrame(apply);
 }
 return {column,palette,apply,observe};
})();
if(typeof module!=='undefined')module.exports=DesktopVisual;
