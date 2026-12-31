#!/usr/bin/env python3
"""Verify cross-build read compatibility of original macOS documents through both helpers."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED

ROOT=Path.cwd()
sys.path.insert(0,str(ROOT/'script'))
from release_gate import source_fingerprint
from test_document_list_reference import invoke
from verify_native_student_document import check_document, check_curve, check_intersections, BOUNDS
from version import version
from test_formula_context_reference import git_metadata

def check(condition, message):
    if not condition:
        raise ValueError(message)

def sha(data):
    return hashlib.sha256(data).hexdigest()

def digest(path):
    return sha(path.read_bytes())

def request(identifier,operation,**args):
    check(operation in {'document.open','plot2d','plot.interaction','analyze'},'not a read request')
    return dict(id=identifier,request=dict(operation=operation,arguments=args))

def call(binary, protocol, cases, root, archive, group):
    rows,record,issues=invoke(binary,protocol,cases,root)
    archive.writestr(protocol+'-'+group+'.json',json.dumps(record,ensure_ascii=False))
    check(not issues, str(issues))
    result={}
    for case in cases:
        key=case['id']
        _,output,error,failures=rows[key]
        check(error is None and not failures, str([key,error,failures]))
        result[key]=output
    return result

def compare(left,right,route,limit=6):
    delta=[]
    def walk(a,b,p):
        if len(delta)>=limit:return
        if a==b:return
        if isinstance(a,dict) and isinstance(b,dict)and a.keys()==b.keys():
            for k in a:walk(a[k],b[k],p+'.'+str(k))
        elif isinstance(a,list)and isinstance(b,list)and len(a)==len(b):
            for i,(x,y)in enumerate(zip(a,b)):walk(x,y,p+'['+str(i)+']')
        else:delta.append([p,str(a)[:110],str(b)[:110]])
    walk(left,right,route)
    return delta

def main():
    p=argparse.ArgumentParser()
    p.add_argument('binaries',type=Path)
    p.add_argument('output',type=Path)
    p.add_argument('evidence',type=Path)
    args=p.parse_args()
    args.output.mkdir(exist_ok=False,parents=True)
    binary=args.binaries.resolve()
    record=json.loads((args.evidence/'NativeUISelection.json').read_text())
    source=json.loads((args.evidence/'VerifiedUI.json').read_text())
    metadata=dict(sourceCommit=source['commit'],run=source['runID'],fileHashes=source['files'])
    origin=args.evidence/record['selectedArchive']
    check(digest(origin)==record['selectedArchiveSHA256'],'saved document archive differs')
    check(record['sourceCommit']==source['commit'] and record['artifactID']==source['original']['id'],'run identity differs')
    check(record['fullArtifactSHA256']==source['original']['digest'][7:],'original artifact identity differs')
    with ZipFile(origin) as z:
        prefix='artifacts/native-student-ui/'
        documents={name:z.read(prefix+'Documents/'+name)for name in metadata['fileHashes']}
        check(len(documents)==5 and {k:sha(v)for k,v in documents.items()}==metadata['fileHashes'],'wrong source documents')
        original=json.loads(z.read(prefix+'ReadbackResults.json'))
        statistical=json.loads(z.read(prefix+'StatisticalReadbackResults.json'))
        for report in (original,statistical):
            check(report['sourceCommit']==metadata['sourceCommit'] and report['passed']and report['crossProtocolResultsEqual'],'missing native readback')
    paths=sorted(documents)
    report=dict(sourceCommit=git_metadata('rev-parse','HEAD'),sourceFingerprint=source_fingerprint(),
                version=version(),reader=str(binary),binarySHA256={name:digest(binary/name)for name in ('axiom','axiom-mcp')},
                writerCommit=metadata['sourceCommit'],writerRun=metadata['run'],writerArchiveSHA256=digest(origin),
                fileHashes=metadata['fileHashes'],scriptSHA256=digest(Path(__file__)),results={},issues=[],
                scope='Linux helpers reading genuine earlier Mac files and comparing their actual structured outputs. No new UI or OCR run.')
    actual={}
    with TemporaryDirectory(prefix='axiom-compat-')as td,ZipFile(args.output/'Transcripts.zip','w',compression=ZIP_DEFLATED,compresslevel=9)as archive:
        root=Path(td)
        for name,raw in documents.items():(root/name).write_bytes(raw)
        for protocol in ('CLI','MCP'):
            try:
                opened=call(binary,protocol,[request(name,'document.open',path=str(root/name))for name in paths],root,archive,'read')
                check(opened=={k:json.loads(raw)for k,raw in documents.items()},'document.open changed saved content')
                student=opened['StudentWorkflow.axiom'];check_document(student)
                check(opened['IndependentWorkspace.axiom']==original['protocols'][protocol]['independentDocument'],'independent window changed')
                jobs=[request('automatic','analyze',path=str(root/'StudentWorkflow.axiom'),blockID=student['blocks'][0]['id']),
                      request('point','plot.interaction',path=str(root/'DraggedPoint.axiom'),blockID=opened['DraggedPoint.axiom']['blocks'][0]['id'])]
                for index,block in enumerate(student['blocks']):
                    jobs.append(request('curve'+str(index),'plot2d',document=student,expression=block['source'],bounds=BOUNDS,samples=64))
                for key,filename in [('protocols','StatisticalWorkflow.axiom'),('settingsProtocols','ConfiguredStatisticalWorkflow.axiom')]:
                    doc=opened[filename]
                    for index,block in enumerate(doc['blocks']):
                        jobs.append(request(key+str(index),'plot2d',document=doc,blockID=block['id']))
                results=call(binary,protocol,jobs,root,archive,'math')
                actual[protocol]=results
                intersections=check_intersections(results['automatic'])
                for i in range(2):check_curve(results['curve'+str(i)],i)
                expected={'automatic':original['protocols'][protocol]['automatic'],'point':original['pointProtocols'][protocol]['interaction']}
                for i,row in enumerate(original['protocols'][protocol]['graphs']):expected['curve'+str(i)]=row['result']
                for key in ('protocols','settingsProtocols'):
                    for i,row in enumerate(statistical[key][protocol]['graphs']):expected[key+str(i)]=row['result']
                check(len(expected)==10,'not all prior calculations are present')
                diff=compare(results,expected,'result')
                report['results'][protocol]=dict(opened=len(opened),recomputed=len(results),intersections=intersections,
                    equalToPrior={k:expected[k]==results[k] for k in expected},differences=diff)
                check(not diff,'prior calculations differ: '+repr(diff))
            except Exception as error:
                report['issues'].append([protocol,str(error)])
            check({p.name:digest(p) for p in root.iterdir()}==metadata['fileHashes'],'files changed under read-only verification')
    report['unchangedFiles']=True
    report['crossProtocolResultsEqual']=len(actual)==2 and actual['CLI']==actual['MCP']
    check(all(digest(binary/n)==h for n,h in report['binarySHA256'].items()),'reader changed during verification')
    check(report['sourceFingerprint']==source_fingerprint()and report['sourceCommit']==git_metadata('rev-parse','HEAD'),'source changed')
    report['passed']=not report['issues'] and report['crossProtocolResultsEqual']
    report['transcriptsSHA256']=digest(args.output/'Transcripts.zip')
    (args.output/'Results.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(report['passed'],report['crossProtocolResultsEqual'],[(k,r['opened'],r['recomputed']) for k,r in report['results'].items()],str(report['issues'])[:680])
    return int(not report['passed'])

if __name__=='__main__':
    raise SystemExit(main())
