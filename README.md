<h1 align="center">鲸鲸有条 WhaleFlow</h1>

<p align="center">
  <strong>开源桌面 AI 管家，帮你排好一天，也记得让你休息。</strong><br>
  一句话记待办、改日程、找空档。从论文和课题到日常专注、久坐提醒和习惯追踪，都可以交给小鲸。
</p>

<p align="center">
  <a href="https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-macOS-arm64.zip"><strong>下载 Mac 版</strong></a>
  · <a href="https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-Setup-x64.exe"><strong>下载 Windows 版</strong></a>
  · <a href="README.en.md"><strong>English</strong></a>
</p>

<p align="center">
  <a href="#你可以用它做什么">功能</a> · <a href="#安装">安装</a> · <a href="#先试两分钟">上手</a> · <a href="#功能截图">截图</a> · <a href="#按需接入-ai">AI 配置</a> · <a href="#支持与贡献">Star &amp; Fork</a>
</p>

<p align="center">
  <a href="docs/screenshots/today.jpeg"><img src="docs/screenshots/today.jpeg" width="384" alt="今日 · 倒数日、下一项待办、明天的建议安排和早晚报摘要"></a>
</p>

<p align="center"><sub>macOS 版界面 · 点击截图可查看大图<br>日程、课题、天气、资讯和健康记录均为虚构示例。</sub></p>

## 你可以用它做什么

**鲸鲸有条（WhaleFlow，GitHub 仓库名 WhaleBreath）** 是面向 macOS 和 Windows 的本地优先个人工作台。如果你常在项目、写作和零散待办之间切换，小鲸可以帮你把事情排清楚，再为专注和休息留出时间。

- **日程规划与待办管理**。查看三日或周日历，管理重复任务与倒数日。在「随口说」里让小鲸找空档、改期或批量调整，做错了可以撤销。
- **专注计时与久坐提醒**。按自己的工作和休息节奏设置提醒，支持定时静音。也可以选一只桌面猫，起身前看它追会儿毛线球。
- **习惯追踪与复盘**。记录饮水、运动、拉伸和休息，设定每周目标，看看哪些习惯正在坚持。
- **科研课题与早晚简报**。整理研究目标、阶段进度和导师反馈，将有来源的资料转成阅读待办。早报看今天做什么，晚报回顾完成情况并准备明天。

基础计划、休息提醒和管家简报可离线使用，无需注册。连接模型后，可以通过文字或语音把更复杂的安排交给小鲸。

## 安装

**Mac**　适用于搭载 Apple 芯片、运行 macOS 14 或更新版本的电脑。解压后，将 `WhaleBreath.app` 拖到「应用程序」，双击打开。

**Windows 版**　适用于 Windows 10 / 11 x64，需 Microsoft Edge WebView2 运行时。双击安装程序即可安装到当前用户目录并启动。之后从开始菜单打开「鲸鲸有条」，无需安装 Go 或提供管理员权限。

<details>
<summary>其他安装方式、签名与文件校验</summary>

