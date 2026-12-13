"""Build offline resources from the verified chrono-node npm package and Stretchly source."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil

CHRONO = '2.10.3'
STRETCH = 'd150ac4c97da1ce20f4858389fc6790db52a6402'
ROOT = Path(__file__).resolve().parents[1] / 'Resources' / 'ThirdParty'
REQUIRE = re.compile(r'\brequire\((["\'])([^"\']+)\1\)')

def bundle(package):
    assert json.loads((package/'package.json').read_text())['version'] == CHRONO
    directory = (package/'dist/cjs').resolve()
    modules = {}
    def visit(path):
        key = path.relative_to(directory).as_posix()
        if key in modules:
            return key
        modules[key] = ''
        def resolve(match):
            target = match[2]
            if not target.startswith('.'):
                raise ValueError(target)
            stem = (path.parent/target).resolve()
            actual = next(p for p in (stem.with_suffix('.js'),stem/'index.js') if p.is_file())
            return 'require('+json.dumps(visit(actual))+')'
        source = re.sub(r'^//# sourceMappingURL=.*$', '', path.read_text(), flags=re.M)
        modules[key] = REQUIRE.sub(resolve,source)
        return key
    main = visit(directory/'locales/zh/hans/index.js')
    body = ',\n'.join(json.dumps(name)+':function(module,exports,require){\n'+src+'\n}' for name,src in sorted(modules.items()))
    output = """// chrono-node %s, MIT. See chrono-LICENSE.txt. Vendored Chinese parser.
var whaleChrono = (function(){
const modules={%s}, cache=Object.create(null);
function require(id){if(cache[id])return cache[id].exports;const m=cache[id]={exports:{}};modules[id](m,m.exports,require);return m.exports}
return require(%s).casual;
})();\n""" % (CHRONO,body,json.dumps(main))
    (ROOT/'chrono-zh.js').write_text(output)
    shutil.copyfile(package/'LICENSE.txt', ROOT/'chrono-LICENSE.txt')

def ideas(checkout):
    locale=(checkout/'app/locales/zh-CN.json').read_bytes()
    if hashlib.sha256(locale).hexdigest() != 'eed8e11489e41199dea9585ecb6de23f9cae4a7cbd0fd8e7ce3f06d5a3fc1952':
        raise ValueError('The Stretchly Chinese locale does not match '+STRETCH)
    data=json.loads(locale)['miniBreakIdeas']
    groups={'water':['aaa'],'eye':['aae','aaw'],'stretch':['aaf','aag','aak','aba','abe'],'smile':['aam','aan','aap','aay']}
    result=[{'id':key,'kind':kind,'text':data[key]['text']} for kind,keys in groups.items() for key in keys]
    (ROOT/'stretchly-ideas.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    shutil.copyfile(checkout/'LICENSE',ROOT/'stretchly-LICENSE.txt')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('chrono',type=Path);p.add_argument('stretchly',type=Path);args=p.parse_args()
    ROOT.mkdir(parents=True,exist_ok=True)
    bundle(args.chrono.resolve());ideas(args.stretchly.resolve())
    print('Vendored',CHRONO,STRETCH,'digest',hashlib.sha256((ROOT/'chrono-zh.js').read_bytes()).hexdigest())
