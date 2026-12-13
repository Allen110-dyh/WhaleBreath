# 开发与发布

## 从源码构建

普通使用者直接使用 [README](README.md) 中的安装包即可。

### macOS

需 macOS 14 以上、Apple Command Line Tools、Swift 6 编译器和 Python 3.10 以上。工程按 Swift 5 语言模式编译。在公开源码根目录运行以下命令。

```sh
bash macos/check.sh
bash macos/build.sh
```

检查使用临时目录验证全新存档、默认隐私选项、研究目标排序和保存后重开。构建产物为 `dist/WhaleBreath-macOS-arm64.zip`，在 Intel Mac 上本地构建则使用 x86_64 后缀。正式发布脚本目前只接收 Apple 芯片 Mac 包。

### 可选普通话运行环境

Mac 基础功能不依赖 Python 语音环境。选用联网 Edge 语音时，在终端创建本机独立环境。联网合成会把朗读文字发给服务商。

```sh
runtime="$HOME/Library/Application Support/WhaleBreath/SpeechRuntime"
python3 -m venv "$runtime/python"
"$runtime/python/bin/python" -m pip install edge-tts
```

离线普通话是独立可选项。先创建上述虚拟环境。根据[上游说明](macos/Resources/ThirdParty/NOTICE.md)核对模型许可与空间需求后，在项目根目录选择安装。

```sh
"$runtime/python/bin/python" -m pip install numpy sherpa-onnx
curl -fL https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_1.tar.bz2 -o kokoro-multi-lang-v1_1.tar.bz2
python3 macos/Tools/InstallMandarin.py kokoro-multi-lang-v1_1.tar.bz2
```

安装器校验 SHA-256 并跳过已有模型目录。其他实验语音引擎及其模型没有随包安装。

### Windows

如果调整了 Mac 端小猫的绘制或关节动作，在 Mac 的源码根目录执行 `bash macos/Tools/render-yarn.sh` 以及 `(cd windows && bash studio/render.sh)` 重新生成 Windows 动作图集。Windows 构建使用仓库内的图集，无需安装 Swift。

Windows 10 / 11 x64 安装 Go 1.23 或更高版本和 WebView2 运行时，双击 `windows/build.cmd` 编译并运行原生自测。自测使用临时目录，对系统加密、Win32 窗口布局结构、添加和撤销进行检查。可在 Mac 上交叉构建。

```sh
mkdir -p dist
cd windows
go test ./...
node studio/tests.cjs
GOOS=windows GOARCH=amd64 go vet ./...
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -buildvcs=false -trimpath -ldflags="-s -w -H=windowsgui" -o ../dist/WhaleBreath-Setup-x64.exe .
```

运行语言与日历测试时需 Node.js 22 或更新版本。构建只需 Go，首次构建需下载 go.sum 锁定的依赖。运行时使用 Windows 自带的 WebView2。可选语音包见 [Windows 指南](windows/README.md)。

Windows 下载包以 WhaleBreath-Setup- 开头时执行当前用户安装，使用 Windows Shell 的 Unicode 接口创建开始菜单快捷方式。若企业策略禁用快捷方式，可从个人程序目录启动。改名为 WhaleBreath.exe 可作为便携程序运行，存档位置保持不变。请在 Windows 真机运行安装包及 `--self-test` 并核对托盘、锁屏、休息和更新流程。

## 维护者更新

1. 在独立的 WhaleBreath 源码目录合并最新贡献，更新 macos/Info.plist 的版本和构建号。更新 README 中的下载地址时使用自己的公开仓库。请勿复制个人安装包、存档、密钥、旧 Git 历史或带真实对话的测试材料。
2. 两端重新构建并测试。新文件须人工核对后逐项加入 `tools/files.txt`。运行 `python3 -B tools/package.py`，检查 dist 中的源码包、两端程序和 SHA256SUMS。扫描器只能辅助排查，发布前仍应检查源文件。
3. 在 macOS 上使用 Git 和 GitHub CLI。用 `gh auth login --hostname github.com --web` 登录本人的账号，然后运行 `python3 -B tools/publish.py --publish 你的GitHub用户名`。仅在同意公开上述文件时执行。首次创建公开的 WhaleBreath 仓库，后续在同一仓库追加版本。已有未合并的远端改动或已发布同版本时先解决冲突，不强推。
4. 发布脚本会下载 Release 的三个文件及校验表进行比对。确认 GitHub 公开页面、下载与恢复可用后再清理本地副本。不要删除正在使用的程序或个人档案。
