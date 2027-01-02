"""Drive the exact native-window transport against unmodified Mac documents."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[2]


def check(value, message):
    if not value:
        raise AssertionError(message)


def run(binary, output):
    sys.stdout.reconfigure(encoding='utf-8')
    output.mkdir(exist_ok=True, parents=True)
    exchange = output/'Interop'
    exchange.mkdir(exist_ok=True)
    log = {'commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
           'system': sys.platform, 'sha256': hashlib.sha256(binary.read_bytes()).hexdigest(),
           'events': [], 'passed': False}
    def store():
        (output/'StudioResults.json').write_text(json.dumps(log, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')

    with tempfile.TemporaryDirectory(prefix='Axiom studio ') as folder:
        path = Path(folder)/'课程 笔记'
        path.mkdir()
        archive = ROOT/'Docs/Evidence/MacWindow82/Integrated/PR7/NativeUISelection.zip'
        with zipfile.ZipFile(archive) as z:
            originals = {Path(n).name: z.read(n) for n in z.namelist() if n.endswith('.axiom')}
        for name, raw in originals.items():
            (path/name).write_bytes(raw)
        env = dict(os.environ)
        if os.name == 'nt':
            env['PATH'] = str(Path(env['SYSTEMROOT'])/'System32')+';'+env['SYSTEMROOT']
        with (output/'studio-stderr.log').open('wb') as err:
            p = subprocess.Popen([binary, '--root', path, 'studio'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=err, cwd=path, env=env)
            confirmed = None

            def send(op, fail=False, **values):
                nonlocal confirmed
                before = time.perf_counter()
                line = (json.dumps(dict(op=op, **values), ensure_ascii=False)+'\n').encode('utf-8')
                timer = threading.Timer(120, p.kill)
                timer.start()
                try:
                    p.stdin.write(line)
                    p.stdin.flush()
                    raw = p.stdout.readline()
                finally:
                    timer.cancel()
                check(raw, 'No response to '+op+' exit '+str(p.poll()))
                data = json.loads(raw)
                record = dict(op=op, inputs=values, bytes=len(raw), milliseconds=round((time.perf_counter()-before)*1000, 2))
                if 'error' in data:
                    record['error'] = data['error']
                workspace = data.get('workspace')
                if workspace:
                    confirmed = data.get('document')
                    check(isinstance(confirmed, dict) and confirmed['revision']==workspace['revision'],
                          'Missing complete confirmed document for independent recovery')
                    record['revision'] = workspace['revision']
                    record['layers'] = len(workspace['layers'])
                    record['issues'] = [b['error'] for b in workspace['rows'] if b.get('error')]
                    record['features'] = [[pt['x'],pt['y']] for pt in workspace['features'] if pt['kind']=='intersection']
                log['events'].append(record)
                store()
                check(data.get('ok') is not fail, f"{op} {values}: {data.get('error')}")
                return workspace or data.get('result',data.get('error'))

            try:
                for name, raw in originals.items():
                    w = send('open', path=name)
                    check(not w['dirty'] and not w['canUndo'], 'New session state')
                    original = json.loads(raw)
                    check([r['id'] for r in w['rows']]==[b['id'] for b in original['blocks']], 'Row identities')
                    check(not any(r.get('error') for r in w['rows']), 'Mac input has diagnostics')
                    if name == 'StudentWorkflow.axiom':
                        points = [pt for pt in w['features'] if pt['kind']=='intersection']
                        check(sorted((pt['x'],pt['y']) for pt in points)==[(-2,0),(4,6)] and
                              all(pt['isProven'] for pt in points),'Intersection proof')
                        for i, layer in enumerate(w['layers']):
                            samples = layer['lines'][0]
                            check(len(samples) >= 64, 'Missing curve')
                            for x,y in zip(samples[::2],samples[1::2]):
                                check(math.isclose(y, (x*x-4)/2 if i == 0 else x+2, abs_tol=1e-12), 'Curve mismatch')
                    if 'Statistical' in name:
                        check([r['chart']['configuration']['kind'] for r in w['rows']]==['histogram','dotplot','boxplot'],
                              'Wrong chart roles')
                        for b, r in zip(original['blocks'],w['rows']):
                            for k,v in b.get('statisticalPlot',{}).items():
                                check(r['chart']['configuration'].get(k)==v, 'Chart configuration '+k)
                    if name == 'DraggedPoint.axiom':
                        changed = send('drag', x=1.5, y=-2.5)
                        check(changed['layers'][0]['lines']==[[1.5,-2.5]], 'Point movement')
                        w = send('undo')
                    dest = path/('副本 '+name)
                    send('save', path=str(dest))
                    (exchange/name).write_bytes(dest.read_bytes())
                    saved = json.loads(dest.read_bytes())
                    check({**saved,'revision':original['revision']} == original, 'A document field was lost: '+name)
                    check(not send('open',path=str(dest))['dirty'], 'Saved file did not reopen')
                sample = ROOT/'Windows/Examples/Distributions.axiom'
                (path/sample.name).write_bytes(sample.read_bytes())
                w = send('example', path=sample.name)
                bounds = w['settings']
                check(len(w['layers'])==3,'Missing a statistics layer')
                for layer in w['layers']:
                    check(layer['lines'],'Missing statistical marks')
                    for line in layer['lines']+layer['fills']:
                        check(all(bounds['xMin']<=x<=bounds['xMax'] and bounds['yMin']<=y<=bounds['yMax']
                                  for x,y in zip(line[::2],line[1::2])),'A mark falls outside the example viewport')
                print('Mac round trips, chart options, points and intersections passed',flush=True)

                send('new',title='精确数学')
                def release(tag, beta=True, draft=False):
                    return dict(tag_name=tag,prerelease=beta,draft=draft,
                                html_url='https://github.com/airanluo-dot/Axiom/releases/tag/'+tag)
                feed=[release('v5.0.0',False),release('windows-v0.1.0-beta.2'),
                      release('windows-v0.1.0-beta.10'),release('windows-v9.0.0',False,True)]
                best=send('updates',channel='beta',releases=feed)
                check(best['tag']=='windows-v0.1.0-beta.10','Numeric Windows release selection')
                check(send('updates',channel='stable',releases=feed) is None,'Stable channel accepted a Beta')
                w = send('add',kind='expression',source='1/3+1/6')
                check(w['rows'][0]['value']=='1/2' and w['rows'][0]['exact'], 'Exact arithmetic')
                recovery = send('checkpoint',path='草稿.axiom',draft='x+')
                copied = json.loads((path/'草稿.axiom').read_bytes())
                check(copied['blocks'][-1]['kind']=='note' and copied['blocks'][-1]['source']=='x+', 'Draft was lost')
                check(copied['revision']==recovery['revision'] and copied['revision']!=w['revision'], 'Recovery revision')
                check(send('state')['revision']==w['revision'] and send('state')['dirty'], 'Recovery changed live state')
                send('checkpoint',path='草稿.axiom',fail=True)
                send('checkpoint',path='草稿.axiom',recoveryRevision=recovery['revision'])
                check(len(json.loads((path/'草稿.axiom').read_bytes())['blocks'])==1,'Stale draft carried over')
                ast = send('preview', source='sqrt(2)/3')['ast']
                check(ast['operation']=='/' and ast['left']['name']=='sqrt','Structured formula')
                check(send('tool',name='solve',source='x^2-4=0')['exactRoots']==['-2','2'],'Solve')
                check(len(send('tool',name='explain.differentiate',source='x^2')['steps'])>1,'Learning steps')
                check(send('settings',mode='professional',precision=50)['rows'][0]['value'].startswith('0.5'),'Precision')
                send('new',fail=True)
                saved = path/'带空格.axiom'
                w = send('save',path=str(saved))
                check(not w['dirty'], 'Save state')
                send('update',source='2^100')
                w = send('save')
                check(json.loads(saved.read_bytes())['blocks'][0]['source']=='2^100','Update existing document')
                baseline = json.loads(saved.read_bytes())
                manually_edited = {**baseline,'title':'手工编辑，修订号未变'}
                saved.write_text(json.dumps(manually_edited,ensure_ascii=False),encoding='utf-8')
                send('save',fail=True)
                check(json.loads(saved.read_bytes())==manually_edited, 'Same revision external edit was lost')
                outside = {**baseline,'revision':str(uuid.uuid4()).upper(),'title':'外部修改'}
                saved.write_text(json.dumps(outside, ensure_ascii=False),encoding='utf-8')
                send('update',source='1/0')
                send('save',fail=True)
                check(json.loads(saved.read_bytes())==outside,'Concurrent writer data lost')
                check(send('undo')['rows'][0]['source']=='2^100', 'Undo after conflict')
                check(send('redo')['rows'][0]['error'], 'Redo error reporting')
                send('new',discard=True)
                send('add',kind='slider',source='a',minimum=0,maximum=10,value=2,step=.5)
                w = send('add',kind='plot2D',source='y=a*x')
                sid = w['rows'][0]['id']
                w = send('slider',id=sid,value=3)
                check(w['layers'][0]['lines'][0][:2]==[-10,-30], 'Variable did not update')
                w = send('add',kind='table',source='u\tv\n1\t2\n2\t3\n3\t3\n')
                check(w['rows'][-1]['table']['columns']==['u','v'],'Table')
                summary = send('tool',name='statistics',arguments={'op':'summary'},tableColumns=[1])
                check(summary['mean']==2 and summary['sampleStandardDeviation']==1 and summary['count']==3,'Column statistics')
                send('tool',name='statistics',arguments={'op':'summary'},tableColumns=[0],fail=True)
                regression = send('tool',name='regression',arguments={'op':'linear'},tableColumns=[1,2])
                check(math.isclose(regression['coefficients'][1],.5,abs_tol=1e-12),'Column regression')
                check(send('tool',name='convert',arguments={'value':100,'from':'cm','to':'m'})['value']==1,'Unit conversion')
                check(send('tool',name='explain.solve',source='x^2-4=0')['solution']['exactRoots']==['-2','2'],'Solving steps')
                check(send('tool',name='matrix',source='matrix([[1,2],[3,4]])',arguments={'op':'det'})['text']=='-2','Exact matrix')
                w = send('chart',kind='histogram',width=1,column=1)
                check([b['count'] for b in w['rows'][-1]['chart']['histogram']['bins']]==[1,2],'Histogram counts')
                send('export',path='table.csv')
                check('1,2' in (path/'table.csv').read_text(), 'CSV export')
                send('save',path='Data.axiom')
                (exchange/'Data.axiom').write_bytes((path/'Data.axiom').read_bytes())
                send('export',path='document.md')
                send('open',path='document.md',discard=True)
                print('Edits, conflicts, undo, math, sliders, table and imports passed',flush=True)

                # The UI must commit its draft before these operations. Exercise
                # the exact sequential studio requests, identities and saved bytes.
                send('new',discard=True)
                before_preview=confirmed
                preview=send('tableDraft',source='"first\tname"\tsecond\n1\t2\n3\t4')
                check(preview['columns']==['first\tname','second'] and preview['rows']==[['1','2'],['3','4']],
                      'New unapplied table form did not use the shared delimiter parser')
                check(not send('state')['rows'] and confirmed==before_preview,
                      'Opening a new table form created a row or changed the document')
                w=send('add',kind='table',source='samples\n1\n2\n3\n')
                table_a=w['selected']
                before_preview=confirmed
                preview=send('tableDraft',source='other\tsamples\n10\t1\n20\t2\n90\t9')
                check(preview['columns']==['other','samples'] and preview['rows'][-1]==['90','9'],
                      'Table form did not describe the latest draft column order and values')
                malformed=send('tableDraft',source='samples\n"unterminated',fail=True)
                check('Unclosed quoted' in malformed['message'], 'Malformed draft was not rejected by the shared table parser')
                preview_state=send('state')
                check(confirmed==before_preview and preview_state['selected']==table_a,
                      'Preview, cancellation or invalid draft changed applied data or selection')
                send('update',id=table_a,kind='table',source='samples\n1\n2\n9\n')
                summary=send('tool',id=table_a,name='statistics',arguments={'op':'summary'},tableColumns=[1])
                check(summary['mean']==4 and summary['count']==3,'Latest table draft mean must be 4')
                w=send('chart',id=table_a,kind='histogram',column=0,width=1)
                check(w['rows'][0]['table']['rows']==[['1'],['2'],['9']], 'Chart lost the last table edit')
                check(sum(b['count'] for b in w['rows'][0]['chart']['histogram']['bins'])==3,'Histogram sample count')
                send('save',path='FreshDraft.axiom')
                w=send('open',path='FreshDraft.axiom')
                check(w['rows'][0]['table']['rows'][-1]==['9'] and w['rows'][0]['chart'], 'Saved chart lost 9')
                revision=w['revision']
                send('update',id=table_a,kind='table',source='samples\n"unterminated',fail=True)
                send('tool',id=table_a,name='statistics',arguments={'op':'summary'},tableColumns=[1.5],fail=True)
                check(send('state')['revision']==revision, 'Failed table edit/tool changed committed data')
                w=send('add',kind='table',source='other\n99\n100\n')
                table_b=w['selected']
                send('select',id=table_a)
                w=send('style',id=table_b,selectionID=table_a,color='#AA2211')
                check(w['selected']==table_a,'Styling a peer replaced the visible selection')
                for fmt, delimiter in [('csv',','),('tsv','\t')]:
                    send('export',id=table_a,path='SelectedA.'+fmt)
                    actual=(path/('SelectedA.'+fmt)).read_text(encoding='utf-8')
                    check(actual.splitlines()==['samples','1','2','9'], 'Explicit table export selected the styled peer')
                send('new',discard=True)
                w=send('add',kind='plot2D',source='y=x')
                plot_a=w['selected']
                w=send('add',kind='plot2D',source='y=2*x')
                plot_b=w['selected']
                send('export',id=plot_a,path='SelectedA-before.svg')
                send('select',id=plot_a)
                w=send('style',id=plot_b,selectionID=plot_a,color='#11AA22',lineWidth=8)
                check(w['selected']==plot_a,'Styling a peer plot replaced the visible selection')
                send('export',id=plot_a,path='SelectedA-after.svg')
                check((path/'SelectedA-before.svg').read_bytes()==(path/'SelectedA-after.svg').read_bytes(),
                      'SVG export followed the last styled plot instead of its explicit ID')
                send('new',discard=True)
                send('add',kind='expression',source='a=1')
                w=send('add',kind='action',source='a->2')
                action=w['selected']
                send('update',id=action,source='a->9')
                w=send('run',id=action)
                check(w['rows'][0]['value']=='9','Run used the old action draft')

                # PointerReleased captures the graph ID/path, applies the
                # definition draft, then runs that same click/drag intent.
                # The old ordering is a control: it demonstrably sees a=1.
                send('new',discard=True)
                definition=send('add',kind='expression',source='a=1')['selected']
                output_id=send('add',kind='expression',source='b=0')['selected']
                w=send('add',kind='plot2D',source='(b,a)')
                gesture_target=w['selected']
                gesture_document=json.loads(json.dumps(confirmed))
                gesture_document['blocks'][-1]['interaction']={'dragMode':'x','clickAction':'b->a+1'}
                send('restore',document=gesture_document,discard=True)
                clicked=send('click',id=gesture_target,selectionID=definition,path=[])
                check(next(row['value'] for row in clicked['rows'] if row['id']==output_id)=='2',
                      'Canvas action control must demonstrate the old unapplied definition')
                moved=send('drag',id=gesture_target,selectionID=definition,path=[],x=7,y=99)
                check(moved['layers'][0]['lines']==[[7,1]],'Canvas drag control did not use the old definition')
                send('update',id=definition,source='a=9')
                clicked=send('click',id=gesture_target,selectionID=definition,path=[])
                check(clicked['selected']==definition and
                      next(row['value'] for row in clicked['rows'] if row['id']==output_id)=='10',
                      'Canvas click ignored the applied definition draft or replaced its editor identity')
                moved=send('drag',id=gesture_target,selectionID=definition,path=[],x=7,y=99)
                check(moved['selected']==definition and moved['layers'][0]['lines']==[[7,9]],
                      'Canvas drag lost the latest definition or changed its captured graph target')
                snapshot=json.loads(json.dumps(confirmed))
                ids=[b['id'] for b in snapshot['blocks']]
                send('new',discard=True)
                w=send('restore',document=snapshot,discard=True)
                check(w['dirty'] and not w.get('path') and [r['id'] for r in w['rows']]==ids,
                      'Restart did not preserve snapshot identity or mark recovered data unsaved')
                check(confirmed==snapshot,'Recovery reconstructed a lossy presentation document')
                send('save',path='RecoveredConfirmed.axiom')
                recovered=json.loads((path/'RecoveredConfirmed.axiom').read_bytes())
                check({**recovered,'revision':snapshot['revision']}==snapshot,'Recovery save lost document fields')

                recovered_file=json.loads(json.dumps(confirmed))
                recovered_file['blocks'].append(dict(id=str(uuid.uuid4()).upper(),kind='note',title='草稿 · 未应用',
                    source='8+',enabled=True,style=dict(color='#0078D4',lineWidth=2.6,opacity=1)))
                recovery_source=path/'打开恢复副本.axiom'
                recovery_bytes=(json.dumps(recovered_file,ensure_ascii=False,indent=2)+'\n').encode('utf-8')
                recovery_source.write_bytes(recovery_bytes)
                w=send('recover',path=str(recovery_source))
                check(w['dirty'] and not w.get('path') and confirmed==recovered_file,
                      'Recovery file opened as a clean example or lost its identity/draft note')
                send('save',fail=True)
                send('new',fail=True)
                check(send('state')['dirty'] and confirmed==recovered_file,
                      'Failed recovery save/discard lost the unsaved document')
                check(recovery_source.read_bytes()==recovery_bytes,'Opening recovery changed its source file')
                w=send('save',path='RecoveryFileSavedAs.axiom')
                check(not w['dirty'] and w.get('path') and recovery_source.read_bytes()==recovery_bytes,
                      'Recovery Save As rewrote its source copy or remained unsaved')
                persisted=json.loads((path/'RecoveryFileSavedAs.axiom').read_bytes())
                check({**persisted,'revision':recovered_file['revision']}==recovered_file,
                      'Recovery file Save As lost document or draft-note fields')
                w=send('example',path=str(recovery_source))
                check(not w['dirty'] and not w.get('path'),'An ordinary example was incorrectly marked recovered')
                check(recovery_source.read_bytes()==recovery_bytes,'An ordinary example changed the recovery fixture')
                print('Latest table/action drafts, explicit export IDs, confirmed snapshots and recovery Save As passed',flush=True)

                send('new',discard=True)
                w = send('construct',kind='point',x=0,y=0)
                w = send('construct',kind='point',x=3,y=4)
                ids = [l['node'] for l in w['layers']]
                w = send('construct',kind='circle',nodes=ids)
                check(len(w['layers'])==3,'Dynamic circle missing')
                w = send('drag',node=ids[1],x=1,y=0)
                circle = w['layers'][2]['lines'][0]
                check(len(circle)>30 and all(abs(x*x+y*y-1)<1e-10 for x,y in zip(circle[::2],circle[1::2])),'Dependent circle')
                send('save',path='Construction.axiom')
                (exchange/'Construction.axiom').write_bytes((path/'Construction.axiom').read_bytes())
                send('new',discard=True)
                w = send('add',kind='plot3D',source='z=sin(x)*cos(y)')
                layer = w['layers'][0]
                check(len(layer['indices'])>300,'3D triangles')
                pts = layer['vertices']
                for x,y,z in zip(pts[::3],pts[1::3],pts[2::3]):
                    check(abs(z-math.sin(x)*math.cos(y))<1e-12,'Surface values')
                preview=send('orbitPreview',dx=18,dy=-12)
                check(preview!=w['camera'] and send('state')['revision']==w['revision'],'Orbit preview polluted undo history')
                moved = send('orbit',dx=18,dy=-12,zoom=.9)
                check(moved['layers']==w['layers'] and moved['camera']!=w['camera'],'Camera movement')
                send('save',path='3D.axiom')
                (exchange/'Camera.axiom').write_bytes((path/'3D.axiom').read_bytes())
                check(send('open',path='3D.axiom')['camera']==moved['camera'],'Camera was not saved')
                check(all((path/n).read_bytes()==b for n,b in originals.items()),'Mac originals changed')
                print('Dynamic geometry and 3D mesh, orbit, save and reopen passed',flush=True)
            finally:
                p.stdin.close()
                p.wait(timeout=10)
            check(p.returncode==0,'Studio process exit code')
    log['passed'] = True
    store()


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--bin', type=Path, default=ROOT/'.windows/engine')
    parser.add_argument('--out', type=Path, default=ROOT/'.windows/reports')
    args=parser.parse_args()
    run((args.bin/('axiom.exe' if os.name=='nt' else 'axiom')).resolve(),args.out.resolve())
