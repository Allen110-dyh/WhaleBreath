<h1 align="center">小鲸换气 WhaleBreath</h1>

<p align="center">
  <strong>给懒惰的 J 人，也给想变得更强的你</strong><br>
  爱做规划，懒得填日历？跟小鲸说。
</p>

<p align="center">
  <a href="https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-macOS-arm64.zip"><strong>下载 Mac 版</strong></a>
  · <a href="https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-Setup-x64.exe"><strong>下载 Windows 预览版</strong></a>
</p>

<p align="center">
  <a href="#安装">安装</a> · <a href="#先试两分钟">上手</a> · <a href="#功能截图">截图</a> · <a href="#课题对话">课题</a> · <a href="#两端功能">对比</a> · <a href="#按需接入-ai">AI</a>
</p>

<p align="center">
  <a href="docs/screenshots/today.jpeg"><img src="docs/screenshots/today.jpeg" width="384" alt="今日 · 倒数日、下一项待办、明天的建议安排和早晚报摘要"></a>
</p>

<p align="center"><sub>macOS 版界面 · 点击截图可查看大图<br>日程、课题、天气、资讯和健康记录均为虚构示例。</sub></p>

## 安装

**Mac**　适用于搭载 Apple 芯片、运行 macOS 14 或更新版本的电脑。解压后，将 `WhaleBreath.app` 拖到「应用程序」，双击打开。

**Windows 预览版**　适用于 Windows 10 / 11 x64。双击安装程序即可安装到当前用户目录并启动。之后从开始菜单打开 WhaleBreath，无需安装 Go 或提供管理员权限。

<details>
<summary>其他安装方式、签名与文件校验</summary>

