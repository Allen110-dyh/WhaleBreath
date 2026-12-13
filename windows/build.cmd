@echo off
cd /d "%~dp0"
if not exist ..\dist mkdir ..\dist
go test ./... || exit /b 1
go vet ./... || exit /b 1
set GOARCH=amd64
set CGO_ENABLED=0
go build -buildvcs=false -trimpath -ldflags="-s -w -H=windowsgui" -o ..\dist\WhaleBreath-Setup-x64.exe . || exit /b 1
start /wait "" "..\dist\WhaleBreath-Setup-x64.exe" --self-test
exit /b %errorlevel%
