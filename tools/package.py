"""Export only explicitly reviewed paths, without extended attributes or VCS history."""
from pathlib import Path, PurePosixPath
import hashlib
import os
import re
import stat
import zipfile
import sys

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / 'dist'
MAC = 'WhaleBreath-macOS-arm64.zip'
WIN = 'WhaleBreath-Setup-x64.exe'
SRC = 'WhaleBreath-source.zip'
ASSETS = [MAC, WIN, SRC]
BAD = re.compile(rb'(?i)(?:sk-(?:proj-|svcacct-)?[a-z0-9_-]{16,}|gh[pousr]_[a-z0-9]{28,}|github_pat_[a-z0-9_]{25,}|AIza[a-z0-9_-]{28,}|AKIA[A-Z0-9]{16}|-----BEGIN [^-\n]{0,25}PRIVATE KEY-----|bearer\s+[a-z0-9._-]{24,}|(?<![a-z0-9])/(?:Users|home)/[^/| \r\n]{1,80}/|[A-Z]:\\Users\\[^\\\s]+\\|wxid_[a-z0-9]{6,}|https?://[^/ \r\n]+:[^/ \r\n]+@)')
blocked = {'.git','dist','.env','Phase2Evidence','Phase2Tests','SpeechRuntime','Application Support','private','backup','backups'}
json_files = {'macos/Resources/OnlineVoice.json','windows/desktop/OnlineVoice.json','macos/Resources/Localization/en.json','windows/desktop/language.json','windows/desktop/art/cat-motion.json','tools/parity/mac-contract.json','tools/parity/package.json','tools/parity/package-lock.json','macos/Resources/ThirdParty/stretchly-ideas.json','macos/Resources/CatSounds/levels.json'}

def require(condition, reason):
    if not condition:
        raise SystemExit('拒绝打包 · '+str(reason))

def scan(name, data):
    require(not BAD.search(data), name+' 可能包含凭据或个人路径')
    require(not data.startswith(b'SQLite format 3'), name+' 数据库')
    if name.endswith(('.exe','MacOS/WhaleBreath')):
        require(not BAD.search(data.replace(b'\0',b'')),name+' 可能包含个人路径')

def reviewed():
    paths=(ROOT/'tools/files.txt').read_text(encoding='utf8').splitlines()
    require(len(paths)==len(set(paths)) and 'tools/files.txt' in paths,'清单不完整')
    for name in paths:
        p=ROOT/name
        require(p.resolve()==p and p.is_relative_to(ROOT) and p.is_file() and not p.is_symlink(),name)
        require(not blocked.intersection(PurePosixPath(name).parts) and '..' not in name and '\\' not in name,name)
        require((name.startswith('docs/screenshots/') and p.suffix=='.jpeg') or name in {'.github/workflows/windows.yml','windows/go.sum','README.md','README.en.md','BUILD.md','PRIVACY.md','docs/模型服务.md','docs/跨平台对照.md','docs/验证记录-v2.26.0.md','docs/更新-v2.27.md','LICENSE','.gitignore','tools/files.txt','windows/yarn.png'} or
                name.startswith(('macos/','windows/','tools/')) and
                ((name.startswith('windows/desktop/art/') and p.suffix in {'.wav','.png'}) or
                 (name.startswith('windows/') and p.suffix in {'.cjs','.html','.css','.ps1'}) or
                 p.suffix in {'.cjs','.swift','.modulemap','.h','.go','.py','.mod','.js','.txt','.md','.sh','.cmd','.command','.applescript'} or
                 name in json_files or name=='macos/Info.plist' or name in {'windows/desktop/fonts/InterVariable.woff2','windows/desktop/fonts/NotoSansSC.woff2'} or
                 (name.startswith('macos/Resources/CatSounds/') and p.suffix=='.wav')),name)
        b=p.read_bytes()
        limit=10_000_000 if name=='windows/desktop/fonts/NotoSansSC.woff2' else 2_500_000 if name.startswith('windows/desktop/art/pet') and name.endswith('.png') else 2_000_000
        require(len(b)<limit,name)
        scan(name,b)
        yield name,b

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def check_mac():
    allowed={'Info.plist','MacOS/WhaleBreath','_CodeSignature/CodeResources','Resources/PrepareOnlineVoice.sh','Resources/OnlineVoice.json','Resources/Localization/en.json','Resources/LICENSE.txt','Resources/WhaleCompanion.icns','Resources/art/CompanionTemplate.png','Resources/art/app-icon.png'}
    allowed.update('Resources/sounds/'+s+'.wav' for s in ['wood','water','ceramic','harp','bowl'])
    allowed.update(p[6:] for p,_ in reviewed() if p.startswith('macos/Resources/'))
    with zipfile.ZipFile(DIST/MAC) as z:
        require(not z.comment,'压缩包注释')
        seen=set()
        for f in z.infolist():
            require(not stat.S_ISLNK(f.external_attr>>16) and '..' not in f.filename and f.filename.startswith('WhaleBreath.app/'),f.filename)
            if f.is_dir():continue
            n=f.filename.removeprefix('WhaleBreath.app/Contents/')
            require(n in allowed and n not in seen and not f.comment,n)
            seen.add(n)
            b=z.read(f)
            scan(n,b)
            if n=='Info.plist' or n.startswith('Resources/') and (ROOT/'macos'/n).is_file():
                require(b==(ROOT/'macos'/n).read_bytes(),n+' 与源码不匹配')
        require(seen==allowed,'应用包内容不完整')

def package():
    DIST.mkdir(exist_ok=True)
    require(DIST.resolve()==DIST,'dist 不得为链接')
    source=list(reviewed())
    with zipfile.ZipFile(DIST/SRC,'w') as z:
        for name,b in source:
            info=zipfile.ZipInfo('WhaleBreath/'+name,(2026,1,1,0,0,0))
            info.external_attr=(0o100755 if name.endswith(('.sh','.command')) else 0o100644)<<16
            z.writestr(info,b,compress_type=zipfile.ZIP_DEFLATED)
    print('已检查公开源码',len(source),'个文件')
    if '--source-only' in sys.argv:return
    for name in ASSETS:
        require((DIST/name).is_file() and not (DIST/name).is_symlink(),name)
    check_mac()
    b=(DIST/WIN).read_bytes()
    require(b.startswith(b'MZ') and len(b)>1024*1024,'Windows 程序无效')
    scan(WIN,b)
    sums=''.join(sha(DIST/name)+'  '+name+'\n' for name in ASSETS)
    (DIST/'SHA256SUMS').write_bytes(sums.encode())
    print(sums)

if __name__=='__main__':package()
