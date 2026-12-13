'use strict';
const GoalLines=(()=>{
 const number='[0-9一二三四五六七八九十两〇零]';
 const stamp='(?:([0-9〇零一二三四五六七八九]{4})\\s*(?:年|[./-])\\s*)?('+number+'{1,3})\\s*(?:月份?(?:\\s*('+number+'{1,3})\\s*[日号])?|[./-](\\d{1,2})(?![\\d./-]))(初|中旬|上旬|下旬|底|末)?(?:\\s*(上午|下午|中午|晚上|早上|凌晨)?\\s*(\\d{1,2})[:：](\\d{2}))?(?:之前|以前|前|为止|截止)?';
 const stage='(?:第?'+number+'{1,3}(?:个)?阶段|阶段'+number+'{1,3}|第'+number+'{1,3}步)';
 const follow='(?:后续|随后|接下来|之后|然后|最后再|下一步|(?:[\\p{Script=Han}A-Za-z0-9]{0,10}?)(?:完成|结束|通过|收尾|定稿|提交|验收|汇报|答辩|发表|送审|确认|录用|获批)(?:之|以)?后)';
 const prefix='(?:截至|截止至?|最迟于?|计划在|在|于)?';
 const split=new RegExp('[；;\\r\\n]+|[，,。][ \\t]*(?=(?:'+prefix+stamp+'|'+stage+'|'+follow+'))','u');
 const dateRE=new RegExp('(?<![\\d./-])'+prefix+'('+stamp+')','u'),stageRE=new RegExp('^'+stage,'u'),followRE=new RegExp('^'+follow,'u');
 const trim=s=>s.replace(/^[\s：:，,。；;]+|[\s：:，,。；;]+$/g,'');
 function n(s){
  if(!s)return null;if(/^\d+$/.test(s))return +s;
  const digits='零一二三四五六七八九',v=s.replaceAll('〇','零').replaceAll('两','二');
  if(!v.includes('十'))return Number(Array.from(v,x=>digits.indexOf(x)).join(''));
  const [a,b]=v.split('十');return (a?digits.indexOf(a):1)*10+(b?digits.indexOf(b):0);
 }
 function parse(raw,id){
  let text=raw.replace(/^(?:[-•·]\s*|[0-9]{1,2}[、)）]\s*|[0-9]{1,2}\.\s+)/,''),timing='',body=text,rank={type:'unscheduled'};
  let m=text.match(dateRE);
  if(m){
   const year=n(m[2]),month=n(m[3]),digits=(m[4]||'')+(m[5]||'');let day=0,minutes=-1,valid=month>=1&&month<=12;
   if(digits){day=n(digits);const y=year??2000,last=[31,(y%4===0&&(y%100!==0||y%400===0))?29:28,31,30,31,30,31,31,30,31,30,31][month-1];valid&&=day>=1&&day<=last}
   else day=({底:32,末:32,下旬:21,中旬:11})[m[6]]||0;
   if(m[8]){let h=+m[8],min=+m[9];valid&&=h<=23&&min<=59;if(['下午','晚上','中午'].includes(m[7])&&h<12)h+=12;if(m[7]==='凌晨'&&h===12)h=0;minutes=h*60+min}
   if(valid){
    rank={type:'date',year,month,day,minutes};timing=m[0];
    if(text.startsWith(timing))body=text.slice(timing.length);
    else if(trim(text.slice(m.index+timing.length).replace(/[)）]/g,''))==='')body=trim(text.slice(0,m.index).replace(/[(（]+$/,''));
    else timing='';
   }
  }
  if(rank.type!=='date'){
   m=text.match(stageRE);
   if(m){timing=m[0];body=text.slice(timing.length);rank={type:'stage',index:n(timing.replace(/[第个阶段步]/g,''))}}
   else if((m=text.match(followRE))){timing=m[0];body=text.slice(timing.length);rank={type:'follow'}}
  }
  body=trim(body);if(!body){body=text;timing=''}
  return {id,raw,timing,body,hasDate:rank.type==='date',rank};
 }
 function rows(source=''){
  const list=source.split(split).filter((x,i)=>i===0||true);
  // RegExp captures in the separator are omitted by replacing first.
  const pieces=source.replace(new RegExp(split.source,'gu'),'\n').split('\n').map(x=>x.trim()).filter(Boolean),rows=pieces.map(parse),years=new Set(),months=new Map();
  for(const r of rows)if(r.rank.type==='date'&&r.rank.year!=null){years.add(r.rank.year);const a=months.get(r.rank.month)||new Set();a.add(r.rank.year);months.set(r.rank.month,a)}
  const groups=[];
  for(const row of rows){
   const r=row.rank;let key=[2,0,row.id];
   if(r.type==='date'){const candidates=months.get(r.month)||years;const year=r.year??(candidates.size===1?[...candidates][0]:10000);key=[0,((year*13+r.month)*33+r.day)*1441+r.minutes,row.id]}
   else if(r.type==='stage')key=[1,r.index,row.id];
   else if(r.type==='follow'&&groups.length){groups.at(-1).rows.push(row);continue}
   groups.push({key,rows:[row]});
  }
  groups.sort((a,b)=>a.key[0]-b.key[0]||a.key[1]-b.key[1]||a.key[2]-b.key[2]);
  return groups.flatMap(x=>x.rows);
 }
 return {rows,number:n};
})();
if(typeof module!=='undefined')module.exports=GoalLines;
