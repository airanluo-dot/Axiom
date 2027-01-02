"""Use actual, unlabelled input pixels and pen samples with the installed binaries."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'script'))
from test_formula_context_reference import check_evaluation
from studio_channel import StudioChannel, installed_environment


def sha(data):
    return hashlib.sha256(data).hexdigest()


def invoke(directory, folder, protocol, requests):
    exe=directory/('axiom-mcp.exe' if protocol=='MCP' else 'axiom.exe')
    args=[exe,'--root',folder]
    if protocol=='MCP':
        stream=[dict(jsonrpc='2.0',id=0,method='initialize',params=dict(
            protocolVersion='2025-11-25',capabilities={},clientInfo=dict(name='AxiomVision',version='1'))),
            dict(jsonrpc='2.0',method='notifications/initialized')]
        for i,(key,a) in enumerate(requests,1):
            stream.append(dict(jsonrpc='2.0',id=i,method='tools/call',params=dict(name=key,arguments=a)))
    elif protocol=='studio':
        args+=['studio']
        stream=[dict(op=key,arguments=a)for key,a in requests]
    else:
        args+=['serve']
        stream=[dict(operation=key,arguments=a)for key,a in requests]
    env=installed_environment()
    data=b''.join((json.dumps(x,ensure_ascii=False)+'\n').encode() for x in stream)
    run=subprocess.run(args,cwd=folder,input=data,capture_output=True,env=env,timeout=480)
    if run.returncode:
        raise RuntimeError(f'{protocol} exit {run.returncode:#x}: {run.stderr.decode(errors="replace")[:1000]}')
    output=[json.loads(line)for line in run.stdout.splitlines()]
    replies=[]
    if protocol=='MCP':
        by_id={row.get('id'):row for row in output}
        if len(by_id)!=len(output) or set(by_id)!=set(range(len(requests)+1)):
            raise ValueError('Missing or duplicated MCP response IDs')
        if by_id[0].get('result',{}).get('protocolVersion')!='2025-11-25':
            raise ValueError('Unexpected MCP protocol negotiation')
        for i in range(1,len(requests)+1):
            row=by_id[i]
            item=row.get('result',{})
            if item.get('isError') is not False:
                replies.append(dict(error=row))
            else:
                value=item['structuredContent']
                if json.loads(item['content'][0]['text'])!=value:
                    raise ValueError('MCP text and structured content differ')
                replies.append(value)
    else:
        replies=[row['result'] if row.get('ok') else row for row in output]
    if len(replies)!=len(requests):
        raise ValueError('Incomplete recognition responses')
    return replies


def review(binary,folder,original,report,*,diagnostic=False,pause_stderr_seconds=20):
    """Only a confirmed edit may create a block. Check its persisted provenance."""
    destination=report/('review-probe' if diagnostic else 'review')
    with StudioChannel([binary,'--root',folder,'studio'],folder,destination,
                       inherited_environment=diagnostic,
                       pause_stderr_seconds=pause_stderr_seconds if diagnostic else None) as app:
        command=app.command
        observed=command('recognize',arguments=dict(drawing=original,imageMode='formula'))['result']
        uid=observed.pop('recognitionID')
        latex=observed['text']
        at=latex.rfind('3')
        if at<0:raise ValueError('The original denominator is unavailable for correction')
        edit=latex[:at]+'4'+latex[at+1:]
        command('adopt',False,recognitionID=uid,reviewed=False,kind='expression',source=latex)
        command('adopt',False,recognitionID='outdated',reviewed=True,kind='expression',source=edit)
        if command('state')['workspace']['rows']:
            raise ValueError('Unconfirmed input entered the live document')
        inserted=command('adopt',recognitionID=uid,reviewed=True,kind='expression',source=edit)['workspace']
        if inserted['rows'][0]['value']!='1/2' or not inserted['rows'][0]['exact']:
            raise ValueError('Incorrect result after explicit denominator correction')
        command('adopt',False,recognitionID=uid,reviewed=True,kind='expression',source=edit)
        path=folder/'InkEdited.axiom'
        command('save',path=str(path))
        reopened=command('open',path=str(path))['workspace']
        block=json.loads(path.read_bytes())['blocks'][0]
        evidence=json.loads(base64.b64decode(block['asset']['data'],validate=True))
        if evidence['sourceResult']!=observed or observed['sourceDrawing']!=original or \
           evidence['reviewedSource']!=edit or block['source']!=edit or reopened['rows'][0]['value']!='1/2' or \
           not reopened['rows'][0]['exact']:
            raise ValueError('Saved recognition receipt, strokes or correction changed')
        original_value=command('tool',name='evaluate',source=latex)['result']
        if check_evaluation(original_value,{'exact':'2/3'}):
            raise ValueError('The unmodified handwriting proposal is not the exact original 2/3')
        target=report.parent/('DiagnosticInterop' if diagnostic else 'Interop')
        target.mkdir(exist_ok=True,parents=True)
        (target/path.name).write_bytes(path.read_bytes())
        return dict(observed=latex,originalValue='2/3',corrected=edit,documentSHA256=sha(path.read_bytes()),
                    value='1/2',reopenedExact=True,originalStrokesPreserved=True,correctionPreserved=True)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--bin',type=Path,default=ROOT/'.windows/desktop/Release/bin')
    parser.add_argument('--out',type=Path,default=ROOT/'.windows/reports/vision')
    parser.add_argument('--installed',action='store_true')
    parser.add_argument('--diagnose-review',action='store_true',
                        help='Replay review with inherited PATH and a delayed stderr reader; writes separate diagnostic evidence')
    args=parser.parse_args()
    directory=args.bin.resolve()
    report=args.out.resolve()
    report.mkdir(parents=True,exist_ok=True)
    expected=json.loads((ROOT/'Docs/ValidationCases/RecognizedLaTeX.json').read_bytes())
    lock=ROOT/'Windows/Build/Vision.lock.json'
    meta=json.loads(lock.read_bytes())
    strokes=(ROOT/'Docs/ValidationCases/HandwritingFraction.strokes.json').read_bytes()
    archive=ROOT/expected['sourceArchive']
    if sha(archive.read_bytes())!=expected['sourceArchiveSHA256']:
        raise ValueError('Original model probe archive changed: '+sha(archive.read_bytes()))
    if sha(strokes)!='1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf':
        raise ValueError(f'Original drawing changed: {len(strokes)} bytes, SHA256 {sha(strokes)}')
    results=dict(commit=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                 model=meta['revision'],installed=args.installed,checks=[],failures=[],passed=False)
    def save():
        (report/'Recognition.json').write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    def verify(name,ok,detail=''):
        results['checks'].append(dict(check=name,passed=bool(ok)))
        if not ok:
            results['failures'].append(dict(check=name,detail=str(detail)[:400]))
            print('FAILED',name,str(detail)[:240],flush=True)
        save()
    if args.diagnose_review:
        probe=dict(commit=results['commit'],binary=str(directory/'axiom.exe'),
                   binarySHA256=sha((directory/'axiom.exe').read_bytes()),passed=False)
        with tempfile.TemporaryDirectory(prefix='Axiom Review Probe ') as tmp:
            try:
                probe['review']=review(directory/'axiom.exe',Path(tmp),json.loads(strokes),report,diagnostic=True)
                probe['passed']=True
            except Exception as error:
                probe['failure']=repr(error)
        (report/'ReviewProbe.json').write_text(json.dumps(probe,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
        print('Review diagnostic', 'completed' if probe['passed'] else 'FAILED', probe.get('failure',''),flush=True)
        if not probe['passed']:
            raise SystemExit(1)
        return
    with tempfile.TemporaryDirectory(prefix='Axiom Vision ') as tmp:
        folder=Path(tmp)
        inputs={}
        with zipfile.ZipFile(archive) as z:
            for n in sorted(z.namelist()):
                if n.startswith('fixtures/') and n.endswith('.png'):
                    inputs[Path(n).stem]=z.read(n)
        if len(inputs)!=6:
            raise ValueError('Expected all six archived inputs')
        cases={}
        for i,(name,raw) in enumerate(inputs.items()):
            path=folder/(str(i)+'.png')
            path.write_bytes(raw)
            cases[name]=dict(path=path.name,imageMode='formula')
        drawing=json.loads(strokes)
        cases['drawing']=dict(drawing=drawing,imageMode='formula')
        cases['limited']={**cases['swiftmath-fraction'],'maxSteps':1}
        cases['plain']=dict(path=cases['printed-text']['path'])
        if args.installed:
            cases={name:cases[name] for name in ('swiftmath-fraction','drawing')}
        for protocol in (['studio'] if args.installed else ['CLI','MCP']):
            try:
                replies=invoke(directory,folder,protocol,[('recognize',a)for a in cases.values()])
                output=dict(zip(cases,replies))
                (report/(protocol+'.json')).write_text(json.dumps(output,ensure_ascii=False,indent=2),encoding='utf-8')
                refs={f['caseID']:f for f in expected['cases']}
                requests=[];answers=[]
                for name,reply in output.items():
                    key=protocol+' '+name
                    if name=='plain':
                        results['windowsText']=reply
                        print(key,reply.get('text',str(reply)[:160]),flush=True)
                        if 'error' not in reply:
                            verify(key+' provenance',reply.get('source')=='windows-ocr' and 'formula' not in reply,reply)
                        continue
                    formula=reply.get('formula',{})
                    verify(key+' real inference',formula.get('encoderCallCompleted') is True and
                           formula.get('modelRevision')==meta['revision'] and formula.get('modelLockSHA256')==sha(lock.read_bytes()) and
                           reply.get('requiresCorrection') is True and reply.get('text')==formula.get('rawLaTeX') and
                           len(formula.get('tokenIDs',[]))==len(formula.get('rawTokenStrings',[]))>0,reply)
                    if not formula:
                        continue
                    latex=formula['rawLaTeX']
                    print(key,formula['termination'],latex[:140],flush=True)
                    if name=='limited':
                        verify(key+' decoder cutoff',formula['termination']=='maximum-steps' and not formula['isComplete'] and
                               not reply.get('layoutCandidates'),formula)
                        continue
                    verify(key+' termination',formula['isComplete'] and formula['termination']=='end-token',formula)
                    if name=='drawing':
                        raster=reply.get('formulaDrawing',{})
                        verify(key+' strokes',reply.get('sourceDrawing')==drawing and raster.get('pngSHA256')==formula['imageSHA256']
                               and raster.get('strokeIDs')==[x['id'] for x in drawing['strokes']] and raster.get('pointCount')==27,raster)
                        verify(key+' fraction',any(c.get('kind')=='fraction' for c in reply.get('layoutCandidates',[])),latex)
                        if protocol!='studio':
                            # The immutable pen input has a 2 above a 3. Only
                            # the separate user correction changes 3 into 4.
                            # See script/test_formula_recognition_bundle.py.
                            fraction={'kind':'binary','operation':'/',
                                      'left':{'kind':'number','value':{'numerator':'2','denominator':'1'}},
                                      'right':{'kind':'number','value':{'numerator':'3','denominator':'1'}}}
                            requests.append(('parse',dict(expression=latex)))
                            answers.append((key+' original structure','ast',fraction))
                            requests.append(('evaluate',dict(expression=latex)))
                            answers.append((key+' original value','value',{'exact':'2/3'}))
                            at=latex.rfind('3')
                            verify(key+' editable denominator',at>=0,latex)
                            if at>=0:
                                changed=latex[:at]+'4'+latex[at+1:]
                                requests.append(('evaluate',dict(expression=changed)))
                                answers.append((key+' corrected value','value',{'exact':'1/2'}))
                    else:
                        verify(key+' original bytes',sha(inputs[name])==formula['imageSHA256'],formula['imageSHA256'])
                    if name=='printed-two-dimensional':
                        verify(key+' separate regions',formula.get('requiresRegionSelection') and not reply.get('layoutCandidates')
                               and len(formula['preprocessing'].get('separatedRegions',[]))==3,latex)
                    if name in refs:
                        verify(key+' single region',not formula.get('requiresRegionSelection'),formula.get('regionSelectionReasons'))
                    if name in refs and protocol!='studio':
                        ref=refs[name]['independentExpected']
                        requests.append(('parse',dict(expression=latex)))
                        answers.append((key+' structure','ast',ref['ast']))
                        for i,(variables,wanted)in enumerate(ref['evaluations']):
                            requests.append(('evaluate',dict(expression=latex,variables=variables)))
                            answers.append((key+' result '+str(i),'value',wanted))
                if requests:
                    values=invoke(directory,folder,protocol,requests)
                    (report/(protocol+'-math.json')).write_text(json.dumps(values,ensure_ascii=False,indent=2),encoding='utf-8')
                    for (key,kind,wanted),actual in zip(answers,values):
                        issues=check_evaluation(actual,wanted) if kind=='value' else ([] if actual==wanted else [actual])
                        verify(key,not issues,issues)
            except Exception as e:
                verify(protocol+' run',False,repr(e))
        if args.installed:
            try:
                results['review']=review(directory/'axiom.exe',folder,drawing,report)
                verify('studio review, correction and evidence',True)
            except Exception as e:
                verify('studio review, correction and evidence',False,repr(e))
    results['passed']=not results['failures']
    save()
    print('Formula recognition',len(results['checks']),'checks,',len(results['failures']),'issues')
    if results['failures']:
        raise SystemExit(1)


if __name__=='__main__':
    main()
