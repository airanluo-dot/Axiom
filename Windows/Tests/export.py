"""Check files emitted from native Direct2D, WIC and the PDF encoder."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT=Path(__file__).resolve().parents[2]


def require(value,reason):
    if not value:raise ValueError(reason)


def check_png(data):
    require(data[:8]==b'\x89PNG\r\n\x1a\n','No PNG signature')
    cursor=8
    compressed=b''
    width,height=0,0
    while cursor<len(data):
        size,name=struct.unpack_from('>I4s',data,cursor)
        raw=data[cursor+8:cursor+8+size]
        crc=struct.unpack_from('>I',data,cursor+8+size)[0]
        require(crc==zlib.crc32(name+raw),'Invalid PNG chunk')
        if name==b'IHDR':
            width,height=struct.unpack_from('>II',raw)
        if name==b'IDAT':
            compressed+=raw
        cursor+=12+size
        if name==b'IEND':break
    require(width>=1200 and height>=900 and name==b'IEND' and cursor==len(data),'Invalid PNG dimensions')
    pixels=zlib.decompress(compressed)
    require(len(pixels)>=width*height*3 and len(set(pixels))>40,'Empty or truncated image')
    return dict(width=width,height=height,uncompressedBytes=len(pixels))


def check_pdf(data):
    require(data.startswith(b'%PDF-') and data.rstrip().endswith(b'%%EOF'),'Invalid PDF header or tail')
    offset=re.search(rb'startxref\s+(\d+)\s+%%EOF',data)
    require(offset and data[int(offset[1]):].startswith(b'xref'),'Invalid PDF cross-reference')
    pages=len(re.findall(rb'/Type\s*/Page\b',data))
    images=len(re.findall(rb'/Subtype\s*/Image\b',data))
    require(pages>=1 and pages==images and b'/FlateDecode' in data and len(data)>10000,'Missing visible page')
    return dict(pages=pages,images=images)


def run(binary,folder,asset):
    document=json.loads((ROOT/'Windows/Examples/Intersections.axiom').read_bytes())
    long=json.loads((ROOT/'Windows/Examples/Exact.axiom').read_bytes())
    for _ in range(5):
        import uuid
        long['blocks'] += [{**row,'id':str(uuid.uuid4()).upper()} for row in long['blocks'][:5]]
    inputs=[
        ('Student.png',document),('Student.pdf',document),('Exact.pdf',long),
        ('Waves.pdf',json.loads((ROOT/'Windows/Examples/Waves.axiom').read_bytes())),
        ('Data.png',json.loads((ROOT/'Windows/Examples/Distributions.axiom').read_bytes()))]
    env=dict(os.environ)
    if os.name=='nt':
        system=os.environ['SYSTEMROOT']
        env['PATH']=os.pathsep.join([system,str(Path(system)/'System32')])
    results=[]
    for name,doc in inputs:
        dest=folder/name
        request={'operation':'export','arguments':dict(document=doc,format=dest.suffix[1:],destination=str(dest))}
        raw=subprocess.run([binary,'--root',folder,'request','-'],input=json.dumps(request).encode(),
                           capture_output=True,cwd=folder,timeout=90,env=env)
        require(raw.returncode==0,'Export failure '+name+' '+repr(raw.stderr[:400]))
        reply=json.loads(raw.stdout)
        data=dest.read_bytes()
        require(reply['bytes']==len(data) and not reply['editableMathematicalSource'],'Invalid export receipt')
        info=check_pdf(data) if dest.suffix=='.pdf' else check_png(data)
        if name=='Exact.pdf':require(info['pages']>=2,'No further pages')
        if name in ('Student.png','Waves.pdf','Data.png','Exact.pdf'):(asset/name).write_bytes(data)
        results.append(dict(name=name,sha256=hashlib.sha256(data).hexdigest(),bytes=len(data),**info))
        print(name,info,flush=True)
    return results


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--bin',type=Path,default=ROOT/'.windows/desktop/Release/bin')
    parser.add_argument('--out',type=Path,default=ROOT/'.windows/reports/exports')
    args=parser.parse_args()
    out=args.out.resolve()
    out.mkdir(exist_ok=True,parents=True)
    exe=args.bin.resolve()/'axiom.exe'
    with tempfile.TemporaryDirectory(prefix='Axiom Export ')as tmp:
        details=run(exe,Path(tmp),out)
        (out/'Exports.json').write_text(json.dumps(details,indent=2)+'\n')
