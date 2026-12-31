#!/usr/bin/env python3
"""Independent real list statistics, percentages and prior-result checks."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
from fractions import Fraction
import json
import math
from pathlib import Path
import platform
from statistics import mean, median, pvariance, variance

from release_gate import source_fingerprint
from test_arc_intersections_reference import exchange
from test_exact_geometry_reference import digest, unpack_cli
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources, shared_semver
from test_normal_tail_reference import unpack_tool
from version import ROOT, version


def exact(value):
    return {'exact': str(Fraction(value))}


def real(value):
    return {'hex': float(value).hex()}


def sequence(values):
    return {'list': [exact(x) for x in values]}


def average_ranks(values):
    # Each observation's rank is the midpoint of the first and last positions
    # in its tie. The reference intentionally uses counting, not a sort pass.
    return [1 + sum(y < x for y in values) + Fraction(sum(y == x for y in values)-1, 2) for x in values]


def paired(xs, ys, kind):
    if kind == 'spearman':
        xs, ys = average_ranks(xs), average_ranks(ys)
    a, b = [Fraction(x) for x in xs], [Fraction(y) for y in ys]
    a0, b0 = mean(a), mean(b)
    cross = sum((x-a0)*(y-b0) for x, y in zip(a, b))
    if kind in ('cov','covp'):
        return cross / (len(a) - int(kind == 'cov'))
    squared = cross*cross / (sum((x-a0)**2 for x in a)*sum((y-b0)**2 for y in b))
    if not cross:
        return 0.0
    with localcontext() as context:
        context.prec = 200
        root = (Decimal(squared.numerator) / Decimal(squared.denominator)).sqrt()
        return float(-root if cross < 0 else root)


def cases():
    rows = []

    def add(identifier, requirements, arguments, expected, operation='evaluate'):
        if isinstance(arguments, str):
            arguments = {'expression': arguments}
        rows.append({'id': identifier, 'requirements': requirements.split(),
                     'request': {'operation': operation, 'arguments': arguments}, 'expected': expected})

    for label, data in [('fractional', [Fraction(-1,3), 5, 2, Fraction(5,9), 5]),
                        ('even', [3, 1, -5, 6]), ('shifted', [10**40+x for x in [0,1,4]])]:
        data = list(map(Fraction, data))
        literal = '['+','.join(map(str, data))+']'
        for function, index, reference in [
                ('mean', 1, mean(data)), ('median', 2, median(data)),
                ('min', 3, min(data)), ('max', 4, max(data)), ('var', 9, variance(data)),
                ('varp', 9, pvariance(data)), ('mad', 12, mean([abs(item-mean(data)) for item in data])),
                ('count', 16, len(data)), ('total', 17, sum(data))]:
            add(label+'-'+function, f'LIST-{index:03}', function+'('+literal+')', exact(reference))
        ordered = sorted(data)
        summary = []
        for q in range(5):
            pos = Fraction(q*(len(data)-1), 4)
            i = int(pos)
            value = ordered[i] if i == pos else ordered[i]+(pos-i)*(ordered[i+1]-ordered[i])
            summary.append(value)
            add(label+'-q'+str(q), 'LIST-005', f'quartile({literal},{q})', exact(value))
        add(label+'-summary', 'LIST-015', 'stats('+literal+')', sequence(summary))
    for label,x,y in [
            ('signed',[1,2,3], [1,4,2]),
            ('ties',[3,3,8,1,4],[-3,1,5,5,1]),
            ('translation',[10**200+i for i in (3,2,1)],[1,2,3]),
            ('reciprocal-units',[10**400,2*10**400],[Fraction(1,10**400),Fraction(2,10**400)]),
            ('balanced',[-10**308,3,10**308],[1,3,1]),
            ('below-range',[Fraction(1,10**300),Fraction(2,10**300)], [Fraction(20,10**300),Fraction(30,10**300)])]:
        source = ','.join('['+','.join(str(q) for q in values)+']' for values in (x,y))
        for function,index in [('cov',10),('covp',11),('corr',13),('spearman',14)]:
            reference = paired(x, y, function)
            add(label+'-'+function, f'LIST-{index:03}', f'{function}({source})',
                exact(reference) if index < 12 else real(reference))
    for label, x, y in [('balanced',[-1e308,3,1e308],[1,3,1]),
                        ('overflow-mean',[1e308,1e308],[2,5]),
                        ('adjacent',[1e16,1e16,1e16+2],[1,2,3]),
                        ('opposite',[-1e200,1e200],[1e-200,-1e-200]),
                        ('quantized-ties',[1,2,2,3],[4,3,3,2])]:
        for op,kind,index in [('covariance','cov',10),('covariance','covp',11),('correlation','corr',13),('spearman','spearman',14)]:
            if len(set(x)) == 1 and index > 11:
                continue
            args = dict(op=op,x=x,y=y)
            if index < 12:
                args['sample'] = index == 10
            add('structured-'+label+'-'+kind, f'LIST-{index:03}', args, real(paired(x, y, kind)), 'statistics')
    add('huge-summary-no-unrelated-sum', 'LIST-015', 'stats([1e308,1e308])', sequence([10**308]*5))
    add('statistics-single', 'LIST-015 LIST-016', {'op':'summary','data':[7]},
        {'fields': {'count':1, 'sum':7, 'minimum':7, 'maximum':7, 'median':7, 'mean':7,
                    'firstQuartile':7, 'thirdQuartile':7, 'populationStandardDeviation':0, 'populationVariance':0},
         'absent':['sampleVariance','sampleStandardDeviation']}, 'statistics')
    add('statistics-five', 'LIST-015 LIST-001 LIST-002 LIST-007 LIST-008 LIST-009',
        {'op':'summary','data':[1,5,2,3,4]},
        {'fields':{'count':5,'sum':15,'minimum':1,'maximum':5,'median':3,'mean':3,
                   'firstQuartile':2,'thirdQuartile':4,'sampleVariance':2.5,'populationVariance':2,
                   'sampleStandardDeviation':math.sqrt(2.5),'populationStandardDeviation':math.sqrt(2)}}, 'statistics')
    for i, (expr, result) in enumerate([('25%*80',20), ('1/4+25%',Fraction(1,2)), ('50%%',Fraction(1,200)),
                                         ('(7/3)％',Fraction(7,300)), ('-125%*4',-5)]):
        add('percent-'+str(i), 'SCI-015', expr, exact(result))
    add('percent-list','SCI-015 SCI-012','[10%,12.5%,200%]',sequence([Fraction(1,10),Fraction(1,8),2]))
    add('real-after-cancellation','LIST-017','total([1e100,cos(0),-1e100])',real(1))
    add('mixed-total','LIST-017',dict(expression='total([a,b,c])',variables={'a':1e308,'b':1e308,'c':-1e308}),real(1e308))
    add('cov-one','LIST-011','covp([7],[8])',exact(0))
    add('join-values','LIST-019','join([3],2,[1,5])',sequence([3,2,1,5]))
    add('ordered-unique','LIST-022','unique([3,1,3,2,2,1])',sequence([3,1,2]))
    for label, key, expr, code in [
            ('empty-mean',1,'mean([])','domain_error'), ('empty-median',2,'median([])','domain_error'),
            ('too-high',5,'quartile([1,2],4+1e-35)','domain_error'),
            ('invalid-degrees',9,'var([1])','domain_error'), ('pair-short',10,'cov([1],[2])','dimension_mismatch'),
            ('pair-mismatch',11,'covp([1,2],[2])','dimension_mismatch'), ('constant',13,'corr([1,1],[3,4])','domain_error')]:
        add('reject-'+label, f'LIST-{key:03}', expr, {'error':code})
    # Check the actual document evaluator, including an error and a disabled
    # block between valid ans consumers. No expected answer enters the request.
    for label, items, answers in [('fractions',['1/3','ans+1/3','2','ans*3','1/0','ans+1'],['1/3','2/3',None,'2','error','3']),
                                 ('percent',['25%','80*ans','99','ans-5','1/0','ans/3'],['1/4','20',None,'15','error','5'])]:
        document=json.loads((ROOT/'Examples/ParabolaAndLine.axiom').read_text())
        style=document['blocks'][0]['style']
        document['blocks']=[dict(id=f'15000000-0000-4000-8000-{i:012d}',kind='expression',title='',
                                 style=style,enabled=i!=2,source=value) for i,value in enumerate(items)]
        add('previous-'+label,'SCI-016 SCI-015' if label=='percent' else 'SCI-016',
            {'document':document}, {'workspace':answers}, 'document.evaluate')
    return rows


def verify_typed(value, expected):
    if 'list' in expected:
        items = value['list']['_0']
        if len(items) != len(expected['list']):
            raise ValueError('Wrong list length')
        for item, reference in zip(items, expected['list']):
            verify_typed(item, reference)
    elif 'exact' in expected:
        q = value['exact']['_0']
        if Fraction(int(q['numerator']), int(q['denominator'])) != Fraction(expected['exact']):
            raise ValueError('Different exact rational')
    else:
        verify_real(value['real']['_0'], expected)


def verify_real(value, expected):
    if type(value) not in (int, float) or not math.isfinite(value) or value != float.fromhex(expected['hex']):
        raise ValueError(f"Actual {value} differs from {float.fromhex(expected['hex'])}")


def verify(row, value, error):
    expected = row['expected']
    try:
        if 'error' in expected:
            if not error or error.get('code') != expected['error'] or not error.get('message'):
                raise ValueError('Incorrect error classification')
        elif error:
            raise ValueError(str(error)[:256])
        elif 'workspace' in expected:
            for block, item in zip(row['request']['arguments']['document']['blocks'], expected['workspace']):
                result = value['results'].get(block['id'])
                if item is None:
                    if result is not None: raise ValueError('Disabled block evaluated')
                elif item=='error':
                    if not result.get('error') or result.get('value') is not None: raise ValueError('Missing domain failure')
                else:
                    verify_typed(result['value'], exact(item))
        elif 'fields' in expected:
            for name, target in expected['fields'].items(): verify_real(value[name], real(target))
            if any(value.get(k) is not None for k in expected.get('absent', [])):
                raise ValueError('An unavailable statistic was supplied')
        elif row['request']['operation']=='statistics':
            verify_real(value, expected)
        else:
            if value['exact'] is not ('hex' not in expected) or not value['text']:
                raise ValueError('Exactness metadata or display text missing')
            verify_typed(value['value'], expected)
    except (KeyError, TypeError, ArithmeticError, AttributeError, ValueError) as issue:
        return [str(issue)]
    return []


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--baseline',action='store_true')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/descriptive/ReferenceResults.json')
    args=parser.parse_args()
    root=args.binary_dir.resolve()
    def inputs():
        return {'sourceFingerprint':source_fingerprint(),'checker':digest(Path(__file__)),
                'binarySHA256':{name:digest(root/name) for name in ['axiom','axiom-mcp']},
                'example':digest(ROOT/'Examples/ParabolaAndLine.axiom'),'resources':adjacent_resources(root)}
    now=lambda:datetime.now(timezone.utc).isoformat()
    data={'startedAt':now(),'sourceCommit':git_metadata('rev-parse','HEAD'),
          'worktreeChanges':git_metadata('status','--porcelain').splitlines(),'system':platform.system(),
          'architecture':platform.machine(),'inputs':inputs(),'transcripts':{},'verificationIssues':[],
          'baselineOnly':args.baseline,'scope':__doc__,'results':[],'byRequirement':{}}
    setup=data['verificationIssues']
    if args.baseline: data['binarySource']=(root/'source.txt').read_text().splitlines()[:2]
    fixed=cases()
    if len(fixed)!=len({r['id'] for r in fixed}): raise ValueError('Duplicate case ID')
    requests=[('version',dict(operation='version',arguments={}))]+[(r['id'],r['request']) for r in fixed]
    outputs=exchange(root, requests,'descriptive',data,version())
    for reply,unpack in zip(outputs['version'],[unpack_cli,lambda value:unpack_tool(value,False)]):
        actual,error,issues=unpack(reply)
        setup.extend(issues)
        if error or shared_semver(actual)!=version()['semver'] or (not args.baseline and str(actual.get('build'))!=str(version()['build'])):
            setup.append('Version mismatch')
    for row in fixed:
        left,right=outputs[row['id']]
        a,ea,la=unpack_cli(left)
        b,eb,lb=unpack_tool(right,row['request']['operation']=='statistics' and 'hex' in row['expected'])
        la+=verify(row,a,ea)
        lb+=verify(row,b,eb)
        if a!=b or ea!=eb: lb.append('CLI/MCP mismatch')
        for key in row['requirements']: data['byRequirement'].setdefault(key,[]).append(row['id'])
        data['results'].append(dict(row,cliPassed=not la,mcpPassed=not lb,cliIssues=la,mcpIssues=lb))
    data['caseCount']=len(fixed)
    data['cliPassed']=sum(r['cliPassed'] for r in data['results'])
    data['mcpPassed']=sum(r['mcpPassed'] for r in data['results'])
    if inputs()!=data['inputs']: setup.append('Source or executables changed during execution')
    data['passed']=not setup and data['cliPassed']==data['mcpPassed']==len(fixed)
    data['finishedAt']=now()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(data,indent=2,ensure_ascii=False,allow_nan=False)+'\n')
    print(json.dumps({k:data[k] for k in ('caseCount','cliPassed','mcpPassed','verificationIssues','passed')}))
    return 0 if data['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
