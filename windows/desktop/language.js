'use strict';
const AppI18n=(()=>{
 const english=typeof module!=='undefined'?require('./language.json'):UIEnglish;
 const token=/\{(\d+)\}/g;
 const escape=s=>s.replace(/[.*+?^$()|[\]\\]/g,'\\$&');
 const patterns=Object.entries(english).filter(([k])=>/\{\d+\}/.test(k)).sort((a,b)=>b[0].length-a[0].length).map(([key,value])=>{
  let cursor=0,rx='^',ids=[],parts=[];
  for(const m of key.matchAll(token)){let text=key.slice(cursor,m.index);rx+=escape(text)+'([\\s\\S]*?)';if(text)parts.push(text);ids.push(+m[1]);cursor=m.index+m[0].length}
  let tail=key.slice(cursor);if(tail)parts.push(tail);rx+=escape(tail)+'$';
  return {rx:new RegExp(rx),ids,parts,value};
 }).filter(x=>x.parts.some(s=>s.length>=2));
 function translate(text,language){
  if(language!=='en'||!text)return text;
  const source=text.trim(),direct=english[source];
  if(typeof direct==='string')return text.replace(source,direct);
  if(!/[\u3400-\u9fff]/.test(source))return text;
  if(source.length>2500)return text;
  for(const x of patterns){
   if(!x.parts.every(p=>source.includes(p)))continue;
   const found=source.match(x.rx);if(!found)continue;
   const args=Object.fromEntries(x.ids.map((n,i)=>[n,found[i+1]]));
   return text.replace(source,x.value.replace(token,(whole,n)=>args[n]??whole));
  }
  return text;
 }
 const nodes=new WeakMap(),attrs=new WeakMap();
 function apply(root,language){
  if(typeof document==='undefined')return;
  document.documentElement.lang=language==='en'?'en':'zh-CN';
  document.body.classList.toggle('english',language==='en');
  const protectedText=el=>el?.closest('[data-user-content],.user-content,textarea,script,style,pre,code') ||
    el?.closest('.bubble')&&!el?.closest('button,.receipt');
  const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
  let node;
  while(node=walker.nextNode()){
   if(protectedText(node.parentElement))continue;
   let info=nodes.get(node);
   if(info&&info.shown===node.nodeValue&&info.language===language)continue;
   if(!info||node.nodeValue!==info.shown)info={raw:node.nodeValue,shown:node.nodeValue};
   if(node.parentElement?.tagName==='OPTION'&&!node.parentElement.hasAttribute('value'))node.parentElement.setAttribute('value',node.parentElement.value);
   const next=language==="en"&&info.raw.trim()==="关闭"&&node.parentElement?.closest("button") ? "Close":translate(info.raw,language);
   if(node.nodeValue!==next)node.nodeValue=next;
   info.shown=next;info.language=language;nodes.set(node,info);
  }
  for(const el of root.querySelectorAll?.('[placeholder],[title],[aria-label]')||[]){
   if(el.closest('[data-user-content]'))continue;
   const prior=attrs.get(el)||{};
   for(const key of ['placeholder','title','aria-label']){
    if(!el.hasAttribute(key))continue;
    const value=el.getAttribute(key);
    let info=prior[key];if(info&&info.shown===value&&info.language===language)continue;if(!info||info.shown!==value)info={raw:value,shown:value};
    const next=translate(info.raw,language);if(next!==value)el.setAttribute(key,next);
    prior[key]={raw:info.raw,shown:next,language};
   }
   attrs.set(el,prior);
  }
 }
 function observe(){
  if(typeof document==='undefined')return;
  let queued=false;
  const update=()=>{queued=false;let language='zh';try{language=typeof p==='function'?(p()?.language||'zh'):'zh'}catch{}apply(document.body,language)};
  new MutationObserver(()=>{if(!queued){queued=true;queueMicrotask(update)}}).observe(document.body,{childList:true,subtree:true,characterData:true});
  queueMicrotask(update);
 }
 return {translate,apply,observe,english};
})();
if(typeof module!=='undefined')module.exports=AppI18n;
else AppI18n.observe();
