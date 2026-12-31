#!/usr/bin/env python3
"""Check spatial arithmetic, actual retained geometry, sections and grid membership in both helpers."""
import argparse
from collections import Counter
from datetime import datetime, timezone
from fractions import Fraction
from itertools import product
import json
import math
import operator
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_arc_intersections_reference import check as check_evaluation, exchange
from test_exact_geometry_reference import decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata, rational_text
from test_list_control_reference import adjacent_resources, shared_semver
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/SpatialEntities.json'
REQUIREMENTS = {f'PLOT3-{i:03d}' for i in [6, 10, 11, *range(13,20)]}


def coordinate(point, dimensions='xyz'):
    values = tuple(point[key] for key in dimensions)
    if not all(type(x) in (int,float) and math.isfinite(x) for x in values):
        raise ValueError('Coordinates must be finite real numbers')
    return values


def difference(a,b):
    return tuple(x-y for x,y in zip(a,b))


def dot(a,b):
    return sum(x*y for x,y in zip(a,b))


def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])


def faces(mesh, vertices):
    if not mesh['triangles'] or len(mesh['normals']) != len(vertices):
        raise ValueError('Missing actual faces or per-vertex normals')
    for normal in mesh['normals']:
        if abs(math.hypot(*coordinate(normal))-1)>2e-14:
            raise ValueError('A retained surface normal is not unit length')
    for item in mesh['triangles']:
        indices = tuple(item[x] for x in 'abc')
        if len(set(indices)) != 3 or any(type(i) is not int or not 0<=i<len(vertices) for i in indices):
            raise ValueError('Invalid triangular face indices')
        a,b,c = (vertices[i] for i in indices)
        perpendicular = cross(difference(b,a),difference(c,a))
        if not math.hypot(*perpendicular)>0:
            raise ValueError('Degenerate retained triangle')
        yield indices, perpendicular


def sphere(mesh, center, radius, resolution):
    vertices = [coordinate(p) for p in mesh['vertices']]
    if len(vertices) != 2+2*resolution*(resolution-1) or len(mesh['triangles']) != 4*resolution*(resolution-1):
        raise ValueError('Sphere grid has missing or extra vertices or faces')
    # Normalize before edge products to keep 1e300 radii finite.
    unit = [tuple(x/radius for x in difference(p,center)) for p in vertices]
    for point,normal in zip(unit, mesh['normals']):
        if abs(math.hypot(*point)-1)>3e-15 or dot(point,coordinate(normal)) < 1-3e-15:
            raise ValueError('The sphere mesh or normal deviates from the supplied center and radius')
    edges = Counter()
    for indices, normal in faces(mesh, unit):
        if dot(normal, unit[indices[0]]) <= 0:
            raise ValueError('A spherical face is reversed')
        for i,j in zip(indices, indices[1:]+indices[:1]):
            edges[tuple(sorted((i,j)))] += 1
    if set(edges.values()) != {2} or len(unit)-len(edges)+len(mesh['triangles']) != 2:
        raise ValueError('Sphere is not a closed triangulation of Euler characteristic two')
    for axis,sign in product(range(3),[-1,1]):
        pole = tuple(value+sign*radius if i==axis else value for i,value in enumerate(center))
        if pole not in vertices:
            raise ValueError('A cardinal sphere sample acquired a spurious transverse displacement')


