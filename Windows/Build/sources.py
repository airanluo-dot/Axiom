"""Bundle exact, redistributable native library sources separately from the MSI."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'script'))
from version import version

WORK=ROOT/'.windows'


def digest(file):
    with file.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()


def swift_notices(dest):
    dest.mkdir(exist_ok=True,parents=True)
    source=ROOT/'Windows/Licenses'
    index=json.loads((source/'Swift.json').read_bytes())
    with zipfile.ZipFile(source/'Swift.zip') as z:
        if sorted(index)!=sorted(z.namelist()):
            raise ValueError('Unexpected Swift notice')
        for key,record in index.items():
            raw=z.read(key)
            if hashlib.sha256(raw).hexdigest()!=record['sha256']:
                raise ValueError('Changed Swift notice: '+key)
            (dest/key).write_bytes(raw)
    shutil.copyfile(source/'Swift.json',dest/'Swift.json')
    shutil.copyfile(source/'MPC-LGPL-3.0.txt',dest/'MPC-LGPL-3.0.txt')
    for path in (ROOT/'ThirdParty/Licenses').glob('*.txt'):
        if path.name.startswith(('flint-','gmp-','mpfr-','symengine-')):
            shutil.copyfile(path,dest/path.name)
    for name in ('Source.lock.json','Vision.lock.json','Desktop.lock.json','Native.lock.json'):
        shutil.copyfile(ROOT/'Windows/Build'/name,dest/name)
    shutil.copyfile(ROOT/'Windows/Desktop/packages.lock.json',dest/'packages.lock.json')
    shutil.copyfile(source/'ReadMe.txt',dest/'ReadMe.txt')


def archives(cache,output):
    sources=json.loads((ROOT/'Windows/Build/Source.lock.json').read_bytes())['packages']
    binaries=json.loads((ROOT/'Windows/Build/Native.lock.json').read_bytes())['packages']
    if sorted(pkg for info in sources.values()for pkg in info['packages'])!=sorted(d['name']for d in binaries):
        raise ValueError('Missing source-to-binary association')
    wanted=[*sources.values(),next(i for i in json.loads((ROOT/'ThirdParty/native-math.lock.json').read_bytes())['libraries']if i['name']=='symengine')]
    cache.mkdir(exist_ok=True,parents=True)
    output.mkdir(exist_ok=True,parents=True)
    build=version()
    name=f"Axiom-{build['semver']}-Windows-x64-{build['build']}-MathSources.zip"
    with zipfile.ZipFile(output/name,'x',compression=zipfile.ZIP_STORED) as z:
        for item in wanted:
            file=cache/item['archive']
            if not file.exists() or digest(file)!=item['sha256']:
                incoming=file.with_suffix(file.suffix+'.incoming')
                subprocess.run(['curl','-fsSL','--retry','3','--max-time','360','--output',incoming,
                                item.get('url')or item['source']],check=True)
                if digest(incoming)!=item['sha256']:
                    raise ValueError('Source digest mismatch: '+file.name)
                incoming.replace(file)
            if 'bytes'in item and file.stat().st_size!=item['bytes']:
                raise ValueError('Source size mismatch: '+file.name)
            print(file.name,digest(file),flush=True)
            with z.open(zipfile.ZipInfo('Sources/'+file.name),'w') as target,file.open('rb') as src:
                shutil.copyfileobj(src,target)
        for rel in ['Windows/Build/Source.lock.json','Windows/Build/Native.lock.json','Windows/Build/native.py',
                    'ThirdParty/native-math.lock.json','Windows/Licenses/ReadMe.txt']:
            z.writestr(zipfile.ZipInfo(rel),(ROOT/rel).read_bytes())
    with zipfile.ZipFile(output/name)as z:
        for item in wanted:
            with z.open('Sources/'+item['archive']) as f:
                if hashlib.file_digest(f,'sha256').hexdigest()!=item['sha256']:
                    raise ValueError('Source changed during archiving')
    print(digest(output/name),name)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--notices',type=Path)
    parser.add_argument('--cache',type=Path,default=WORK/'downloads/sources')
    parser.add_argument('--out',type=Path,default=WORK/'distribution')
    opts=parser.parse_args()
    if opts.notices:
        swift_notices(opts.notices)
    else:
        archives(opts.cache,opts.out)
