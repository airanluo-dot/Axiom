#!/usr/bin/env python3
"""Measure real MCP cancellation after CPU progress on Linux using the owned child process."""
from pathlib import Path
import argparse
import hashlib
import json
import math
import os
import platform
import select
import subprocess
import tempfile
import time
from datetime import datetime,timezone

binary=Path('.build/debug/axiom-mcp').resolve()
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def git():
    return subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()

def require(value,reason):
    if not value:raise RuntimeError(reason)

def send(p,method,rid=None,params=None):
    data={'jsonrpc':'2.0','method':method}
    if rid is not None:data['id']=rid
    if params is not None:data['params']=params
    p.stdin.write(json.dumps(data).encode('utf-8')+b'\n')
    p.stdin.flush()

def ticks(pid):
    # /proc/stat fields 14-15, user and system CPU of this child and its threads.
    row=Path(f'/proc/{pid}/stat').read_text().rsplit(')',1)[1].split()
    return int(row[11])+int(row[12])

def receive(p):
    require(select.select([p.stdout],[],[],8)[0],'No protocol reply')
    return json.loads(p.stdout.readline())

def trial(folder,mesh):
    with subprocess.Popen([binary,'--root',folder],cwd=folder,stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE,stderr=subprocess.PIPE)as p:
        try:
            send(p,'initialize','init',{'protocolVersion':'2025-11-25','capabilities':{},
                                         'clientInfo':{'name':'Axiom-cancel-measure','version':'1'}})
            initialized=receive(p)
            require(initialized['result']['protocolVersion']=='2025-11-25','Protocol mismatch')
            send(p,'notifications/initialized')
            send(p,'ping','start')
            require(receive(p).get('id')=='start','Initial ping did not return')
            baseline=ticks(p.pid)
            send(p,'tools/call','mesh',{'name':'plot3d','arguments':mesh})
            begin=time.monotonic()
            goal=max(3,math.ceil(.04*os.sysconf('SC_CLK_TCK')))
            while ticks(p.pid)-baseline<goal:
                require(time.monotonic()-begin<10,'No sustained mesh CPU usage')
                require(not select.select([p.stdout],[],[],.004)[0],'Mesh responded before cancellation')
            spent=ticks(p.pid)-baseline
            started=time.perf_counter_ns()
            send(p,'notifications/cancelled',params={'requestId':'mesh','reason':'User changed the surface'})
            send(p,'ping','after')
            pong=receive(p)
            ping_ms=(time.perf_counter_ns()-started)/1e6
            require(pong.get('id')=='after' and pong.get('result')=={},'Unexpected response after cancellation')
            send(p,'tools/call','check',{'name':'evaluate','arguments':{'expression':'1/3+1/6'}})
            tail,stderr=p.communicate(timeout=10)
            milliseconds=(time.perf_counter_ns()-started)/1e6
            records=[json.loads(line)for line in tail.splitlines()]
            require(len(records)==1 and records[0]['id']=='check'and not records[0]['result']['isError'],
                    'Cancelled work replied or the next call failed')
            result=records[0]['result']['structuredContent']
            require(result.get('text')=='1/2','Post-cancellation evaluation disagrees with the exact value: '+str(result)[:245])
            require(p.returncode==0 and not stderr,'MCP stderr or exit failure')
            return dict(operatingSystemTicksBeforeCancel=spent,pingMs=round(ping_ms,4),
                        drainedMs=round(milliseconds,4),childExit=p.returncode,postCancel=result['text'],
                        observedResponseIDs=[pong['id'],records[0]['id']])
        finally:
            if p.poll()is None:p.kill();p.wait()

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--rounds',type=int,default=25)
    args=parser.parse_args()
    require(platform.system()=='Linux' and 1<=args.rounds<=100 and not args.output.exists(),'Linux required, choose a new output and 1 to 100 rounds')
    args.output.parent.mkdir(parents=True,exist_ok=True)
    r=dict(sourceCommit=git(),binarySHA256=digest(binary),scriptSHA256=digest(Path(__file__)),
           timestamp=datetime.now(timezone.utc).isoformat(),platform=platform.platform(),ticksPerSecond=os.sysconf('SC_CLK_TCK'),
           command={'kind':'implicit','expression':'x^2+y^2+z^2=1','resolution':128},
           scope='Cancel after the child has used at least 40 ms of CPU since an idle ping. Record ping response and an upper bound including fresh evaluation, draining all pending requests on EOF and process exit. Native UI frame times are not measured.',
           runs=[],passed=False)
    try:
        with tempfile.TemporaryDirectory(prefix='axiom-cancel-')as folder:
            for i in range(args.rounds):
                sample=trial(folder,r['command'])
                print(i+1,sample,flush=True);r['runs'].append(sample)
        for name in ('pingMs','drainedMs'):
            values=sorted(x[name]for x in r['runs'])
            r[name]={'p50':values[math.ceil(.5*args.rounds)-1],'p95':values[math.ceil(.95*args.rounds)-1]}
        require(digest(binary)==r['binarySHA256'] and git()==r['sourceCommit'],'MCP binary or checkout changed')
        r['passed']=True
    except Exception as exc:
        r['error']=str(exc)
        raise
    finally:
        args.output.write_text(json.dumps(r,indent=2)+'\n')
if __name__=='__main__':main()
