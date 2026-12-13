param([string]$Runtime,[string]$Manifest)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
function Test-Edge([string]$Python) {
 if(!(Test-Path -LiteralPath $Python)){return $false}
 try {& $Python -I -c 'import edge_tts' *> $null;return $LASTEXITCODE -eq 0}catch{return $false}
}
$legacy=Join-Path $Runtime 'python\Scripts\python.exe'
if(Test-Edge $legacy){Write-Output $legacy;exit 0}
$spec=Get-Content -LiteralPath $Manifest -Raw|ConvertFrom-Json
$destination=Join-Path $Runtime ('OnlineVoice\edge-'+$spec.edgeVersion)
$python=Join-Path $destination 'Scripts\python.exe'
if(Test-Edge $python){Write-Output $python;exit 0}
if(Test-Path -LiteralPath $destination){throw 'Online voice folder is incomplete; existing files were preserved.'}
[IO.Directory]::CreateDirectory((Join-Path $Runtime 'OnlineVoice'))|Out-Null
$stage=Join-Path $Runtime ('.online-prepare-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage)|Out-Null
try {
 function Invoke-VoiceTool([string[]]$VoiceArguments) {
  $previous=$ErrorActionPreference;$ErrorActionPreference='Continue'
  try {& $uv @VoiceArguments 1>$null;$code=$LASTEXITCODE}finally{$ErrorActionPreference=$previous}
  if($code){throw 'Online voice environment preparation failed.'}
 }
 $asset=$spec.assets.windows_x64
 $archive=Join-Path $stage 'uv.zip'
 Invoke-WebRequest -Uri $asset.url -OutFile $archive -UseBasicParsing -TimeoutSec 150
 $hasher=[Security.Cryptography.SHA256]::Create();$source=[IO.File]::OpenRead($archive)
 try {$digest=[BitConverter]::ToString($hasher.ComputeHash($source)).Replace('-','').ToLowerInvariant()}finally{$source.Dispose();$hasher.Dispose()}
 if($digest -ne $asset.sha256){throw 'Online voice installer checksum failed.'}
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $unpacked=Join-Path $stage 'uv'
 [IO.Compression.ZipFile]::ExtractToDirectory($archive,$unpacked)
 $uv=@([IO.Directory]::EnumerateFiles($unpacked,'uv.exe',[IO.SearchOption]::AllDirectories))[0]
 if(!$uv){throw 'Missing online voice installer.'}
 $env:UV_NO_PROGRESS='1'
 $env:UV_CACHE_DIR=Join-Path $stage 'cache'
 $env:UV_PYTHON_INSTALL_DIR=Join-Path $Runtime 'OnlineVoice\managed-python'
 $venv=Join-Path $stage 'python'
 Invoke-VoiceTool -VoiceArguments @('--no-config','venv','--managed-python','--python','3.13',$venv)
 if($LASTEXITCODE){throw 'Could not prepare online voice Python.'}
 $prepared=Join-Path $venv 'Scripts\python.exe'
 Invoke-VoiceTool -VoiceArguments @('--no-config','pip','install','--index-url','https://pypi.org/simple','--python',$prepared,'--only-binary=:all:',('edge-tts=='+$spec.edgeVersion))
 if($LASTEXITCODE){throw 'Could not install online voice dependency.'}
 & $prepared -I -c 'import edge_tts'
 if($LASTEXITCODE){throw 'Online voice import check failed.'}
 if(!(Test-Path -LiteralPath $destination)){Move-Item -LiteralPath $venv -Destination $destination}
 & $python -I -c 'import edge_tts'
 if($LASTEXITCODE){throw 'Online voice import check failed.'}
 Write-Output $python
} finally {Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}
