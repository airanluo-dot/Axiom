"""Verify actual peer-produced documents through both installed interfaces."""
import argparse
from pathlib import Path
import hashlib
import json
import os
import platform
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
REQUIRED={'ConfiguredStatisticalWorkflow','StatisticalWorkflow','StudentWorkflow','IndependentWorkspace',
          'DraggedPoint','Camera','Construction','Data','UI'}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def invoke(folder, root, operation, arguments, mcp):
    exe='axiom-mcp' if mcp else 'axiom'
    if os.name=='nt':
        exe+='.exe'
    command=[folder/exe,'--root',root]
    if mcp:
        inputs=[dict(jsonrpc='2.0',id=0,method='initialize',params=dict(protocolVersion='2025-11-25',
                capabilities={},clientInfo=dict(name='AxiomInterop',version='1'))),
                dict(jsonrpc='2.0',method='notifications/initialized'),
                dict(jsonrpc='2.0',id=1,method='tools/call',params=dict(name=operation,arguments=arguments))]
    else:
        command+=['serve']
        inputs=[dict(operation=operation,arguments=arguments)]
    data=b''.join((json.dumps(x,ensure_ascii=False)+'\n').encode() for x in inputs)
    run=subprocess.run(command,cwd=root,input=data,capture_output=True,timeout=120,check=True)
    reply=json.loads(run.stdout.splitlines()[-1])
    if mcp:
        result=reply.get('result',{})
        if result.get('isError') is not False or json.loads(result['content'][0]['text'])!=result['structuredContent']:
            raise ValueError('MCP exchange failed: '+str(reply)[:400])
        return result['structuredContent']
    if not reply.get('ok'):
        raise ValueError('CLI exchange failed: '+str(reply)[:400])
    return reply['result']


def verify(binary, incoming, target, build):
    target.mkdir(exist_ok=True,parents=True)
    expected={p.stem:p for p in incoming.glob('*.axiom')}
    if not REQUIRED.issubset(expected):
        raise ValueError('Missing real peer files: '+str(REQUIRED-set(expected)))
    version=json.loads(subprocess.check_output([binary/('axiom.exe' if os.name=='nt' else 'axiom'),'--version'],timeout=10))
    if build and version['build']!=str(build):
        raise ValueError('Unexpected running program build')
    receipt=dict(system=platform.platform(),architecture=platform.machine(),version=version,documents=[],passed=False)
    def record():
        (target/'Readback.json').write_text(json.dumps(receipt,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    record()
    with tempfile.TemporaryDirectory(prefix='Axiom exchange ') as tmp:
        work=Path(tmp)
        for stem,source in sorted(expected.items()):
            raw=source.read_bytes()
            doc=json.loads(raw)
            original=work/('来源 '+source.name)
            original.write_bytes(raw)
            info={'name':source.name,'revision':doc['revision'],'input':digest(raw),'blocks':len(doc['blocks'])}
            for mcp in (False,True):
                actual=invoke(binary,work,'document.open',dict(path=str(original)),mcp)
                if actual!=doc or original.read_bytes()!=raw:
                    raise ValueError('Read changed document data: '+stem)
                info['mcp' if mcp else 'cli']=True
            if stem in ('UI','StudentWorkflow'):
                for mcp in (False,True):
                    analysis=invoke(binary,work,'analyze',dict(path=str(original),blockID=doc['blocks'][0]['id']),mcp)
                    points=sorted([p['x'],p['y']] for r in analysis['comparisons'] for p in r['points'] if p['isProven'])
                    if points!=[[-2,0],[4,6]]:
                        raise ValueError('Peer did not prove the same intersections')
                    info['intersections']=points
            location=work/('回写 '+source.name)
            saved=invoke(binary,work,'document.save',dict(path=str(location),document=doc),False)
            if saved['revision']==doc['revision'] or {**saved,'revision':doc['revision']}!=doc:
                raise ValueError('Only the save revision may change')
            edited=invoke(binary,work,'document.edit',dict(path=str(location),expectedRevision=saved['revision'],
                          action='rename',title=doc['title']+' · '+version['build']),True)
            reopened=invoke(binary,work,'document.open',dict(path=str(location)),False)
            if reopened!=edited or edited['revision']==saved['revision'] or edited['title']!=doc['title']+' · '+version['build'] or \
               {**edited,'revision':doc['revision'],'title':doc['title']}!=doc or json.loads(location.read_bytes())!=edited:
                raise ValueError('Cross-platform edit changed document fields')
            (target/source.name).write_bytes(location.read_bytes())
            info.update(output=digest(location.read_bytes()),savedRevision=saved['revision'],editedRevision=edited['revision'])
            receipt['documents'].append(info)
            record()
    receipt['passed']=True
    record()
    print(platform.system(),platform.machine(),version,len(expected),'cross-platform document round trips')


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--bin',type=Path,required=True)
    p.add_argument('--input',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--build',type=int)
    args=p.parse_args()
    verify(args.bin.resolve(),args.input.resolve(),args.output.resolve(),args.build)