- Mac 用户也可以下载并解压[源码包](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-source.zip)，双击 `macos/安装小鲸.command`，脚本会下载、校验并安装到个人应用程序目录。
- Mac 版使用本地临时签名，尚未通过 Apple 公证。Windows 版尚无商业代码签名。首次运行可能出现系统提示，请保留系统安全保护并核对下载来源。
- [全部版本](https://github.com/Allen110-dyh/WhaleBreath/releases) · [下载 SHA256 校验表](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/SHA256SUMS) · [从源码构建](BUILD.md)

</details>

## 先试两分钟

鲸鲸有条能帮你安排日程，也会在久坐时提醒你起身。基础功能可离线使用，无需注册。

1. **记一件事。** 在「计划」添加一个待办，或者连接模型后对小鲸说「明天下午两点整理读书卡片」。
2. **看看今天先做什么。** 在「随口说」输入「今天管家简报」，查看冲突、逾期事项和最长连续空档。也可以在「今日 → 倒数日」加上交稿、答辩或出发的日期。
3. **设好休息间隔。** 在「设置 → 作息提醒」调整工作与休息时长。提醒出现时，写下回来要做的第一步，再起身走走。

**定时静音默认 00:00–09:00，可在「设置 → 声音与播报」调整或关闭。** 支持跨夜和全天静音，文字提醒保留。 关闭主窗口后仍会在后台提醒。要完全退出，请使用 Mac 菜单栏或 Windows 系统托盘。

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
- **Windows** 可选普通提醒、主题动画和自动休息，宽限可调。工作时五只主题猫对应五种花色，晴海时改为桌面涨潮。依据前台进程、切换和全屏状态避让，浏览器内单个标签的媒体情况无法保证识别。

</details>

## 两端功能

| 功能 | macOS | Windows 版 |
| --- | --- | --- |
| 工作与休息 | 计时、前台情境、离席识别 | 专注与离席识别、活动时间线、合并提醒、全屏休息 |
| 计划与倒数日 | 课题、阶段目标、三日和周视图、撤销 | 待办、三日 / 周 / 月、课题、目标、重复、拖动、撤销 |
| AI 助手 | 多服务商、对话规划、资料检索、按需播报 | 同类多服务商、随口说、计划与设置操作、资料检索 |
| 陪伴与提醒 | 桌面宠物、追球、涨潮、语音 | 桌面互动猫、追球与涨潮、语音录入与朗读 |
| 记录与联动 | 五维雷达、日历、新闻、健康导入 | 五维雷达、ICS、经典 Outlook 读取、RSS、训练导入 |
| 默认快捷键 | `⌥ ⇧ 空格` 录音，`⌥ 空格` 打开指令条 | `Ctrl + Shift + K` 打开助手，`Ctrl + Shift + R` 录音 |

Mac 可在「设置 → 声音与播报」换键。Windows 快捷键被占用时，可从托盘打开应用。

两端分别保存本地数据，暂不自动同步。Mac 版使用项目自绘的小鲸和猫咪，不附带第三方角色图、试听文件或语音模型。部分功能需另行授权或安装运行环境。Windows 版使用原生 Win32 窗口、托盘与桌面动画，WebView2 渲染内置界面，不启动本地网站。系统日历与语音接口因平台而异。[Windows 操作指南](windows/README.md)

模型接入与自定义接口详见[模型服务配置](docs/模型服务.md)，逐项对照范围见[两端功能与验证](docs/跨平台对照.md)。

## 按需接入 AI

基础计划和休息提醒无需密钥。云端 AI 费用由自己的服务商账户承担。**请勿在聊天、截图、反馈或仓库中粘贴密钥。**

**Mac**

1. 在「今日 → 选择模型」选服务商，输入自己的密钥，读取模型列表并选中可用的对话模型。
2. 需要语音时，在「设置 → 声音与播报」配置。默认使用微软 Edge 在线晓晓（1.15 倍速），首次自动准备朗读环境，无需密钥。首次录音再授权麦克风。[离线语音配置](BUILD.md#可选普通话运行环境)
3. 新闻采集和前台使用历史默认关闭，可按需开启。

**Windows**

1. 打开「今日 → 选择模型」，选服务商，输入自己的密钥，点「刷新列表」。从可用列表中选择对话模型。
2. 用右上角「随口说」安排“明天上午九点整理照片，十点散步”，然后试试“把整理照片改到下午四点”。检查时间回执，误操作可以撤销。
3. 在「设置 → 智能管家」选择自动执行、重排前确认或纯顾问模式。云端会收到输入和最近的对话上下文，附加计划摘要需要主动开启。

连接失败时，先检查网络、账户额度、服务商和模型权限。切换服务商时需使用对应的密钥。

## 更新与反馈

- **升级**　退出旧版，再下载同平台新版。Mac 只替换应用，Windows 重新运行安装程序。保留个人数据目录可沿用设置和计划。回退前请备份数据，旧版可能不兼容新版格式。
- **反馈**　[提交问题或建议](https://github.com/Allen110-dyh/WhaleBreath/issues)。请提供系统版本、软件版本和能复现问题的虚构示例，先移除私人信息。

## 支持与贡献

如果小鲸帮你少填了几次日历，或者让你忙起来也记得休息，欢迎在仓库右上角 **点个 Star 收藏项目**。想动手改功能、翻译文档或做自己的版本，欢迎 [Fork 本仓库](https://github.com/Allen110-dyh/WhaleBreath/fork) 并提交 Pull Request。

[隐私与数据](PRIVACY.md) · [构建与升级](BUILD.md) · [MIT 许可](LICENSE) · [第三方资源](macos/Resources/ThirdParty/NOTICE.md) · [猫咪音效](macos/Resources/CatSounds/SOURCE.txt)

每版变更和对应的测试范围见 [GitHub Releases](https://github.com/Allen110-dyh/WhaleBreath/releases)。
