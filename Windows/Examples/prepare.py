"""Make editable teaching documents through the shared workspace codec."""
from pathlib import Path
import argparse
import json
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = Path(__file__).resolve().parent
ARCHIVE = ROOT/'Docs/Evidence/MacWindow82/Integrated/PR7/NativeUISelection.zip'


def prepare(program):
    with zipfile.ZipFile(ARCHIVE) as z:
        files = {Path(n).stem: json.loads(z.read(n)) for n in z.namelist() if n.endswith('.axiom')}
    with tempfile.TemporaryDirectory() as td:
        commands = []
        for key, src, title, limits in [('Intersections', 'StudentWorkflow', '抛物线与直线', (-6,8,-4,8)),
                                          ('Distributions', 'ConfiguredStatisticalWorkflow', '分布与离群值', (-10,11,-5,5))]:
            doc = files[src]
            for block, color in zip(doc['blocks'],['#0072C5','#DC532F','#00876C']):
                block['style'].update(color=color, lineWidth=2.75)
            origin = Path(td)/(src+'.axiom')
            origin.write_text(json.dumps(doc, ensure_ascii=False),encoding='utf-8')
            commands += [dict(op='example',path=str(origin), discard=True),
                         dict(op='settings',title=title,xMin=limits[0],xMax=limits[1],yMin=limits[2],yMax=limits[3]),
                         dict(op='save',path=str(Path(td)/(key+'.axiom')))]
        samples = [
            ('Waves','波纹曲面', [dict(op='settings',xMin=-4,xMax=4,yMin=-4,yMax=4,zMin=-2,zMax=2),
                                    dict(op='add',kind='plot3D',source='z=2*sin(x)*cos(y)')]),
            ('Motion','参数与振幅', [dict(op='settings',xMin=-8,xMax=8,yMin=-4,yMax=4),
                                   dict(op='add',kind='slider',source='a',value=2,minimum=-3,maximum=3,step=0.1),
                                   dict(op='add',kind='plot2D',source='y=a*sin(x)'),
                                   dict(op='add',kind='plot2D',source='y=cos(x)')]),
            ('Exact','精确计算', [dict(op='add',source=s,kind='expression') for s in
                               ('1/3 + 1/6','(2+3i)*(2-3i)','2^100','det(matrix([[2,1],[1,3]]))','sqrt(9)+2^3')])]
        for key,title,ops in samples:
            commands += [dict(op='new',discard=True,title=title),*ops,dict(op='save',path=str(Path(td)/(key+'.axiom')))]
        p = subprocess.run([program,'studio'], input=b''.join((json.dumps(c,ensure_ascii=False)+'\n').encode() for c in commands),
                           check=True,capture_output=True)
        answers=p.stdout.splitlines()
        if len(answers)!=len(commands):
            raise ValueError('Missing studio reply')
        for command, line in zip(commands,answers):
            response=json.loads(line)
            if not response['ok'] or any(b.get('error') for b in response['workspace']['rows']):
                raise ValueError((command,str(response)[:1000]))
            if command['op']=='save':
                file=Path(command['path'])
                (OUTPUT/file.name).write_bytes(file.read_bytes())


def geometry(program):
    # Use working construction IDs from one real editing session. Neither
    # point positions after a drag nor any derived values are stored by hand.
    with tempfile.TemporaryDirectory() as td, subprocess.Popen([program,'studio'],stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,stderr=subprocess.PIPE) as app:
        def send(op,**kw):
            app.stdin.write((json.dumps(dict(op=op,**kw))+'\n').encode())
            app.stdin.flush()
            reply=json.loads(app.stdout.readline())
            if not reply['ok']:
                raise ValueError(reply)
            scene=reply['workspace']
            if any(r.get('error')for r in scene['rows']):
                raise ValueError(scene['rows'])
            return scene
        send('new',title='三角形与外接圆')
        send('settings',xMin=-7,xMax=7,yMin=-5.5,yMax=5.5)
        points=[]
        for x,y in [(-3.5,-2),(3.5,-2),(.75,3.5)]:
            state=send('construct',kind='point',x=x,y=y)
            points.append(state['layers'][-1]['node'])
        send('construct',kind='polygon',nodes=points)
        send('construct',kind='circumcircle',nodes=points)
        midpoint=send('construct',kind='midpoint',nodes=points[:2],label='M')['layers'][-1]['node']
        send('construct',kind='segment',nodes=[points[2],midpoint])
        destination=Path(td)/'Geometry.axiom'
        state=send('save',path=str(destination))
        if len(state['layers'])!=7:
            raise ValueError('Incomplete geometry output')
        (OUTPUT/destination.name).write_bytes(destination.read_bytes())
        app.stdin.close()
        if app.wait(timeout=5):raise RuntimeError('Session termination failed')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('program',type=Path)
    exe=parser.parse_args().program.resolve()
    prepare(exe)
    geometry(exe)
