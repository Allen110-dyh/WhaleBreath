'use strict';

const ButlerDay = (() => {
 const W = typeof module === 'undefined' ? Whale : require('./core.js');
 const at = (day, clock = '00:00') => new Date(day + 'T' + clock);
 const stamp = ms => {
  const date = new Date(ms);
  return W.day(date) + ' ' + W.hh(date.getHours() * 60 + date.getMinutes());
 };
 const deadline = task => task.deadline ? +new Date(task.deadline.replace(' ', 'T')) : Infinity;
 const readDate = key => {
  const date = at(key);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(key) || !Number.isFinite(+date) || W.day(date) !== key) {
   throw Error('请给出有效日期。');
  }
  return date;
 };

 function reviewOffset(raw) {
  const text = raw.trim().toLowerCase().replace(/[。？！.?！]+$/, '');
  if (/^(?:帮我)?(?:看看|梳理|检查|盘点)?(?:今天|明天|后天)(?:的)?(?:安排冲突|日程复盘|日程体检|日程梳理|计划梳理|工作负荷|任务优先级|管家简报|有什么风险|有没有排太满)$/.test(text)) {
   return text.includes('后天') ? 2 : text.includes('明天') ? 1 : 0;
  }
  if (/^(?:review|check) (?:my )?(?:schedule|workload) (?:today|tomorrow)$/.test(text)) {
   return text.endsWith('tomorrow') ? 1 : 0;
  }
  return null;
 }

 function permitsBooking(text) {
  if (/预览|看看|建议|先.*不排|先.*别|不要|不修改|是否|会不会|仅讨论|只讨论|先只查|(?:preview|suggest|what if|don't|do not|only discuss)\b/i.test(text)) return false;
  return /排进|安排进|排到|安排到|排一下|帮我安排|帮我排|把.*(?:排在|安排在|放进)|^(?:please )?(?:schedule|fit|book)\b/i.test(text.trim());
 }

 function create(db, day, now, estimate, researchStart = 0) {
  const midnight = +readDate(day);
  const nextDay = W.shift(day, 1);
  const end = +at(nextDay);
  const horizon = Math.max(midnight, +now);
  const scheduled = [];
  for (const occurrence of [W.shift(day, -1), day]) {
   for (const task of W.on(db, occurrence)) {
    if (task.purpose || W.completed(task, occurrence)) continue;
    const start = +at(occurrence, task.time || '00:00');
    const stop = task.time ? start + (task.minutes || 15) * 60000 : +at(W.shift(occurrence, 1));
    if (stop > midnight && start < end) scheduled.push({task, start, end:stop});
   }
  }
  scheduled.sort((a,b) => a.start - b.start || a.end - b.end || a.task.id.localeCompare(b.task.id));
  const busy = scheduled.filter(row => row.task.time || row.task.kind === 'event');

  function freeIntervals(buffer = 0, additional = []) {
   const work = db.prefs.start || '09:30';
   const sleep = db.prefs.sleep || '23:45';
   const stop = sleep <= work ? end : +at(day, sleep);
   const padding = buffer * 60000;
   let cursor = Math.max(horizon, +at(day, work));
   const free = [];
   for (const entry of [...busy, ...additional].sort((a,b) => a.start - b.start || a.end - b.end)) {
    const edge = Math.min(entry.start - padding, stop);
    if (edge > cursor) free.push({start:cursor,end:edge});
    cursor = Math.max(cursor, entry.end + padding);
    if (cursor >= stop) return free;
   }
   if (cursor < stop) free.push({start:cursor,end:stop});
   return free;
  }

  function precedes(a, b) {
   return Number(deadline(b) < end) - Number(deadline(a) < end) ||
    Number(!!b.starred || !!b.star) - Number(!!a.starred || !!a.star) ||
    (a.priority || 2) - (b.priority || 2) ||
    (deadline(a) === deadline(b) ? 0 : deadline(a) - deadline(b)) ||
    (a.title === b.title ? a.id.localeCompare(b.id) : a.title < b.title ? -1 : 1);
  }
  function completed(task) {
   return (!task.repeat || task.repeat === '单次') && !!task.done?.length;
  }
  const byID = new Map(db.tasks.map(task => [task.id, task]));
  const pool = db.tasks.filter(task => !task.purpose && !task.date && !completed(task));
  const remainingToday = scheduled.filter(row => row.end > horizon).map(row => row.task);
  const priorities = [...new Map([...remainingToday, ...pool].map(task => [task.id, task])).values()]
   .filter(task => !task.dependsOn || completed(byID.get(task.dependsOn) || {}))
   .sort(precedes).slice(0, 3);
  const overdue = db.tasks.filter(task => !task.purpose && !completed(task) && deadline(task) < +now).sort(precedes);
  const conflicts = [];
  let active = [];
  for (const entry of busy.filter(row => row.end > horizon)) {
   active = active.filter(row => row.end > entry.start);
   for (const earlier of active) {
    if (conflicts.length < 6) conflicts.push([earlier, entry]);
   }
   active.push(entry);
   if (conflicts.length === 6) break;
  }
  const longest = Math.max(0, ...freeIntervals().map(row => Math.floor((row.end - row.start) / 60000)));

  function arrange(tasks, buffer) {
   const pending = tasks.slice().sort(precedes), placed = [], remaining = [];
   while (pending.length) {
    const index = pending.findIndex(task => !pending.some(row => row.id === task.dependsOn));
    if (index < 0) break;
    const [task] = pending.splice(index, 1);
    let earliest = Math.max(horizon, task.notBefore ? +new Date(task.notBefore.replace(' ', 'T')) : horizon);
    if (task.dependsOn) {
     const selection = placed.find(row => row.task.id === task.dependsOn);
     const prior = byID.get(task.dependsOn);
     if (selection) earliest = Math.max(earliest, selection.end);
     else if (!prior || !completed(prior)) {
      const priorEnd = prior?.date && prior.time && ['单次', undefined, ''].includes(prior.repeat)
       ? +at(prior.date, prior.time) + prior.minutes * 60000 : -Infinity;
      if (priorEnd < +now) { remaining.push({task, reason:'dependency'}); continue; }
      earliest = Math.max(earliest, priorEnd);
     }
    }
    if (task.domain === 0 && researchStart > 0) earliest = Math.max(earliest, +at(day, W.hh(researchStart)));
    const minutes = task.scheduling?.minutes ?? (task.minutes > 0 ? task.minutes : estimate(task));
    let matched = false;
    for (const gap of freeIntervals(buffer, placed)) {
     const start = Math.ceil(Math.max(earliest, gap.start) / 300000) * 300000;
     const finish = start + minutes * 60000;
     if (minutes > 0 && finish <= Math.min(gap.end, deadline(task))) {
      placed.push({task, start, end:finish});
      matched = true;
      break;
     }
    }
    if (!matched) remaining.push({task, reason:task.deadline ? 'deadline_or_capacity' : 'capacity'});
   }
   return {placed, remaining:[...remaining, ...pending.map(task => ({task, reason:'dependency'}))]};
  }

  function reviewText() {
   const english = db.prefs.language === 'en';
   const lines = [english ? day + ' · Longest open block ' + longest + ' min' : day + ' · 最长连续空档 ' + longest + ' 分钟'];
   if (conflicts.length) {
    const [a,b] = conflicts[0].map(row => row.task.title);
    lines.push(english ? 'Conflict: ' + a + ' and ' + b + '.' : '冲突：' + a + '与' + b + '重叠。');
   }
   if (overdue.length) {
    const names = overdue.slice(0, 3).map(task => task.title).join(english ? ', ' : '、');
    lines.push(english ? overdue.length + ' overdue: ' + names + '.' : overdue.length + ' 项已逾期：' + names + '。');
   }
   if (priorities.length) {
    const task = priorities[0], step = (task.steps || []).find(x => !x.date)?.title;
    lines.push(english ? 'Start with ' + task.title + (step ? ' → ' + step : '') + '.' :
     '建议先做「' + task.title + '」' + (step ? '，第一步是' + step : '') + '。');
   }
   return lines.join('\n');
  }
  return {priorities, overdue, conflicts, longest, arrange, reviewText};
 }

 function bookingText(proposal, staged, english) {
  const lines = [];
  if (staged) lines.push(english ? 'Scheduled:' : '已安排：');
  else if (proposal.placed.length) lines.push(english ? 'Available slots (preview):' : '空档预览，尚未安排：');
  for (const row of proposal.placed) lines.push(row.task.title + ' · ' + stamp(row.start) + '–' + stamp(row.end).slice(11));
  for (const {task,reason} of proposal.remaining) {
   const labels = {
    dependency: ['前置事项还没有可用的完成时间','prerequisite not ready'],
    deadline_or_capacity: ['截止前没有合适的连续空档','no fitting slot before its deadline'],
    capacity: ['当天没有合适的连续空档','no fitting slot']
   }[reason];
   lines.push(english ? task.title + ' stays unscheduled (' + labels[1] + ').' : '「' + task.title + '」仍未排期，' + labels[0] + '。');
  }
  return lines.join('\n');
 }

 return {create, readDate, reviewOffset, permitsBooking, stamp, bookingText};
})();

if (typeof module !== 'undefined') module.exports = ButlerDay;
