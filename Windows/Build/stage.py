"""Collect the x64 Swift binaries, their runtime libraries, and package resources."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from native import ROOT, NATIVE, REPORTS, WORK, digest, require


def dependencies(binary):
    lines = subprocess.check_output(['dumpbin.exe','/nologo','/dependents',str(binary)],
                                    text=True,errors='replace')
    return re.findall(r'^\s*([\w.+-]+\.dll)\s*$',lines,re.I|re.M)


def vc_runtime():
    root = Path(os.environ['VCToolsRedistDir']) / 'x64'
    return sorted(root.glob('Microsoft.VC*.CRT'), reverse=True)


def stage(binary, out):
    out.mkdir(parents=True,exist_ok=True)
    target=json.loads((REPORTS/'swift-target.json').read_text(encoding='utf-8-sig'))
    paths=[Path(x) for x in target['paths']['runtimeLibraryPaths']]
    runtime=[p for p in paths if 'runtimes' in str(p).lower()]
    require(runtime,'No Swift redistributable runtime in the target information')
    search=[NATIVE, *runtime, *vc_runtime()]
    available={p.name.lower():p for folder in search for p in folder.glob('*.dll')}
    data={'toolchain':target['compilerVersion'],'platform':target['target']['triple'],
          'commit':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
          'dependencies':{},'runtime':{},'resources':{}}
    (REPORTS/'runtime-inventory.txt').write_text('\n'.join(map(str,sorted(available.values()))))
    for item in binary.iterdir():
        if item.is_dir() and item.suffix in ('.bundle','.resources'):
            shutil.copytree(item,out/item.name,dirs_exist_ok=True)
            for f in (out/item.name).rglob('*'):
                if f.is_file():data['resources'][str(f.relative_to(out))]=digest(f)
    queue=[]
    for name in ('axiom.exe','axiom-mcp.exe'):
        dest=out/name
        shutil.copyfile(binary/name,dest)
        queue.append(dest)
    while queue:
        p=queue.pop()
        key=p.name.lower()
        if key in data['dependencies']:continue
        data['runtime'][p.name]=digest(p)
        deps=dependencies(p)
        data['dependencies'][key]=deps
        for dll in deps:
            if dll.lower() in available:
                dep=available[dll.lower()]
                if dll.lower() in data['dependencies']:continue
                target=out/dep.name
                if not target.exists():shutil.copyfile(dep,target)
                queue.append(target)
    require((out/'AxiomNative.dll').is_file(),'Swift did not link the C API')
    for name in ['libgmp-10.dll','libmpfr-6.dll','libmpc-3.dll','libflint-24.dll']:
        require((out/name).is_file(),name+' is not in the import graph')
    shutil.copytree(NATIVE/'Licenses',out/'Licenses',dirs_exist_ok=True)
    for p in runtime:
        for candidate in (p, p.parent, p.parent.parent):
            for pattern in ['*.txt','*.TXT','LICENSE*','NOTICE*','*.rtf']:
                for f in candidate.glob(pattern):
                    if f.is_file():shutil.copyfile(f,out/'Licenses'/('Swift-'+f.name))
    (REPORTS/'runtime.json').write_text(json.dumps(data,indent=2)+'\n')
    return data


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--bin',type=Path,required=True)
    args=parser.parse_args()
    info=stage(args.bin.resolve(),WORK/'engine')
    print('Packaged x64 executables and imported modules:',sorted(info['runtime']))
