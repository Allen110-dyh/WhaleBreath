# 随应用分发的开源资源

离线普通话使用 [Kokoro 1.1 中文模型](https://huggingface.co/hexgrad/Kokoro-82M-v1.1-zh) 与本机 [sherpa-onnx](https://k2-fsa.github.io/sherpa/onnx/tts/all/Chinese-English/kokoro-multi-lang-v1_1.html) 运行环境。模型文件独立安装在小鲸的 SpeechRuntime 目录，原始许可证、下载来源和文件校验值保存在 `kokoro-zh-v1_1/LICENSE` 与 `kokoro-zh-v1_1/manifest.json`。

- **chrono-node 2.10.3** 提供离线简体中文自然语言时间解析。上游提交为 `d4fe7e39015c818b271d74789fb96f74777421d0`。分发文件 `chrono-zh.js` 包含该版本中文入口所引用的 CommonJS 模块，通过 JavaScriptCore 运行。使用 MIT 许可证。[上游版本](https://github.com/wanasit/chrono/tree/d4fe7e39015c818b271d74789fb96f74777421d0) · [完整许可](chrono-LICENSE.txt)
- **Stretchly v1.22.1** 提供 `stretchly-ideas.json` 中的 12 条短休息中文提示，保留原提示 ID 和原文。源文件 SHA-256 为 `eed8e11489e41199dea9585ecb6de23f9cae4a7cbd0fd8e7ce3f06d5a3fc1952`。使用 BSD 2-Clause 许可证。[此版本中文原文](https://github.com/hovancik/stretchly/blob/d150ac4c97da1ce20f4858389fc6790db52a6402/app/locales/zh-CN.json) · [完整许可](stretchly-LICENSE.txt)

项目中的 `Tools/VendorAssistant.py` 从 chrono-node 的 npm 发布包和上述 Stretchly 源文件生成这些资源。chrono-node 发布包的 SHA-512 为 `sha512-MOfrzXgSMZTH4SZ5gyRKQCVwiCrCKY+uYkSJiWoRLXS88DA6WGJm8UjgS+VVEuUQeew/UUXaxrO+SeDn/WCisg==`。[npm 发布包](https://registry.npmjs.org/chrono-node/-/chrono-node-2.10.3.tgz)

ActivityWatch 使用独立运行的本机服务，通过其公开的 REST API 读取本机键鼠活跃区间。[ActivityWatch API](https://docs.activitywatch.net/en/latest/api/rest.html)

Online voice: edge-tts 7.4.2 is installed separately from https://github.com/rany2/edge-tts and retains its package licenses (LGPL-3.0-only AND MIT). The lightweight installer uses a checksum-pinned uv release from https://github.com/astral-sh/uv and managed Python from python-build-standalone. No voice account, key or local TTS model is included.
