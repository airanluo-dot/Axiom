#!/usr/bin/env python3
"""Measure actual portable CLI wall time and peak resident memory. No UI or frame-rate claim."""
import argparse
from datetime import datetime,timezone
from fractions import Fraction
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import resource
import signal
import subprocess
import sys
import tempfile
import time
import uuid

root=Path.cwd()
binary=root/'.build/debug/axiom'
def digest(data):
    return hashlib.sha256(data).hexdigest()

def file_hash(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def prepared_inputs(folder):
    # On Linux a child can retain the launcher's previous high-water mark.
    # Build large fixture objects in a separate process, then measure only
    # launches from the small parent and keep the pre-launch RSS for audit.
    read_fd,write_fd=os.pipe()
    child=os.fork()
    if child==0:
        try:
            os.close(read_fd)
            with os.fdopen(write_fd,'wb') as handle:
                handle.write(compact(prepare(folder)))
        except BaseException:
            os._exit(1)
        os._exit(0)
    os.close(write_fd)
    with os.fdopen(read_fd,'rb')as handle:
        raw=handle.read()
    _,status=os.waitpid(child,0)
    require(os.waitstatus_to_exitcode(status)==0,'Workload input preparation failed')
    return json.loads(raw)

def compact(data):
    return json.dumps(data,ensure_ascii=False,separators=(',',':'),sort_keys=True).encode('utf8')

def version():
    return json.loads(subprocess.check_output([binary,'--version']))

def commit():
    return subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()

def prepare(folder):
    doc=json.loads((root/'Examples/PreCalculus.axiom').read_bytes())
    def block(number,kind,text):
        return {'id':str(uuid.UUID(int=number)).upper(),'kind':kind,'title':'Input '+str(number),
                'source':text,'enabled':True,'style':{'color':'#0A84FF','lineWidth':2,'opacity':1}}
    blocks=[block(k,'expression',f'({k}*3+1)/7') for k in range(1,1001)]
    (folder/'expressions.axiom').write_bytes(compact(dict(doc,title='1,000 exact expressions',blocks=blocks)))
    data=block(1001,'table','')
    data['table']={'columns':['x'],'rows':[[str((i*37)%1000)] for i in range(100_000)],'chart':{
        'kind':'histogram','column':0,'binWidth':10,'alignment':'left','scale':'count',
        'position':'exact','excludeOutliers':True,'verticalOffset':1,'boxHeight':1}}
    (folder/'table.axiom').write_bytes(compact(dict(doc,id=str(uuid.UUID(int=1002)),title='100,000 observations',blocks=[data])))
    return [('expressions',{'operation':'document.evaluate','arguments':{'path':'expressions.axiom'}}),
            ('table',{'operation':'statistics.chart','arguments':{'path':'table.axiom'}}),
            ('mesh',{'operation':'plot3d','arguments':{'kind':'surface','expression':'x*y/20','resolution':48}})]

def require(condition,message):
    if not condition:raise ValueError(message)

def verify(name,result):
    if name=='expressions':
        require(not result['diagnostics'] and len(result['results'])==1000,'Missing or invalid expression result')
        for k in range(1,1001):
            entry=result['results'][str(uuid.UUID(int=k)).upper()]['value']['exact']['_0']
            require(Fraction(int(entry['numerator']),int(entry['denominator']))==Fraction(k*3+1,7),'Exact rational mismatch')
        return {'exactRationals':1000}
    if name=='table':
        bins=result['histogram']['bins']
        require(len(bins)==100 and all((b['count'],b['height'],b['lower'],b['upper'])==(1000,1000,10*i,10*(i+1))
                                      for i,b in enumerate(bins)),'Wrong width, boundary, count or height')
        return {'rows':100_000,'bins':100,'countPerBin':1000}
    mesh=result['mesh']
    vertices=mesh['vertices'];triangles=mesh['triangles'];normals=mesh['normals']
    require(len(vertices)==len(normals)==49**2 and len(triangles)==2*48**2,'Incomplete surface')
    residual=max(abs(v['z']-v['x']*v['y']/20)for v in vertices)
    require(residual<1e-12 and all(all(math.isfinite(v[key])for key in 'xyz')for v in vertices+normals),'Invalid mesh coordinates')
    require(all(len(set(t.values()))==3 and all(type(i)is int and 0<=i<len(vertices)for i in t.values())for t in triangles),'Invalid face')
    return {'vertices':len(vertices),'triangles':len(triangles),'maxResidual':residual}

def run_one(path,command):
    # Wait4 reports peak RSS per child, independent of helper processes used earlier.
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile()as err:
        inherited=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss*(1024 if platform.system()=="Linux"else 1)
        start=time.perf_counter_ns()
        with subprocess.Popen([binary,'--root',path,'request',compact(command).decode()],cwd=path,stdout=out,stderr=err)as proc:
            signal.alarm(90)
            try:
                _,status,usage=os.wait4(proc.pid,0)
                proc.returncode=os.waitstatus_to_exitcode(status)
            except BaseException:
                proc.kill()
                proc.wait()
                raise
            finally:
                signal.alarm(0)
        elapsed=(time.perf_counter_ns()-start)/1_000_000
        out.seek(0);err.seek(0);raw=out.read();errors=err.read()
        require(proc.returncode==0 and not errors, f'Process {proc.returncode}: '+errors[:300].decode(errors='replace'))
        return json.loads(raw),{'ms':round(elapsed,3),'launcherPriorHighWater':inherited,'rssBytes':usage.ru_maxrss*(1024 if platform.system()=='Linux'else 1),
                                'stdoutBytes':len(raw),'stdoutSHA256':digest(raw)}

def deadline(signum,frame):
    raise TimeoutError('Single workload exceeded 90 s')

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--rounds',type=int,default=25)
    opts=parser.parse_args()
    require(1<=opts.rounds<=100,'Requested repetition count is outside 1...100')
    require(not opts.output.exists(),'Choose a new file for the benchmark results')
    opts.output.parent.mkdir(parents=True,exist_ok=True)
    signal.signal(signal.SIGALRM,deadline)
    result={'recordedUTC':datetime.now(timezone.utc).isoformat(),'sourceCommit':commit(),
            'platform':platform.platform(),'arch':platform.machine(),'debugBinarySHA256':file_hash(binary),
            'harnessSHA256':digest(Path(__file__).read_bytes()),'version':version(),'rounds':opts.rounds,'cases':{},
            'scope':'One new debug CLI process per request, alternating workloads. Time includes process start, reading, computing, serializing and exit. Peak resident memory is wait4 child RSS. No UI, frame pacing or physical Mac claim.',
            'statistic':'Nearest rank p50 and p95 over all measured outputs, without warmup or discarded outliers.',
            'passed':False}
    try:
        with tempfile.TemporaryDirectory(prefix='axiom-workload-') as temp:
            folder=Path(temp)
            commands=prepared_inputs(folder)
            identity={p.name:file_hash(p)for p in folder.iterdir()}
            result['inputSHA256']=identity
            for turn in range(opts.rounds):
                for name,command in commands:
                    value,measurement=run_one(folder,command)
                    case=result['cases'].setdefault(name,{'command':command,'runs':[]})
                    case['runs'].append(measurement)
                    require(measurement['rssBytes']>measurement['launcherPriorHighWater'],'Child high-water is not distinguishable from the launcher')
                    checks=verify(name,value)
                    require(case.setdefault('verified',checks)==checks,'Different output across calls')
                    times=sorted(r['ms']for r in case['runs'])
                    case.update(p50ms=times[math.ceil(.50*len(times))-1],p95ms=times[math.ceil(.95*len(times))-1],
                                peakRSSBytes=max(r['rssBytes']for r in case['runs']))
                    print(turn+1,name,measurement['ms'],measurement['rssBytes'],flush=True)
                opts.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
            require(identity=={p.name:file_hash(p)for p in folder.iterdir()},'Reading changed the input documents')
        require(commit()==result['sourceCommit']and file_hash(binary)==result['debugBinarySHA256'],'Checkout or binary changed')
        result['passed']=True
    except Exception as exc:
        result['error']=str(exc)
        raise
    finally:
        opts.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
if __name__=='__main__':main()
