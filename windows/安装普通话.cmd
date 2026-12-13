@echo off
setlocal
cd /d "%~dp0"
set "runtime=%LOCALAPPDATA%\WhaleBreath\SpeechRuntime"
if not exist "%runtime%\python\Scripts\python.exe" (
  py -3 -m venv "%runtime%\python" || exit /b 1
)
set "python=%runtime%\python\Scripts\python.exe"
"%python%" -m pip install --only-binary=:all: numpy sherpa-onnx edge-tts || exit /b 1
copy /Y "studio\Synthesize.py" "%runtime%" >nul || exit /b 1
copy /Y "..\macos\Resources\MandarinSpeech.py" "%runtime%" >nul || exit /b 1
if not exist "%runtime%\kokoro-zh-v1_1\model.onnx" (
  curl.exe -fL --retry 2 "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_1.tar.bz2" -o "%runtime%\kokoro.tar.bz2" || exit /b 1
  "%python%" "..\macos\Tools\InstallMandarin.py" "%runtime%\kokoro.tar.bz2" --runtime "%runtime%" || exit /b 1
  del "%runtime%\kokoro.tar.bz2"
)
echo Ready. Select offline Mandarin or Edge in WhaleBreath.
pause