def primitive(case, output):
    expected = case['expected']
    if case['request']['operation'] == 'plot3d':
        if output.get('kind') != 'primitiveSeries' or output.get('dimension') != 3:
            raise ValueError('The automatic 3D route did not recognize the typed primitive')
        output = output['primitive']
    if output['source'] != case['request']['arguments']['expression']:
        raise ValueError('The original primitive source changed')
    series = output['series']
    if series['isList'] or series['evaluationCount'] != 1 or len(series['members']) != 1 or len(output['values']) != 1:
        raise ValueError('An atomic spatial primitive must stay a single member')
    record,member = output['values'][0],series['members'][0]
    if record['path'] != [] or member['path'] != [] or member.get('componentError'):
        raise ValueError('Invalid primitive path or component error')
    geometry = member['geometry']
    if geometry['dimension'] != 3:
        raise ValueError('Missing third dimension')
    kind = expected['entity']
    payload = record['value']['spatial']['_0'][kind]['_0']
    if kind == 'sphere':
        if Fraction(rational_text(payload['radius']['exact']['_0'])) != Fraction(expected['radius']):
            raise ValueError('Original sphere radius changed')
        points=[payload['center']]
    elif kind == 'triangle':
        points=payload['vertices']
    else:
        points=[payload['start'],payload['end']]
    original=[tuple(Fraction(rational_text(x['exact']['_0'])) for x in p['coordinates']) for p in points]
    target=[tuple(map(Fraction,p)) for p in expected['points']]
    if original != target:
        raise ValueError('Original exact vertices or endpoints changed')
    coords=[tuple(map(float,p)) for p in target]
    if len(set(coords)) == 1 and (kind != 'sphere' or Fraction(expected['radius']) == 0):
        if coordinate(geometry['point3D']) != coords[0] or 'mesh3D' in geometry or 'curve3D' in geometry:
            raise ValueError('A singleton acquired a fictitious line or surface')
        return
    for key in ['curve3D','mesh3D']:
        if key in geometry and (geometry[key].get('parameters') is not None or geometry[key]['evaluationCount'] != 0):
            raise ValueError('Static primitive gained fictitious sampling parameters')
    if kind == 'sphere':
        return sphere(geometry['mesh3D'],coords[0],float(expected['radius']),case['request']['arguments']['options']['sphereResolution'])
    lines = [[coordinate(p) for p in branch] for branch in geometry['curve3D']['segments']]
    if kind == 'triangle':
        if lines != [coords+[coords[0]]]:
            raise ValueError('Triangle boundary was not closed in the original order')
        direction=cross(difference(coords[1],coords[0]),difference(coords[2],coords[0]))
        if not math.hypot(*direction):
            if 'mesh3D' in geometry:
                raise ValueError('A collinear triangle has no filled face')
            return
        mesh = geometry['mesh3D']
        if [coordinate(p) for p in mesh['vertices']] != coords or len(mesh['triangles']) != 1:
            raise ValueError('Triangle vertices or topology changed')
        for _,normal in faces(mesh,coords):
            if dot(normal,direction)<=0 or any(dot(coordinate(p),direction)<=0 for p in mesh['normals']):
                raise ValueError('Triangle winding or vertex normal was reversed')
        return
    if lines[0] != coords or len(lines) != (5 if kind=='vector' else 1):
        raise ValueError('Endpoint order, shaft or independent arrowhead count changed')
    if kind == 'vector':
        direction = difference(coords[1],coords[0])
        direction = tuple(x/math.hypot(*direction) for x in direction)
        options=case['request']['arguments']['options']
        length=options['arrowheadLength']
        width=length*options['arrowheadWidthRatio']
        if len({line[1] for line in lines[1:]}) != 4:
            raise ValueError('Two 3D arrowhead wings coincide')
        for branch in lines[1:]:
            if len(branch)!=2 or branch[0]!=coords[1]:
                raise ValueError('A wing is detached from the actual terminal point')
            delta=difference(coords[1],branch[1])
            if abs(dot(direction,delta)-length)>2e-14 or abs(math.hypot(*cross(direction,delta))-width)>2e-14:
                raise ValueError('Arrowhead length or orthogonal width changed')


