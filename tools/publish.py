"""Publish an audited release from a disposable worktree. No user Git history is reused."""
from pathlib import Path
import argparse
import os
import plistlib
import re
import subprocess
import tempfile
from package import ROOT, DIST, ASSETS, reviewed, require, package, sha

def run(*args,cwd=ROOT,show=False):
    r=subprocess.run(args,cwd=cwd,check=True,stdout=None if show else subprocess.PIPE,text=True)
    return '' if show else r.stdout.strip()

def git(cwd,*args):
    return run('git','-c','credential.helper=','-c','credential.helper=!gh auth git-credential',
               '-c','core.hooksPath=/dev/null','-c','commit.gpgSign=false',*args,cwd=cwd)

def publish(owner):
    require(re.fullmatch('[a-zA-Z0-9-]+',owner),'GitHub 账户名')
    sums=(DIST/'SHA256SUMS').read_bytes()
    expected=''.join(sha(DIST/name)+'  '+name+'\n' for name in ASSETS).encode()
    require(sums==expected,'本地校验失败，发布文件已变化')
    package()
    if sums!=(DIST/'SHA256SUMS').read_bytes():
        (DIST/'SHA256SUMS').write_bytes(sums)
        raise SystemExit('源码变更，请复核并重新打包')
    files=dict(reviewed())
    version=plistlib.loads(files['macos/Info.plist'])['CFBundleShortVersionString']
    require(re.fullmatch(r'\d+\.\d+\.\d+',version),'版本号格式')
    tag='v'+version
    repo=owner+'/WhaleBreath'
    origin='https://github.com/'+repo+'.git'
    require(run('gh','api','user','--jq','.login').lower()==owner.lower(),'当前 GitHub 账号不符')
    for role in ('AUTHOR','COMMITTER'):
        os.environ['GIT_'+role+'_NAME']='WhaleBreath contributors'
        os.environ['GIT_'+role+'_EMAIL']='contributors@example.invalid'
    for name in ['GIT_DIR','GIT_INDEX_FILE','GIT_WORK_TREE','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES']:
        require(not os.getenv(name),'请在普通终端中发布')
    with tempfile.TemporaryDirectory(prefix='whale-release-') as temp:
        stage=Path(temp).resolve()
        require(subprocess.run(['git','rev-parse','--show-toplevel'],cwd=stage,capture_output=True).returncode!=0,'临时目录嵌套在别的仓库')
        (stage/'.gitignore').write_bytes(files['.gitignore'])
        git(stage,'init','-q','-b','main')
        require(Path(git(stage,'rev-parse','--show-toplevel')).resolve()==stage,'工作目录错误')
        git(stage,'remote','add','origin',origin)
        probe=subprocess.run(['gh','api','repos/'+repo,'--jq','.visibility'],capture_output=True,text=True)
        if probe.returncode:
            require('404' in probe.stderr+probe.stdout,'无权读取目标仓库')
            run('gh','repo','create',repo,'--public','--description','小鲸换气 · 本地优先的 macOS 和 Windows 计划与休息助手',show=True)
        else:
            require(probe.stdout.strip()=='public','不会改变已有私有仓库的可见性')
        refs=git(stage,'ls-remote','--heads','origin')
        if refs:
            require('refs/heads/main' in refs,'未找到 main 分支')
            git(stage,'fetch','--depth=1','origin','main')
            existing=set(git(stage,'-c','core.quotePath=false','ls-tree','-r','--name-only','FETCH_HEAD').splitlines())
            require(existing<={'README.md'} or 'tools/files.txt' in existing,'已有同名仓库，拒绝覆盖')
            require(not existing-set(files),'远端有公开清单之外的文件，先合并其他贡献者的工作')
            if 'tools/files.txt' in existing:
                previous=plistlib.loads(git(stage,'show','FETCH_HEAD:macos/Info.plist').encode())['CFBundleShortVersionString']
                require(tuple(map(int,version.split('.')))>=tuple(map(int,previous.split('.'))),'版本倒退')
                previousTag='v'+previous
                tagged=git(stage,'ls-remote','origin','refs/tags/'+previousTag)
                require(not tagged or tagged.split()[0]==git(stage,'rev-parse','FETCH_HEAD'),'远端有尚未合并的新提交')
            git(stage,'reset','--soft','FETCH_HEAD')
        for name,b in files.items():
            target=stage/name
            target.parent.mkdir(exist_ok=True,parents=True)
            target.write_bytes(b)
            if name.endswith(('.command','.sh')):target.chmod(0o755)
        require(Path(git(stage,'rev-parse','--show-toplevel')).resolve()==stage,'工作目录错误')
        git(stage,'add','--',*files)
        require(set(git(stage,'-c','core.quotePath=false','ls-files').splitlines())==set(files),'暂存目录不符')
        if not refs or git(stage,'diff','--cached','--name-only'):
            require(not git(stage,'ls-remote','origin','refs/tags/'+tag),'同版本已发布，先更新版本')
            require(Path(git(stage,'rev-parse','--show-toplevel')).resolve()==stage,'工作目录错误')
            git(stage,'-c','user.name=WhaleBreath contributors','-c','user.email=contributors@example.invalid',
                'commit','-q','-m','Release WhaleBreath '+tag)
            git(stage,'push','origin','HEAD:refs/heads/main')
        commit=git(stage,'rev-parse','HEAD')
        require(git(stage,'ls-remote','origin','refs/heads/main').split()[0]==commit,'远端提交不一致')
        names=ASSETS+['SHA256SUMS']
        existing=subprocess.run(['gh','release','view',tag,'--repo',repo],capture_output=True)
        if existing.returncode:
            require((DIST/'SHA256SUMS').read_bytes()==sums and
                    ''.join(sha(DIST/name)+'  '+name+'\n' for name in ASSETS).encode()==sums,'上传前校验失败')
            run('gh','release','create',tag,'--repo',repo,'--target',commit,'--title','小鲸换气 '+tag,
                '--notes','macOS 14+ Apple 芯片版和 Windows x64 预览版。安装及两端差异见 README。',
                *[str(DIST/n) for n in names],show=True)
        dest=stage/'verify'
        run('gh','release','download',tag,'--repo',repo,'--dir',str(dest))
        for name in names:
            require(sha(dest/name)==sha(DIST/name),name+' 下载验证失败')
        print('已核对远端提交和全部下载文件 https://github.com/'+repo+'/releases/tag/'+tag)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--publish',required=True,metavar='OWNER')
    publish(parser.parse_args().publish)