- Mac 用户也可以下载并解压[源码包](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-source.zip)，双击 `macos/安装小鲸.command`，脚本会下载、校验并安装到个人应用程序目录。
- Mac 版使用本地临时签名，尚未通过 Apple 公证。Windows 版尚无商业代码签名。首次运行可能出现系统提示，请保留系统安全保护并核对下载来源。
- [全部版本](https://github.com/Allen110-dyh/WhaleBreath/releases) · [下载 SHA256 校验表](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/SHA256SUMS) · [从源码构建](BUILD.md)

</details>

## 先试两分钟

小鲸换气能帮你安排日程，也会在久坐时提醒你起身。基础功能可离线使用，无需注册。

1. **记一件事。** Mac 在「计划」输入“明天下午两点整理读书卡片”。Windows 在「待办」填入事项，时间填 `14:00` 表示下一次下午两点，留空即可先记入未排期清单。
2. **加一个倒数日。** 试试“读书分享会”。Mac 在「今日 → 倒数日」点「添加」，Windows 在「倒数日」输入日期，例如 `2030-05-01`。
3. **设好休息间隔。** 打开应用后自动计时。Mac 在「设置 → 作息提醒」、Windows 在「设置」调整时长。提醒出现时，写下回来要做的第一步，再起身走走。

**每天 00:00–09:00 按本机时间静音。** 关闭主窗口后仍会在后台提醒。要完全退出，请使用 Mac 菜单栏或 Windows 系统托盘。

## 功能截图

<p align="center">
  <a href="#用一句话改期">改期</a> · <a href="#从早报到晚报">简报</a> · <a href="#把资料变成待办">待办</a> · <a href="#课题对话">课题</a> · <a href="#健康与主题">健康</a> · <a href="#主题全屏催休息">休息</a>
</p>

### 用一句话改期

在「随口说」里把分享提纲从下午两点改到四点，再看三日视图。时间变成 **16:00–17:00**，原来的一小时保留了。

<p align="center">
  <a href="docs/screenshots/assistant.jpeg"><img src="docs/screenshots/assistant.jpeg" width="384" alt="随口说 · 在同一段对话里改期或撤销"></a>
  <a href="docs/screenshots/three-day.jpeg"><img src="docs/screenshots/three-day.jpeg" width="384" alt="三日视图 · 核对新的时间段和未排期待办"></a>
</p>

### 从早报到晚报

**早报**列出上午十点的照片筛选任务、阅读重点和三条示例资讯。**晚报**回顾当天完成的 3 项安排、4 杯水和 30 分钟活动，提醒你明天还书、核对照片说明。

<p align="center">
  <a href="docs/screenshots/morning.jpeg"><img src="docs/screenshots/morning.jpeg" width="384" alt="早报 · 今日重点、倒数日与示例资讯"></a>
  <a href="docs/screenshots/evening.jpeg"><img src="docs/screenshots/evening.jpeg" width="384" alt="晚报 · 完成回顾、饮水、运动和明日安排"></a>
</p>

### 把资料变成待办

在早报的「城市老地图对照工具」下点「加入阅读待办」，稍后就能在「计划 → 待办 → 未排期」找到它。

<p align="center">
  <a href="docs/screenshots/reading-task.jpeg"><img src="docs/screenshots/reading-task.jpeg" width="384" alt="未排期清单 · 从早报加入的阅读任务"></a>
  <a href="docs/screenshots/projects.jpeg"><img src="docs/screenshots/projects.jpeg" width="384" alt="科研档案 · 按阶段查看研究目标和下一步"></a>
</p>

### 课题对话

<p align="center">
  <a href="docs/screenshots/research-conversation.jpeg"><img src="docs/screenshots/research-conversation.jpeg" width="384" alt="建课题、记录当前进展、按日期拆分三个研究目标"></a>
  <a href="docs/screenshots/research-recap.jpeg"><img src="docs/screenshots/research-recap.jpeg" width="384" alt="补充导师反馈、卡点和下一步，追问上次做到哪里"></a>
</p>

### 健康与主题

试着把“我想多读书”变成“每周读书 3 天”。在「健康与成长」设好周目标，周末看看自己读了几天。想换个伙伴，就到「设置 → 通用与外观」选一只猫或晴海主题。

<p align="center">
  <a href="docs/screenshots/health.jpeg"><img src="docs/screenshots/health.jpeg" width="384" alt="健康与成长 · 科研、体能、自护、休息和阅读的周进度"></a>
  <a href="docs/screenshots/themes.jpeg"><img src="docs/screenshots/themes.jpeg" width="384" alt="通用与外观 · 六个主题、桌面小猫和互动声音"></a>
</p>

### 主题全屏催休息

小猫追球，或是海水带着鲸群漫上桌面。动画覆盖整个显示器，鼠标可以点穿。缩小主窗口，依然能看到提醒。

<p align="center">
  <a href="docs/screenshots/cat-break.jpeg"><img src="docs/screenshots/cat-break.jpeg" width="384" alt="小猫拆家 · 松针追逐毛线球，玩具逐渐铺满桌面"></a>
  <a href="docs/screenshots/ocean-break.jpeg"><img src="docs/screenshots/ocean-break.jpeg" width="384" alt="晴海涨潮 · 海水、气泡、鱼群和鲸"></a>
</p>

Mac 在「设置 → 作息提醒」、Windows 在「设置」点 **「加速预览 12 秒」**。预览会加快场景变化，不改变小猫的跑动速度，也不计入休息记录。

<details>
<summary>展开查看提醒节奏、推迟和关闭方式</summary>

默认宽限 10 分钟。持续操作电脑时，提醒会逐步增强。

| 提醒后 | 小猫的动作 |
| --- | --- |
| 前 6 秒 | 留时间写下回来要做的第一步 |
| 6 秒至 1 分钟 | 小猫追着一个球跑 |
| 1 至 3 分钟 | 毛线球、小鱼和星星逐渐增加到 54 件 |
| 3 至 10 分钟 | 玩具保持上限，继续提醒 |
| 满 10 分钟 | 自动进入休息计时 |

可以立即休息、推迟或紧急跳过。推迟不延长本轮宽限。想保留普通提醒时，关闭全屏催休息即可。

- **Mac** 可设置 1–10 分钟宽限，短宽限会相应压缩各阶段。猫主题下，隐藏小猫或让它睡觉会暂停追球。晴海主题独立于桌面猫设置。受保护的会议、播放或离席期间会暂缓动画。系统开启「减少动态效果」后，猫保持静止，玩具仍会逐步出现。原先选择直接休息的用户会保留该偏好。
- **Windows** 固定宽限 10 分钟，使用橘白猫，奔跑和拍球共 88 个姿势。根据键鼠闲置和前台全屏窗口避让，暂不支持 Mac 版的会议与视频识别。

</details>

## 两端功能

| 功能 | macOS | Windows 预览版 |
| --- | --- | --- |
| 工作与休息 | 计时、前台情境、离席识别 | 键鼠闲置识别，默认工作 50 分钟、休息 5 分钟 |
| 计划与倒数日 | 课题、阶段目标、三日和周视图、撤销 | 今日清单、每日重复、日期排序、单步撤销 |
| AI 助手 | 多服务商、对话规划、资料检索、按需播报 | OpenAI、DeepSeek、提问与批量待办预览 |
| 陪伴与提醒 | 桌面宠物、追球、涨潮、语音 | 追球提醒、可选系统提示音 |
| 记录与联动 | 五维雷达、日历、新闻、健康导入 | 暂未提供 |
| 默认快捷键 | `⌥ ⇧ 空格` 录音，`⌥ 空格` 打开指令条 | `Ctrl + Shift + K` 打开今日 |

Mac 可在「设置 → 声音与播报」换键。Windows 快捷键被占用时，可从托盘打开应用。

两端分别保存本地数据，暂不自动同步。Mac 版使用项目自绘的小鲸和猫咪，不附带第三方角色图、试听文件或语音模型。部分功能需另行授权或安装运行环境。Windows 版使用原生 Win32 界面，仍需更多真机反馈。

## 按需接入 AI

基础计划和休息提醒无需密钥。云端 AI 费用由自己的服务商账户承担。**请勿在聊天、截图、反馈或仓库中粘贴密钥。**

**Mac**

1. 在「今日 → 选择模型」选服务商，输入自己的密钥，读取模型列表并选中可用的对话模型。
2. 需要语音时，在「设置 → 声音与播报」配置。首次录音再授权麦克风。[离线语音配置](BUILD.md#可选普通话运行环境)
3. 新闻采集和前台使用历史默认关闭，可按需开启。

**Windows**

1. 在「设置」选择服务商，输入密钥，点「读取模型」。选中支持聊天的模型，再点「保存模型」。
2. 在「AI 助手」输入“明天九点整理照片，十点散步，帮我加入待办”。核对预览后点「将预览加入计划」。
3. 停用服务时，可点「移除本机密钥」。

连接失败时，先检查网络、账户额度、服务商和模型权限。切换服务商时需使用对应的密钥。

## 更新与反馈

- **升级**　退出旧版，再下载同平台新版。Mac 只替换应用，Windows 重新运行安装程序。保留个人数据目录可沿用设置和计划。回退前请备份数据，旧版可能不兼容新版格式。
- **反馈**　[提交问题或建议](https://github.com/Allen110-dyh/WhaleBreath/issues)。请提供系统版本、软件版本和能复现问题的虚构示例，先移除私人信息。

[隐私与数据](PRIVACY.md) · [构建与升级](BUILD.md) · [MIT 许可](LICENSE) · [第三方资源](macos/Resources/ThirdParty/NOTICE.md) · [猫咪音效](macos/Resources/CatSounds/SOURCE.txt)