def sample_locus(expected, output):
    tolerance=expected['maxResidual']
    locus=expected['locus']
    if expected['kind']=='mesh':
        if output['kind'] != 'mesh':
            raise ValueError('The coordinate equation did not yield a surface')
        mesh=output['mesh']
        vertices=[coordinate(p) for p in mesh['vertices']]
        if not vertices or mesh['evaluationCount'] <= 0 or mesh.get('parameters') is not None:
            raise ValueError('Surface has no actual Cartesian samples or fabricated parameters')
        for _ in faces(mesh,vertices):
            pass
        for x,y,z in vertices:
            if locus=='sphere': residual=math.hypot(x,y,z)-1
            elif locus=='cylinder': residual=math.hypot(x,y)-1
            elif locus=='horizontal': residual=z
            elif locus=='negative-y':
                if y>=0: raise ValueError('The azimuth at 270 degrees requires y<0')
                residual=x
            elif locus=='azimuth':
                if x<=0: raise ValueError('Spurious surface across the azimuth branch cut or singular axis')
                residual=y
            else: raise ValueError('Unknown mesh reference')
            if abs(residual)>tolerance:
                raise ValueError('A finite mesh vertex misses the independent coordinate equation')
        return
    points=[coordinate(p,'xy') for branch in output['segments'] for p in branch]
    if len(points)<4 or output['evaluationCount']<=0:
        raise ValueError('Missing cross-section samples')
    for u,v in points:
        if locus=='circle': residual=math.hypot(u,v)-1
        elif locus=='horizontal': residual=v
        elif locus=='negative-y':
            if v>=0: raise ValueError('Section crossed the azimuth singularity')
            residual=u
        elif locus=='vertical-pair': residual=abs(u)-1
        else: raise ValueError('Unknown section reference')
        if abs(residual)>tolerance:
            raise ValueError('A section sample misses the independently projected locus')
    if locus=='negative-y':
        if min(p[1] for p in points)>-1.9: raise ValueError('The section misses the lower viewport')
        return
    for axis in range(2 if locus=='circle' else 1):
        if min(p[axis] for p in points)>-0.9 or max(p[axis] for p in points)<0.9:
            raise ValueError('A side of the expected section is missing')


def region(expected, output):
    field=expected['field']
    def inside(x,y,z):
        if field in ['rho','r']:
            square=x*x+y*y+(z*z if field=='rho' else 0)
            return {'<':operator.lt,'<=':operator.le,'>':operator.gt,'>=':operator.ge}[expected['op']](square,1)
        return {'lower-half':y<0,'fourth-quadrant':y<0 and x>0,
                'not-origin':(x,y,z)!=(0,0,0),'positive-z':z>0,'positive-x':x>0 and y==0,
                'axis-inclusive':y==0,'all':True,'empty':False}[field]
    centers=(-1.5,-0.5,0.5,1.5) if field in ['lower-half','fourth-quadrant'] else range(4)
    targets={p for p in product(centers,repeat=3) if inside(*p)}
    actual=output['region']
    cells=[coordinate(p) for p in actual['interiorSamples']]
    issues=[]
    if output['kind']!='region' or output.get('strict') is not expected['strict']:
        issues.append('Missing or incorrect strict-inequality metadata')
    if set(cells)!=targets or len(cells)!=len(targets):
        issues.append(f'Cell membership differs, expected {len(targets)} actual {len(cells)}')
    if coordinate(actual['cellSize'])!=(1,1,1) or actual['estimatedVolume']!=len(targets):
        issues.append('Volume of retained unit cells differs')
    if actual['evaluationCount'] < 64 or 'boundary' not in actual:
        issues.append('Missing actual spatial evaluation or boundary data')
    return issues


