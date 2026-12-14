# WhaleFlow · 鲸鲸有条

**An open-source desktop AI assistant for planning your day, staying focused, and taking breaks.**

WhaleFlow brings a daily planner, task manager, focus timer, break reminders, and habit tracking to macOS and Windows. Tell the assistant what you want to do, find room for it in your schedule, and pick up where you left off after a break. The GitHub repository is named **WhaleBreath**.

[Download for macOS](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-macOS-arm64.zip) · [Download for Windows](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/WhaleBreath-Setup-x64.exe) · [中文](README.md)

![WhaleFlow Today view on macOS with countdowns, an upcoming task, and daily briefings](docs/screenshots/today.jpeg)

## What you can do

- **Plan tasks and calendars.** See your schedule in three-day or weekly views, keep a backlog, track countdowns, and manage recurring tasks. With a connected model, ask the AI assistant to find free time, reschedule, or update several tasks. You can undo changes from the app.
- **Focus and take breaks.** Run focus sessions, set work and break intervals, and use quiet hours. Choose a desktop cat or a themed full-screen reminder if you want company when it is time to step away.
- **Build habits.** Track water, movement, stretching, and breaks. Set weekly goals and use the progress view to see what you have kept up with.
- **Keep research moving.** Organize project milestones, research goals, and supervisor feedback. Turn useful sources into reading tasks. Get a morning briefing for what's ahead and an evening recap for what to carry forward.

Core planning, break reminders, and the workday review run locally and require no account. The optional AI assistant supports several model providers and compatible endpoints. Plans are stored on each device. [Model configuration](docs/模型服务.md) · [Privacy and data](PRIVACY.md)

## Install

| Platform | Requirements and first launch |
| --- | --- |
| macOS | Apple silicon and macOS 14 or later. Unzip the download and drag `WhaleBreath.app` to Applications. |
| Windows | Windows 10 or 11 x64 with Microsoft Edge WebView2 Runtime. Run the installer, then open WhaleFlow from the Start menu. |

The Mac app uses an ad hoc signature and the Windows installer is unsigned. See the release page for current downloads and checksums. [Releases](https://github.com/Allen110-dyh/WhaleBreath/releases) · [SHA256 checksums](https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download/SHA256SUMS) · [Build from source](BUILD.md)

## Try it in two minutes

1. **Add something to your list.** Create a task in the planner, such as “Review the outline at 2 p.m. tomorrow.”
2. **Open the assistant and choose “Review today.”** See overdue tasks, schedule conflicts, your longest open block, and a suggested next step. After connecting a model, try “Can these two tasks fit into tomorrow?” to preview available slots.
3. **Set up a focus and break routine.** Choose an interval under the work and rest settings. When a reminder appears, write down the next small step before you get up.

The interface supports English and Simplified Chinese. Calendar integration and voice setup vary by platform. See the platform notes for details. [Mac and Windows feature comparison](docs/跨平台对照.md) · [Windows guide](windows/README.md)

## Star, fork, or contribute

If WhaleFlow helps you make room for focused work and real breaks, **give it a Star** at the top of the repository to save it for later. Want to adapt it, translate the docs, or build a feature? You are welcome to [fork WhaleFlow](https://github.com/Allen110-dyh/WhaleBreath/fork) and open a pull request.

Bug reports and feature ideas are welcome. When reporting a bug, include your OS, the app version, and a small example with sample data. [Issues](https://github.com/Allen110-dyh/WhaleBreath/issues)

WhaleFlow is released under the [MIT License](LICENSE).
