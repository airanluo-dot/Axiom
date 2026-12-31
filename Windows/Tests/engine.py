"""Drive installed programs without development PATH entries and with Unicode files."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'script'))
from version import version
from test_student_workflow import check_intersections, check_plot, BOUNDS, EXPRESSIONS


def require(ok, message):
    if not ok:raise ValueError(message)


def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    p=argparse.ArgumentParser()
    p.add_argument('--bin',type=Path,default=ROOT/'.windows/engine')
    p.add_argument('--out',type=Path,default=ROOT/'.windows/reports')
    args=p.parse_args()
    output=args.out.resolve();output.mkdir(exist_ok=True,parents=True)
    names=['axiom','axiom-mcp']
    ext='.exe' if os.name=='nt' else ''
    mode=version()
    report={'commit':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
            'version':mode,'system':sys.platform,'binaries':{},'checks':[],'issues':[]}
    def save():
        (output/'EngineResults.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix='Axiom Test ') as tmp:
        tmp=Path(tmp);folder=tmp/'数学与图像';folder.mkdir()
        binary=args.bin.resolve()
        env=dict(os.environ)
        if os.name=='nt':
            shutil.copytree(binary,tmp/'公理 核心')
            binary=tmp/'公理 核心'
            env={k:v for k,v in env.items() if k.upper() in ('TEMP','TMP','SYSTEMROOT','OS','WINDIR','LOCALAPPDATA','USERPROFILE','APPDATA','PROGRAMDATA','HOMEDRIVE','HOMEPATH','COMSPEC','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE')}
            env['PATH']=str(Path(env['SYSTEMROOT'])/'System32')+';'+env['SYSTEMROOT']
        def invoke(name,argv,stdin=''):
            b=binary/(name+ext)
            report['binaries'][name]=sha(b)
            r=subprocess.run([b,*argv],input=stdin.encode('utf-8'),capture_output=True,timeout=120,cwd=folder,env=env)
            row=dict(program=name,args=list(map(str,argv)),exit=r.returncode,stdout=r.stdout.decode('utf-8',errors='replace'),
                     stderr=r.stderr.decode('utf-8',errors='replace'),stdin=stdin)
            report['checks'].append(row);save()
            require(r.returncode==0,f"{name} exited {r.returncode} ({r.returncode & 0xffffffff:#x}): {row['stderr'][:360]}")
            return row['stdout']
        def batch(protocol, requests):
            if protocol=='CLI':
                inp=''.join(json.dumps(x,ensure_ascii=False)+'\n'for x in requests)
                replies=[json.loads(s)for s in invoke('axiom',['--root',folder,'serve'],inp).splitlines()]
                require(len(replies)==len(requests),'Incomplete CLI responses')
                return replies
            messages=[dict(jsonrpc='2.0',id=0,method='initialize',params=dict(protocolVersion='2025-11-25',capabilities={},clientInfo=dict(name='AxiomPort',version='1'))),
                      dict(jsonrpc='2.0',method='notifications/initialized')]
            messages.extend(dict(jsonrpc='2.0',id=i+1,method='tools/call',params=dict(name=req['operation'],arguments=req['arguments'])) for i,req in enumerate(requests))
            inp=''.join(json.dumps(x,ensure_ascii=False)+'\n'for x in messages)
            raw=[json.loads(x)for x in invoke('axiom-mcp',['--root',folder],inp).splitlines()]
            r={q['id']:q for q in raw}
            require(len(r)==len(raw)==len(requests)+1,'Incomplete or duplicate MCP responses')
            require(r[0]['result']['serverInfo']['version']==mode['semver'],'Unexpected MCP version')
            rows=[]
            for i in range(1,len(requests)+1):
                reply=r[i].get('result',{})
                if reply.get('isError') is not False:rows.append(dict(ok=False,error=r[i]));continue
                item=reply['structuredContent']
                require(json.loads(reply['content'][0]['text'])==item,'MCP structured/text mismatch')
                rows.append(dict(ok=True,result=item))
            return rows
        def req(op,**kw):return {'operation':op,'arguments':kw}
        def check(name,fn):
            try:
                fn();print(name,'passed',flush=True)
            except Exception as err:
                print(name,str(err)[:400],flush=True)
                report['issues'].append(dict(name=name,issue=str(err)[:500]))
            save()
        def identify():
            v=json.loads(invoke('axiom',['--version']))
            require(v['build']==str(mode['build'])and v['version']==mode['semver'],'Version mismatch')
            require(invoke('axiom-mcp',['--version']).strip()==mode['semver'],'MCP version mismatch')
        check('versions',identify)
        expressions=['1/3+1/6','2^100','sin(pi/6)','det(matrix([[1,i],[i,1]]))','if(1<2,1/2,1/0)',
                     'tdist(1).cdf(0,2^-80)','perimeter(rotate(ellipse((0,0),5,4),(0,0),0.5))',
                     'rank(matrix([[i,1],[-1,i]]))','√(4)+2³','1/0']
        results={}
        def math_check(proto):
            rows=batch(proto,[req('evaluate',expression=x)for x in expressions])
            require(all(r['ok']for r in rows[:-1])and not rows[-1]['ok'],'Calculation status differs')
            actual=[r['result'] for r in rows[:-1]]
            for i,expected in [(0,'1/2'),(1,str(2**100)),(2,'0.5'),(3,'2'),(4,'1/2'),(7,'1'),(8,'10')]:
                require(actual[i]['text']==expected,expressions[i]+' => '+actual[i]['text'])
            require(actual[5]['value']['real']['_0']==math.atan(2**-80)/math.pi,'Student t narrow interval')
            require(actual[6]['value']['real']['_0']==28.361667888974484,'Unexpected ellipse length')
            results[proto]=actual
        for proto in ['CLI','MCP']:check(proto+' math',lambda:math_check(proto))
        if len(results)==2:require(results['CLI']==results['MCP'],'Cross-interface results differ')
        archive=ROOT/'Docs/Evidence/MacWindow82/Integrated/PR7/NativeUISelection.zip'
        with zipfile.ZipFile(archive)as z:
            docs={Path(n).name:z.read(n)for n in z.namelist()if n.endswith('.axiom')}
        require(len(docs)==5,'Five genuine workspaces expected')
        for n,raw in docs.items():(folder/n).write_bytes(raw)
        outside=tmp/'数学与图像2'
        outside.mkdir()
        source='StudentWorkflow.axiom'
        (outside/source).write_bytes(docs[source])
        excluded=[str(outside/source),str(Path('..')/outside.name/source)]
        if os.name=='nt':
            junction=folder/'链接'
            subprocess.run(['cmd.exe','/d','/c','mklink','/J',str(junction),str(outside)],check=True,capture_output=True)
            excluded.extend([str(junction/source),source+':data',r'\\.\NUL'])
        def scoped(proto):
            rows=batch(proto,[req('document.open',path=n) for n in [source,*excluded]])
            require(rows[0].get('result')==json.loads(docs[source]),'Relative open failed: '+str(rows[0])[:350])
            for n,row in zip(excluded,rows[1:]):
                require(not row['ok'] and 'outside' in str(row).lower(),'Unsafe scope for '+n+' '+str(row)[:220])
            if os.name=='nt':
                denial=batch(proto,[req('document.save',document=json.loads(docs[source]),path=str(junction/'new.axiom'))])[0]
                require(not denial['ok'] and not (outside/'new.axiom').exists(),'Escaped through a junction')
        for proto in ['CLI','MCP']:check(proto+' scope',lambda:scoped(proto))
        def documents(proto):
            rows=batch(proto,[req('document.open',path=str(folder/n))for n in docs])
            for n,row in zip(docs,rows):
                require(row.get('result')==json.loads(docs[n]),f'{n} differs: {str(row)[:200]}')
            data=json.loads(docs['StudentWorkflow.axiom'])
            require([x['source']for x in data['blocks']]==EXPRESSIONS,'Wrong Mac sample')
            actions=[req('analyze',path=str(folder/'StudentWorkflow.axiom'),blockID=data['blocks'][0]['id'])]
            actions.extend(req('plot2d',document=data,expression=b['source'],bounds=BOUNDS,samples=64) for b in data['blocks'])
            rows=batch(proto,actions)
            check_intersections(rows[0]['result'])
            for i in range(2):check_plot(rows[i+1]['result'],i)
            new=folder/(proto+' 跨平台文档.axiom')
            saved=batch(proto,[req('document.save',document=data,path=str(new))])[0]
            require(saved['ok'],'Save failed: '+str(saved)[:200])
            other='MCP'if proto=='CLI'else'CLI'
            reopened=batch(other,[req('document.open',path=str(new))])[0]
            require(reopened==saved and saved['result']['blocks']==data['blocks'],'Peer readback changed the document')
        for proto in ['CLI','MCP']:check(proto+' files and graph',lambda:documents(proto))
        report['originalFilesUnchanged']=all((folder/n).read_bytes()==b for n,b in docs.items())
        report['passed']=not report['issues'] and report['originalFilesUnchanged']
        save()
    if not report['passed']:sys.exit(1)


if __name__=='__main__':main()