def check(case, output, error):
    target=case['expected']
    kind=target['kind']
    if kind in ['evaluation','error']:
        return check_evaluation(case,output,error)
    if error is not None or not isinstance(output,dict):
        return ['Unexpected operation error: '+str(error)]
    try:
        if kind=='primitive': primitive(case,output)
        elif kind in ['mesh','section']: sample_locus(target,output)
        elif kind=='region': return region(target,output)
        else: raise ValueError('Missing spatial reference family')
        return []
    except (TypeError,ArithmeticError,KeyError,IndexError,ValueError) as problem:
        return [str(problem)]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/spatial-entities/ReferenceResults.json')
    parser.add_argument('--baseline',action='store_true')
    args=parser.parse_args()
    binaries=args.binary_dir.resolve()
    def inputs():
        return {'binarySHA256':{name:digest(binaries/name) for name in ['axiom','axiom-mcp']},
                'adjacentResourceSHA256':adjacent_resources(binaries), 'fixtureSHA256':digest(FIXTURE),
                'checkerSHA256':digest(Path(__file__)), 'sourceFingerprint':source_fingerprint()}
    receipt={'schemaVersion':1,'startedAt':datetime.now(timezone.utc).isoformat(),
             'sourceCommit':git_metadata('rev-parse','HEAD'),'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'baselineOnly':args.baseline,'system':platform.system(),'architecture':platform.machine(),
             'transcripts':{},'results':[],'verificationIssues':[],
             'scope':'Independent spatial cases in both helpers. Finite samples cannot establish complete geometry or native acceptance.'}
    try:
        before=inputs()
        receipt.update(before)
        if args.baseline:
            manifest=(binaries/'source.txt').read_text().splitlines()
            sha,fp,*records=manifest
            if {Path(line.split()[1]).name:line.split()[0] for line in records}!=before['binarySHA256']:
                raise ValueError('Frozen binary hashes do not match the supplied source.txt')
            receipt['frozenSource']={'commit':sha,'fingerprint':fp,'manifest':manifest}
        cases=json.loads(FIXTURE.read_text())['cases']
        if not cases or len({c['id'] for c in cases})!=len(cases) or {i for c in cases for i in c['coverageIDs']}!=REQUIREMENTS:
            raise ValueError('Incomplete or duplicated spatial references')
        receipt['caseCount']=len(cases)
        raw=receipt['transcripts']['version']=run([binaries/'axiom','--version'])
        versions,issues=decoded_lines(raw,'version')
        receipt['verificationIssues']+=issues
        if len(versions)!=1:raise ValueError('Expected one executable version')
        actual=receipt['version']=versions[0]
        if not args.baseline and (actual['version']!=version()['semver'] or actual['build']!=str(version()['build'])):
            raise ValueError('The actual version does not match this source')
        requests=[('version',{'operation':'version','arguments':{}})]+[(c['id'],c['request']) for c in cases]
        replies=exchange(binaries,requests,'spatial',receipt,{'semver':actual['version']})
        for reply,unpack in zip(replies['version'],[unpack_cli,unpack_mcp]):
            decoded,error,issues=unpack(reply)
            receipt['verificationIssues']+=issues
            if error or shared_semver(decoded)!=actual['version'] or str(decoded['build'])!=actual['build']:
                raise ValueError('Shared version disagrees with CLI version')
        for case in cases:
            cli,mcp=replies[case['id']]
            x,xe,xi=unpack_cli(cli)
            y,ye,yi=unpack_mcp(mcp)
            xi+=check(case,x,xe)
            yi+=check(case,y,ye)
            if x!=y or xe!=ye:yi.append('CLI and MCP spatial replies differ')
            receipt['results'].append({**case,'cliPassed':not xi,'mcpPassed':not yi,'cliIssues':xi,'mcpIssues':yi})
        receipt['inputsAfter']=inputs()
        if receipt['inputsAfter']!=before:receipt['verificationIssues'].append('Inputs changed during verification')
    except (OSError,ValueError,TypeError,KeyError,IndexError,ArithmeticError) as problem:
        receipt['verificationIssues'].append(str(problem))
    rows=receipt['results']
    receipt['cliPassed']=sum(row['cliPassed'] for row in rows)
    receipt['mcpPassed']=sum(row['mcpPassed'] for row in rows)
    receipt['failedCases']=[row['id'] for row in rows if not row['cliPassed'] or not row['mcpPassed']]
    receipt['byRequirement']={i:[row['id'] for row in rows if i in row['coverageIDs']] for i in sorted(REQUIREMENTS)}
    receipt['passed']=not receipt['verificationIssues'] and not receipt['failedCases'] and len(rows)==receipt.get('caseCount')
    receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(receipt,ensure_ascii=False,indent=2,allow_nan=False)+'\n')
    print(json.dumps({k:receipt.get(k) for k in ['caseCount','cliPassed','mcpPassed','failedCases','verificationIssues','passed']}))
    return 0 if receipt['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
