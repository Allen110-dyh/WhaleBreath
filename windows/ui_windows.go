package main

import (
	"fmt"
	"strconv"
	"time"
)

const (
	child = 0x50000000
	tab   = 0x10000
)

var pages = []string{"今日", "待办", "目标", "倒数日", "AI 助手", "设置"}
var view = 0
var ctl = map[int]uintptr{}
var visible = map[int][]int{}
var ids []int
var screen []Entry
var listNow string
var editing int
var busy, registered bool

func item(id int, cls, label string, x, y, width, height int, flags uintptr, on ...int) uintptr {
	ex := uintptr(0)
	if cls == "EDIT" || cls == "LISTBOX" {
		ex = 0x200
	}
	h := create(mainWindow, cls, label, child|flags, ex, x, y, width, height, id)
	ctl[id] = h
	if len(on) > 0 {
		ids = append(ids, id)
		for _, p := range on {
			visible[p] = append(visible[p], id)
		}
	}
	return h
}
func button(id int, label string, x, y, width int, on ...int) uintptr {
	return item(id, "BUTTON", label, x, y, width, 34, tab, on...)
}
func label(id int, s string, x, y, width int, on ...int) uintptr {
	return item(id, "STATIC", s, x, y, width, 26, 0, on...)
}
func field(id, x, y, width int, flags uintptr, on ...int) uintptr {
	return item(id, "EDIT", "", x, y, width, 31, tab|0x80|flags, on...)
}
func checked(id int) bool { return send(ctl[id], 0xf0, 0, 0) == 1 }
func mark(id int, value bool) {
	v := 0
	if value {
		v = 1
	}
	send(ctl[id], 0xf1, u(v), 0)
}
func enable(id int, value bool) {
	v := 0
	if value {
		v = 1
	}
	call("EnableWindow", ctl[id], u(v))
}
func buildUI() {
	send(label(1, "小鲸换气", 22, 20, 144), 0x30, titleFont, 1)
	for i, s := range pages {
		button(10+i, s, 18, 84+i*49, 123)
	}
	button(16, "退出小鲸", 18, 523, 123)
	send(label(2, "", 175, 19, 600), 0x30, titleFont, 1)
	label(3, "", 176, 55, 627)
	label(4, "", 176, 541, 628)
	item(20, "LISTBOX", "", 176, 102, 610, 265, tab|0x200000|0x101, 0, 1, 2, 3)
	button(21, "完成 / 恢复", 176, 374, 120, 0, 1, 2)
	button(22, "修改", 307, 374, 90, 0, 1, 2, 3)
	button(23, "删除", 409, 374, 90, 0, 1, 2, 3)
	button(24, "撤销上次编辑", 630, 374, 156, 0, 1, 2, 3, 4)
	label(25, "", 176, 423, 610, 0, 1, 2, 3)
	field(26, 176, 452, 273, 0, 0, 1, 2, 3)
	field(27, 459, 452, 195, 0, 0, 1, 2, 3)
	button(28, "添加", 665, 450, 121, 0, 1, 2, 3)
	item(29, "BUTTON", "每天重复", 176, 494, 116, 31, tab|3, 0, 1)
	button(30, "喝水 +1", 473, 494, 120, 0)
	button(31, "现在休息", 609, 494, 177, 0)
	button(32, "取消修改", 310, 494, 123, 0, 1, 2, 3)
	label(40, "只发送本次输入和本地时间。配置模型后可提问或拆分待办。", 176, 101, 610, 4)
	item(41, "EDIT", "", 176, 142, 610, 92, tab|0x1004|0x40|0x200000, 4)
	button(42, "发送", 650, 245, 136, 4)
	label(43, "示例　明天上午九点读书，下午三点去散步", 176, 250, 464, 4)
	item(44, "EDIT", "", 176, 293, 610, 177, tab|0x804|0x40|0x200000, 4)
	button(45, "将预览加入计划", 176, 488, 180, 4)
	label(50, "节奏   ·   工作 5–120 分钟，休息 1–10 分钟", 176, 100, 610, 5)
	field(51, 176, 135, 86, 0, 5)
	field(52, 278, 135, 86, 0, 5)
	item(53, "BUTTON", "提示音（零点至九点静音）", 387, 137, 261, 30, tab|3, 5)
	button(54, "保存节奏", 661, 135, 125, 5)
	label(55, "AI 服务   ·   可选，密钥保存在本机当前 Windows 账户下", 176, 207, 610, 5)
	item(56, "COMBOBOX", "", 176, 246, 145, 135, tab|3|0x200000, 5)
	textMessage(ctl[56], 0x143, "OpenAI")
	textMessage(ctl[56], 0x143, "DeepSeek")
	field(57, 334, 245, 302, 0x20, 5)
	button(58, "读取模型", 651, 244, 135, 5)
	item(59, "COMBOBOX", "", 176, 302, 460, 230, tab|3|0x200000, 5)
	button(60, "保存模型", 651, 300, 135, 5)
	button(61, "移除本机密钥", 176, 352, 160, 5)
	label(62, "", 176, 411, 610, 5)
	label(63, "关闭窗口后留在托盘，右击托盘图标可完全退出。", 176, 451, 610, 5)
	label(64, "", 176, 492, 610, 5)
	item(65, "BUTTON", "小猫拆家催休息（宽限 10 分钟）", 176, 173, 419, 28, tab|3, 5)
	mark(65, !data.DisableYarn)
	button(66, "加速预览 12 秒", 638, 170, 148, 5)
	set(ctl[51], strconv.Itoa(data.Work))
	set(ctl[52], strconv.Itoa(data.Rest))
	mark(53, data.Voice)
	i := 0
	if data.Provider == "DeepSeek" {
		i = 1
	}
	send(ctl[56], 0x14e, u(i), 0)
	if data.Model != "" {
		textMessage(ctl[59], 0x143, data.Model)
		send(ctl[59], 0x14e, 0, 0)
	}
	enable(45, false)
}
func resetInput() {
	editing = 0
	set(ctl[26], "")
	set(ctl[27], "")
	mark(29, false)
	set(ctl[28], "添加")
	show(ctl[32], false)
}
func switchTo(index int) {
	if index != 5 && !animation.preview.IsZero() {
		stopYarn()
	}
	for _, id := range ids {
		show(ctl[id], false)
	}
	view = index
	for _, id := range visible[view] {
		show(ctl[id], true)
	}
	for i := range pages {
		enable(10+i, i != view)
	}
	set(ctl[2], pages[view]+"    "+time.Now().Format("01 月 02 日"))
	resetInput()
	if view < 4 {
		hint := []string{"待办名称    ·    时间可留空，或填 14:30、2027-05-01 14:30", "待办名称    ·    每天重复只填 HH:MM。单次只填日期默认 09:00。", "研究目标    ·    可填日期 YYYY-MM-DD，按日期排序", "纪念日名称    ·    日期 YYYY-MM-DD"}[view]
		set(ctl[25], hint)
	}
	if registered {
		set(ctl[64], "Ctrl + Shift + K 打开计划")
	} else {
		set(ctl[64], "快捷键被占用，请使用托盘图标打开")
	}
	refresh()
}
func refresh() {
	now := time.Now()
	if view < 4 {
		screen = data.list(pages[view], now)
		send(ctl[20], 0x184, 0, 0)
		for _, e := range screen {
			textMessage(ctl[20], 0x180, e.label(now))
		}
		if len(screen) == 0 {
			textMessage(ctl[20], 0x180, "  这里还没有事项，在下方添加第一条吧。")
		}
	}
	model := "云端未配置"
	if data.Model != "" {
		model = data.Provider + "  ·  " + data.Model
	}
	set(ctl[62], model)
	listNow = now.Format(dateLayout)
	updateClock(now)
}
func updateClock(now time.Time) {
	st := data.Days[now.Format(dateLayout)]
	text := fmt.Sprintf("连续工作 %d / %d 分钟", rhythm.Active/60, data.Work)
	if now.Before(rhythm.Until) {
		text = fmt.Sprintf("正在休息   剩余 %d 秒", int(rhythm.Until.Sub(now).Seconds()))
	}
	if quiet(now) {
		text += "    ·    夜间静音"
	}
	if now.Format(dateLayout) != listNow {
		set(ctl[2], pages[view]+"    "+now.Format("01 月 02 日"))
		refresh()
		return
	}
	set(ctl[3], text)
	set(ctl[4], fmt.Sprintf("今日累计 %d 分钟     喝水 %d 次     休息 %d 次     跳过 %d 次", st.Minutes, st.Water, st.Breaks, st.Skips))
	enable(24, undo != nil)
}
func selected() int {
	n := int(int32(send(ctl[20], 0x188, 0, 0)))
	if n >= 0 && n < len(screen) {
		for i, e := range data.Entries {
			if e.ID == screen[n].ID {
				return i
			}
		}
	}
	alert("请先选中一条内容")
	return -1
}
func editCommand(id int) {
	if id == 28 {
		k := pages[view]
		if view == 0 {
			k = "待办"
		}
		idx := -1
		if editing != 0 {
			for i, e := range data.Entries {
				if e.ID == editing {
					k = e.Kind
					idx = i
				}
			}
			if idx < 0 {
				resetInput()
				return
			}
		}
		next := data
		next.Entries = append([]Entry(nil), data.Entries...)
		if err := next.add(k, read(ctl[26]), read(ctl[27]), checked(29), time.Now()); err != nil {
			alert(err.Error())
			return
		}
		if idx >= 0 {
			updated := next.Entries[len(next.Entries)-1]
			old := data.Entries[idx]
			updated.ID = old.ID
			if updated.When == old.When && updated.Daily == old.Daily {
				updated.Done = old.Done
				updated.Last = old.Last
			}
			next.Entries[idx] = updated
			next.Entries = next.Entries[:len(next.Entries)-1]
		}
		if commit(next, true) {
			resetInput()
		}
		return
	}
	i := selected()
	if i < 0 {
		return
	}
	e := data.Entries[i]
	if id == 22 {
		if view == 0 && e.Kind != "待办" {
			if e.Kind == "目标" {
				switchTo(2)
			} else {
				switchTo(3)
			}
		}
		editing = e.ID
		set(ctl[26], e.Title)
		set(ctl[27], e.When)
		mark(29, e.Daily)
		set(ctl[28], "保存修改")
		show(ctl[32], true)
		return
	}
	next := data
	next.Entries = append([]Entry(nil), data.Entries...)
	if id == 21 {
		if e.Kind == "倒数日" {
			alert("倒数日按日期自动计算")
			return
		}
		today := time.Now().Format(dateLayout)
		next.Entries[i].Done = !e.closed(today)
		if e.Daily {
			next.Entries[i].Last = today
		}
	} else {
		next.Entries = append(next.Entries[:i], next.Entries[i+1:]...)
	}
	if commit(next, true) {
		resetInput()
	}
}
