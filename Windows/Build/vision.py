"""Verify and stage the pinned model and ONNX CPU runtime for Windows."""
from concurrent.futures import ThreadPoolExecutor
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import zipfile

ROOT=Path(__file__).resolve().parents[2]
WORK=ROOT/'.windows'
CACHE=WORK/'downloads/vision'
LOCK=ROOT/'Windows/Build/Vision.lock.json'
DATA=json.loads(LOCK.read_bytes())


def digest(file):
    with file.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()


def matches(target,item):
    return target.is_file() and target.stat().st_size==item['bytes'] and digest(target)==item['sha256']


def fetch(name,info,url):
    path=CACHE/name
    if not matches(path,info):
        tmp=path.with_suffix(path.suffix+'.partial')
        subprocess.run(['curl.exe','-fsSL','--retry','3','--max-time','600','--output',tmp,url],check=True)
        if not matches(tmp,info):
            raise ValueError('Downloaded bytes failed validation: '+name)
        tmp.replace(path)
    print(name,info['sha256'],flush=True)


def acquire():
    CACHE.mkdir(exist_ok=True,parents=True)
    source=DATA['repository']+'/resolve/'+DATA['revision']+'/'
    queue=[(name,item,source+name) for name,item in DATA['files'].items()]
    queue.append(('runtime.nupkg',DATA['runtime'],DATA['runtime']['url']))
    with ThreadPoolExecutor(max_workers=3) as executor:
        list(executor.map(lambda x:fetch(*x),queue))


def prepare(cache,headers,dest):
    headers.mkdir(exist_ok=True,parents=True)
    dest.mkdir(exist_ok=True,parents=True)
    for file,item in DATA['files'].items():
        if not matches(cache/file,item):
            raise ValueError('Unverified model file '+file)
    # The export uses precisely the same byte-level vocabulary as the Mac
    # model. Check the ordered token mapping, not just the token count.
    vocab=json.loads((cache/'tokenizer.json').read_bytes())['model']['vocab']
    if sorted(vocab.values())!=list(range(50000)):
        raise ValueError('Invalid tokenizer ids')
    target=dest/'tokens.txt'
    target.write_bytes(('\n'.join(sorted(vocab,key=vocab.get))+'\n').encode())
    if not matches(target,DATA['tokens']):
        raise ValueError('Windows and Mac vocabularies do not agree')
    entries=['#pragma once','namespace axvision::lock {',
             'inline constexpr char revision[]="'+DATA['revision']+'";',
             'inline constexpr char sha[]="'+digest(LOCK)+'";']
    for label,file in [('encoder','encoder.onnx'),('decoder','decoder.onnx'),('tokens','tokens.txt')]:
        meta=DATA['tokens'] if file=='tokens.txt' else DATA['files'][file]
        entries.extend(['inline constexpr char '+label+'SHA[]="'+meta['sha256']+'";',
                        'inline constexpr size_t '+label+'Bytes='+str(meta['bytes'])+';'])
    (headers/'ModelLock.h').write_bytes(('\n'.join(entries+['}',''])).encode())
    for name in ('encoder.onnx','decoder.onnx','config.json','LICENSE'):
        if (cache/name).resolve()!=(dest/name).resolve():
            shutil.copyfile(cache/name,dest/name)
    shutil.copyfile(LOCK,dest/LOCK.name)


def windows():
    headers=WORK/'vision-headers'
    dest=WORK/'vision'
    acquire()
    prepare(CACHE,headers,dest)
    apache=(ROOT/'ThirdParty/Licenses/pp-formulanet-coreml-LICENSE.txt').read_bytes()
    (dest/'Apache-2.0.txt').write_bytes(apache[apache.index(b'                                 Apache License'):])
    library=WORK/'vision-build'
    library.mkdir(exist_ok=True,parents=True)
    # Read only headers, notices and the CPU runtime for the target architecture.
    with zipfile.ZipFile(CACHE/'runtime.nupkg') as z:
        for name in z.namelist():
            base=Path(name).name
            if name.startswith('build/native/include/') and name.endswith('.h'):
                target=headers/base
            elif name.startswith('runtimes/win-x64/native/') and base in ('onnxruntime.dll','onnxruntime_providers_shared.dll'):
                target=dest/base
            elif name=='runtimes/win-x64/native/onnxruntime.lib':
                target=library/base
            elif name in ['LICENSE','ThirdPartyNotices.txt']:
                target=dest/('ONNXRuntime-'+base)
            else:
                continue
            with z.open(name) as src,target.open('wb') as out:
                shutil.copyfileobj(src,out)
    json_header=headers/'nlohmann/json.hpp'
    json_header.parent.mkdir(exist_ok=True)
    shutil.copyfile(WORK/'dependencies/json.hpp',json_header)
    sources=sorted((ROOT/'Windows/Vision').glob('*.cpp'))
    subprocess.run(['cl.exe','/nologo','/std:c++20','/O2','/utf-8','/EHsc','/MD','/W3','/bigobj','/MP2',
                    '/DNOMINMAX','/DWIN32_LEAN_AND_MEAN','/DUNICODE','/D_UNICODE','/D_WIN32_WINNT=0x0A00',
                    '/I'+str(headers),'/LD',*sources,'/link','/OUT:'+str(dest/'AxiomVision.dll'),
                    '/IMPLIB:'+str(library/'AxiomVision.lib'),'onnxruntime.lib','WindowsApp.lib','windowscodecs.lib',
                    'd2d1.lib','ole32.lib','bcrypt.lib','runtimeobject.lib','/DYNAMICBASE','/NXCOMPAT'],cwd=library,check=True)
    record={'revision':DATA['revision'],'lockSHA256':digest(LOCK),'files':{p.name:digest(p)for p in sorted(dest.iterdir()) if p.is_file()}}
    (WORK/'reports/vision-files.json').write_text(json.dumps(record,indent=2)+'\n',encoding='utf-8')


if __name__=='__main__':
    windows()
