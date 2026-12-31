#!/usr/bin/env python3
"""End-to-end executable protocol checks, distinct from kernel unit tests."""
import json
import hashlib
import math
import pathlib
import platform
import subprocess
import tempfile
import uuid
from datetime import datetime, timezone
from release_gate import source_fingerprint
ROOT = pathlib.Path(__file__).resolve().parents[1]
fingerprint = source_fingerprint()
subprocess.run(['swift', 'build', '--jobs', '2', '--product', 'axiom'], cwd=ROOT, check=True)
subprocess.run(['swift', 'build', '--jobs', '2', '--product', 'axiom-mcp'], cwd=ROOT, check=True)
binary = pathlib.Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=ROOT, text=True).strip())
cli = binary / 'axiom'
binary_hashes = {name: hashlib.sha256((binary/name).read_bytes()).hexdigest() for name in ('axiom', 'axiom-mcp')}
def call(operation, arguments=None):
    payload = json.dumps({'operation':operation,'arguments':arguments or {}})
    output = subprocess.check_output([str(cli), 'request', payload], text=True, timeout=30)
    return json.loads(output)

native_math = call('capabilities')['nativeMath']
locked_versions = {item['name']: item['version'] for item in json.loads((ROOT/'ThirdParty/native-math.lock.json').read_text())['libraries']}
assert native_math['integerLibrary'] == 'GMP' and native_math['integerVersion'] == locked_versions['gmp']
assert native_math['elementaryLibrary'] == 'MPFR' and native_math['elementaryVersion'] == locked_versions['mpfr']
assert native_math['elementaryThreadLocalState'] is True
assert native_math['polynomialLibrary'] == 'SymEngine' and native_math['polynomialVersion'] == locked_versions['symengine']
assert native_math['polynomialFactorLibrary'] == 'FLINT' and native_math['polynomialFactorVersion'] == locked_versions['flint']
assert call('evaluate', {'expression':'1/3+1/6'})['text'] == '1/2'
assert call('solve.system', {'equations':['x+y=3','x-y=1'],'unknowns':['x','y']})['status'] == 'unique'
# Exercise exact factor reuse through each real executable. The last case
# deliberately retains an unresolved cubic; a discovered rational root must
# not turn the remaining numerical isolation into a completeness claim.
solver_cases = [
    ('(3*x+1)^3=0', -2, 2, 'finite', ['-1/3'], 1, True),
    ('(3*x+1)^3/(3*x+1)=0', -2, 2, 'none', [], 0, True),
    ('(3*x+1)*(x^3-x-1)=0', -2, 2, 'finite', ['-1/3'], 2, False),
    # This positive binary64 endpoint has an exact rational square below two.
    # Both sqrt(2) and its negative are outside the interval, even if the
    # current display approximation happens to equal that endpoint.
    ('x^2-2=0', 0, 1.414213562373095, 'none', [], 0, True),
    ('(3*x+1)*(x^2-2)=0', 0, 1.414213562373095, 'none', [], 0, True),
    ('1/(x^2-2)=0', 0, 1.414213562373095, 'none', [], 0, True),
    ('1/(3*x-1)=0', 0, 1/3, 'none', [], 0, True),
    ('1e30*(x-1)*(x+1)-1e30*(x-1)*(x+1)+(x^2-1-2e-40)/(x^2-1-2e-40+1e-60)=0',
     -2, 2, 'undetermined', [], 0, False),
]
solver_outputs = []
for expression, lower, upper, status, exact, count, complete in solver_cases:
    result = call('solve', {'expression':expression, 'lower':lower, 'upper':upper})
    assert result['status'] == status and result['exactRoots'] == exact, result
    assert len(result['roots']) == count and result['isComplete'] is complete, result
    solver_outputs.append(result)
assert abs(solver_outputs[0]['roots'][0] + 1/3) < 1e-15
assert abs(solver_outputs[1]['excludedPoints'][0] + 1/3) < 1e-15
assert abs(solver_outputs[2]['roots'][1] - 1.324717957244746) < 1e-8
assert all(not result['excludedPoints'] for result in solver_outputs[3:7])
# The derivation is transported as a structured shared-engine result. Compare
# its solution to the real solve operation, and retain the rules actually
# observed during that execution. New exact GCD paths have independent roots.
learning_cases = [
    {'expression':solver_cases[0][0], 'lower':-2, 'upper':2,
     'rules':['factor-theorem-and-synthetic-division', 'zero-product-branches'],
     'rootCount':1, 'exactCount':1, 'complete':True},
    {'expression':solver_cases[1][0], 'lower':-2, 'upper':2,
     'rules':['divide-domain-excluded-factor'], 'rootCount':0, 'exactCount':0, 'complete':True},
    {'expression':solver_cases[2][0], 'lower':-2, 'upper':2,
     'rules':['unresolved-polynomial-remainder'], 'rootCount':2, 'exactCount':1, 'complete':False},
    {'expression':solver_cases[4][0], 'lower':0, 'upper':1.414213562373095,
     'rules':['both-square-root-signs'], 'rootCount':0, 'exactCount':0, 'complete':True},
    {'expression':'(x^2-2)^2=0', 'lower':-3, 'upper':3,
     'rules':['square-free-distinct-roots', 'complete-square'],
     'rootCount':2, 'exactCount':2, 'complete':True, 'expectedRoots':[-math.sqrt(2), math.sqrt(2)]},
    {'expression':'(x^2-2)^2*(x^2-3)^2/(x^2-2)=0', 'lower':-2, 'upper':2,
     'rules':['divide-domain-excluded-factor', 'square-free-distinct-roots'],
     'rootCount':2, 'exactCount':2, 'complete':True, 'expectedRoots':[-math.sqrt(3), math.sqrt(3)],
     'expectedExclusions':[-math.sqrt(2), math.sqrt(2)]},
    {'expression':'(x^3-x-1)^2=0', 'lower':-2, 'upper':2,
     'rules':['square-free-distinct-roots', 'unresolved-polynomial-remainder'],
     'rootCount':1, 'exactCount':0, 'complete':False, 'expectedRoots':[1.324717957244746]},
]
learning_outputs = []
for case in learning_cases:
    arguments = {key:case[key] for key in ('expression', 'lower', 'upper')}
    derivation = call('explain.solve', arguments)
    solution = call('solve', arguments)
    assert derivation['solution'] == solution
    assert len(solution['roots']) == case['rootCount'] and len(solution['exactRoots']) == case['exactCount']
    assert solution['isComplete'] is case['complete']
    rules = [step['rule'] for step in derivation['steps']]
    assert all(rule in rules for rule in case['rules']) and rules[-1] == 'original-domain-and-interval-check'
    for field, expected in [('roots', case.get('expectedRoots')), ('excludedPoints', case.get('expectedExclusions'))]:
        if expected is not None:
            assert len(solution[field]) == len(expected)
            assert all(abs(actual-wanted) <= 1e-8 for actual, wanted in zip(solution[field], expected))
    learning_outputs.append(derivation)
assert [step['rule'] for step in learning_outputs[0]['steps']].count('factor-theorem-and-synthetic-division') == 3
assert all(step['rule'] != 'square-free-distinct-roots' for step in learning_outputs[0]['steps'])
term_inputs = [{'query': '驻点'}, {'query': 'STATIONARY POINT'}, {'query': '1/0 + random()'}]
observed_rules = sorted({step['rule'] for output in learning_outputs for step in output['steps']})
term_inputs.extend({'rule': rule, 'query': 'Domain'} for rule in observed_rules)
term_outputs = [call('learning.terms', item) for item in term_inputs]
if (term_outputs[0] != term_outputs[1] or
        not any(term['id'] == 'stationary-point' and term['chinese'] == '驻点'
                and term['english'] == 'Stationary point' for term in term_outputs[0]['concepts']) or
        term_outputs[2]['count'] != 0):
    raise ValueError('Learning concepts differ across languages or query text was interpreted')
for rule, answer in zip(observed_rules, term_outputs[3:]):
    if answer['rule']['id'] != rule or answer['rule']['known'] is not True or ' / ' not in answer['rule']['title']:
        raise ValueError('Missing bilingual title for actual derivation rule '+rule)
unsupported_arguments = {'expression':'sin(x)=0', 'lower':2, 'upper':4}
unsupported_cli = subprocess.run([str(cli), 'request', json.dumps({'operation':'explain.solve', 'arguments':unsupported_arguments})],
                                 text=True, capture_output=True, timeout=30)
assert unsupported_cli.returncode != 0 and not unsupported_cli.stdout.strip()
unsupported_error = json.loads(unsupported_cli.stderr)
assert unsupported_error['code'] == 'unsupported_operation'
assert 'statisticalChart' in call('schema', {'name':'workspace'})['$defs']
assert call('evaluate', {'expression':'normaldist().cdf(0)'})['text'] == '0.5'
assert call('evaluate', {'expression':'ztest([1,2,3],.5).null(2).p'})['text'] == '1'
ode = call('ode', {'expression':'y','y0':1,'upper':1})
assert ode['success'] and abs(ode['finalState'][0] - 2.718281828459045) < 1e-7
assert ode['acceptedSteps'] > 0 and ode['stopReason'] == 'reachedEnd'
fit = call('regression.fit', {'expression':'[1,2.2,2.9,4.2,5.1]~b+m*[0,1,2,3,4]', 'parameters':['b','m']})
assert fit['converged'] and fit['rank'] == 2
assert fit['specification']['observed'] == [1,2.2,2.9,4.2,5.1]
assert all(value is not None for value in fit['standardErrors'])
improper = call('integrate.improper', {'expression':'1/x', 'lower':-1, 'upper':1, 'breakpoints':[0], 'maximumRefinements':12})
assert not improper['converged'] and improper.get('value') is None
series = call('series.analyze', {'expression':'1/2^n', 'from':0, 'maximumTerms':64, 'absoluteTolerance':1e-9})
assert series['convergence'] == 'absolute' and series['toleranceCertified']
assert series['stopReason'] == 'tolerance' and series['evaluations'] == series['termsSummed']
assert series['lastIndex'] == series['termsSummed'] - 1 and series.get('remainderBound') is not None
family = call('plot2d', {'expression':'y=[x,2*x]', 'samples':16})
assert family['kind'] == 'curveSeries' and family['dimension'] == 2
assert [member['path'] for member in family['series']['members']] == [[1],[2]]
for index, member in enumerate(family['series']['members'], 1):
    points = [point for segment in member['geometry']['segments'] for point in segment]
    assert len(points) > 2 and all(abs(point['y'] - index*point['x']) < 1e-12 for point in points)
primitive = call('plot.primitives', {'expression':'[triangle((0,0),(2,0),(0,3)),sphere((1,2,3),0)]'})
assert [member['path'] for member in primitive['series']['members']] == [[1],[2]]
assert len(primitive['values']) == 2 and primitive['series']['evaluationCount'] == 2
assert primitive['series']['members'][1]['geometry']['point3D'] == {'x':1,'y':2,'z':3}
sphere = call('plot3d', {'expression':'sphere((0,0,0),1)', 'options':{'sphereResolution':8}})
assert sphere['kind'] == 'primitiveSeries'
assert len(sphere['primitive']['series']['members'][0]['geometry']['mesh3D']['triangles']) == 224
assert 'primitiveSeries' in call('schema', {'name':'plot-series'})['$defs']
features = call('analyze', {'expression':'(x^2-2*x-35)/(x-7)', 'compareExpressions':['12','x+5']})
assert features['rational']['holes'][0]['exactX'] == '7'
assert features['rational']['holes'][0]['exactLimit'] == '12'
assert features['comparisons'][0]['solution']['status'] == 'none'
assert features['comparisons'][1]['solution']['status'] == 'identity'
assert call('convert', {'value':180,'from':'deg','to':'rad'})['value'] > 3.14
high = call('evaluate', {'expression':'sqrt(2)','digits':50})
assert high['decimal'].startswith('1.4142135623730950488016887242096980785696718753769')
bad = subprocess.run([str(cli),'evaluate','1/0'], text=True, capture_output=True)
assert bad.returncode != 0 and not bad.stdout.strip()
assert json.loads(bad.stderr)['code'] == 'division_by_zero'
with tempfile.TemporaryDirectory(prefix='axiom-protocol-') as folder:
    path = str(pathlib.Path(folder) / 'workspace.axiom')
    document = call('document.create', {'path':path,'title':'Agent integration'})
    document['variables'] = {'a':3}
    saved = call('document.save', {'path':path,'document':document,'expectedRevision':document['revision']})
    assert saved['revision'] != document['revision']
    typed = call('document.action', {'path':path, 'expectedRevision':saved['revision'], 'expression':'L->[1/3,2/3],P->(1,2)'})
    reopened = call('document.open', {'path':path})
    assert typed == reopened and len(typed['blocks']) == 2
    assert call('evaluate', {'expression':'sum(L)', 'document':reopened})['text'] == '1'
    slider_id = str(uuid.uuid4())
    slider_path = str(pathlib.Path(folder) / 'slider.axiom')
    slider = {'id':slider_id, 'kind':'slider', 'title':'Dynamic bound', 'source':'', 'enabled':True,
              'style':{'color':'#0A84FF', 'lineWidth':2, 'opacity':1},
              'slider':{'variable':'a', 'minimum':0, 'maximum':10, 'step':0.25, 'value':0,
                        'period':10, 'maximumExpression':'b'}}
    slider_document = call('document.create', {'title':'Slider transport', 'blocks':[slider]})
    slider_document['variables'] = {'a':0, 'b':20}
    slider_document = call('document.save', {'path':slider_path, 'document':slider_document})
    advanced = call('slider.advance', {'path':slider_path, 'blockID':slider_id, 'elapsedSeconds':1,
                                      'expectedRevision':slider_document['revision']})
    assert advanced['slider']['maximum'] == 20 and advanced['slider']['value'] == 2
    assert call('document.open', {'path':slider_path}) == advanced['document']
    messages = [
        {'jsonrpc':'2.0','id':1,'method':'initialize','params':{'protocolVersion':'2025-11-25','capabilities':{},'clientInfo':{'name':'axiom-integration','version':'1'}}},
        {'jsonrpc':'2.0','method':'notifications/initialized'},
        {'jsonrpc':'2.0','id':2,'method':'tools/list'},
        {'jsonrpc':'2.0','id':3,'method':'tools/call','params':{'name':'document.open','arguments':{'path':'workspace.axiom'}}},
        {'jsonrpc':'2.0','id':4,'method':'tools/call','params':{'name':'evaluate','arguments':{'expression':'sin(pi/2)'}}},
        {'jsonrpc':'2.0','id':5,'method':'tools/call','params':{'name':'evaluate','arguments':{'expression':'1/0'}}},
        {'jsonrpc':'2.0','id':6,'method':'tools/call','params':{'name':'limit.analyze','arguments':{'expression':'(3*x^2+1)/(2*x^2-7)','point':{'kind':'positiveInfinity'}}}},
        {'jsonrpc':'2.0','id':7,'method':'tools/call','params':{'name':'plot.primitives','arguments':{'expression':'vector((1,2),(4,2))','dimension':2}}},
        {'jsonrpc':'2.0','id':8,'method':'tools/call','params':{'name':'plot2d','arguments':{'expression':'[x,x^2]','samples':16}}},
        {'jsonrpc':'2.0','id':9,'method':'tools/call','params':{'name':'analyze','arguments':{'expression':'(3*x-1)/(3*x-1+0.00000000000000000001)','lower':0,'upper':1,'compareExpressions':['0']}}},
        {'jsonrpc':'2.0','id':10,'method':'tools/call','params':{'name':'slider.resolve','arguments':{'path':'slider.axiom','blockID':slider_id}}},
    ]
    messages.extend({'jsonrpc':'2.0', 'id':11+index, 'method':'tools/call',
                     'params':{'name':'solve', 'arguments':{'expression':case[0], 'lower':case[1], 'upper':case[2]}}}
                    for index, case in enumerate(solver_cases))
    messages.extend({'jsonrpc':'2.0', 'id':'learning-'+str(index), 'method':'tools/call',
                     'params':{'name':'explain.solve', 'arguments':{key:case[key] for key in ('expression','lower','upper')}}}
                    for index, case in enumerate(learning_cases))
    messages.extend({'jsonrpc':'2.0', 'id':'term-'+str(index), 'method':'tools/call',
                     'params':{'name':'learning.terms', 'arguments':arguments}}
                    for index, arguments in enumerate(term_inputs))
    messages.append({'jsonrpc':'2.0', 'id':'unsupported-learning', 'method':'tools/call',
                     'params':{'name':'explain.solve', 'arguments':unsupported_arguments}})
    process = subprocess.run([str(binary/'axiom-mcp'),'--root',folder], input='\n'.join(json.dumps(m) for m in messages)+'\n', text=True,capture_output=True,timeout=60,check=True)
    replies = [json.loads(line) for line in process.stdout.splitlines()]
    assert len(replies) == 11 + len(solver_cases) + len(learning_cases) + len(term_inputs) and not process.stderr.strip()
    by_id = {reply['id']:reply for reply in replies}
    assert by_id[1]['result']['serverInfo']['version'] == json.loads(subprocess.check_output([str(cli),'--version'],text=True))['version']
    assert len(by_id[2]['result']['tools']) >= 25
    tool_names = {tool['name'] for tool in by_id[2]['result']['tools']}
    assert {'regression.fit', 'limit.analyze', 'integrate.improper', 'series.analyze', 'plot.primitives', 'plot.colors'} <= tool_names
    assert by_id[3]['result']['structuredContent']['variables']['a'] == 3
    assert by_id[4]['result']['isError'] is False
    assert by_id[5]['result']['isError'] is True
    assert by_id[6]['result']['isError'] is False
    limit = by_id[6]['result']['structuredContent']
    assert limit['exactValue'] == '3/2' and limit['isProven'] and limit['classification'] == 'finite'
    assert by_id[7]['result']['isError'] is False and by_id[8]['result']['isError'] is False
    arrow = by_id[7]['result']['structuredContent']['series']['members'][0]['geometry']['curve2D']
    assert len(arrow['segments']) == 3 and arrow['segments'][0] == [{'x':1,'y':2},{'x':4,'y':2}]
    assert [member['path'] for member in by_id[8]['result']['structuredContent']['series']['members']] == [[1],[2]]
    assert by_id[9]['result']['isError'] is False
    near_pole = by_id[9]['result']['structuredContent']
    assert near_pole['zeros']['exactRoots'] == ['1/3']
    intersection = near_pole['comparisons'][0]['points'][0]
    assert intersection['exactX'] == '1/3' and intersection['exactY'] == '0'
    resolved_slider = by_id[10]['result']
    assert resolved_slider['isError'] is False
    assert resolved_slider['structuredContent'] == advanced['slider']
    assert json.loads(resolved_slider['content'][0]['text']) == advanced['slider']
    for index, expected in enumerate(solver_outputs):
        actual = by_id[11+index]['result']
        assert actual['isError'] is False
        assert actual['structuredContent'] == expected
        assert json.loads(actual['content'][0]['text']) == expected
    for index, expected in enumerate(learning_outputs):
        actual = by_id['learning-'+str(index)]['result']
        assert actual['isError'] is False and actual['structuredContent'] == expected
        assert json.loads(actual['content'][0]['text']) == expected
    for index, expected in enumerate(term_outputs):
        actual = by_id['term-'+str(index)]['result']
        if actual['isError'] is not False or actual['structuredContent'] != expected or json.loads(actual['content'][0]['text']) != expected:
            raise ValueError('MCP and CLI learning entries differ')
    unsupported_mcp = by_id['unsupported-learning']['result']
    assert unsupported_mcp['isError'] is True
    assert unsupported_mcp['structuredContent']['error'] == unsupported_error
    assert json.loads(unsupported_mcp['content'][0]['text']) == unsupported_error
    cancellation = messages[:2] + [
        {'jsonrpc':'2.0','id':'mesh','method':'tools/call','params':{'name':'plot3d','arguments':{'kind':'implicit','expression':'x^2+y^2+z^2=1','resolution':128}}},
        {'jsonrpc':'2.0','method':'notifications/cancelled','params':{'requestId':'mesh','reason':'Integration cancellation check'}},
        {'jsonrpc':'2.0','id':'ping','method':'ping'},
    ]
    cancelled = subprocess.run([str(binary/'axiom-mcp'),'--root',folder], input='\n'.join(json.dumps(m) for m in cancellation)+'\n', text=True,capture_output=True,timeout=10,check=True)
    responses = [json.loads(line) for line in cancelled.stdout.splitlines()]
    assert {item['id'] for item in responses} == {1,'ping'} and not cancelled.stderr.strip()
if source_fingerprint() != fingerprint:
    raise RuntimeError('Source changed during protocol verification')
if any(hashlib.sha256((binary/name).read_bytes()).hexdigest() != value for name,value in binary_hashes.items()):
    raise RuntimeError('A protocol binary changed during verification')
receipt = {
    'learningTerms':{'requests':term_inputs, 'cli':term_outputs, 'mcp':[by_id['term-'+str(i)]['result'] for i in range(len(term_inputs))]},
    'schemaVersion':1, 'recordedAt':datetime.now(timezone.utc).isoformat(),
    'sourceCommit':subprocess.check_output(['git','-c','safe.directory='+str(ROOT),'rev-parse','HEAD'],cwd=ROOT,text=True).strip(),
    'sourceFingerprint':fingerprint, 'system':platform.system(), 'architecture':platform.machine(),
    'version':json.loads(subprocess.check_output([str(cli),'--version'],text=True)),
    'binarySHA256':binary_hashes, 'solverCaseCount':len(solver_cases), 'learningCaseCount':len(learning_cases),
    'solverCases':[{'request':{'operation':'solve','arguments':{'expression':case[0],'lower':case[1],'upper':case[2]}},
                    'expected':{'status':case[3],'exactRoots':case[4],'rootCount':case[5],'isComplete':case[6]},
                    'CLI':result,'MCP':by_id[11+index]['result']['structuredContent'],'passed':True}
                   for index,(case,result) in enumerate(zip(solver_cases,solver_outputs))],
    'learningCases':[{'request':{'operation':'explain.solve','arguments':{key:case[key] for key in ('expression','lower','upper')}},
                      'expected':{key:value for key,value in case.items() if key not in ('expression','lower','upper')},
                      'CLI':result,'MCP':by_id['learning-'+str(index)]['result']['structuredContent'],'passed':True}
                     for index,(case,result) in enumerate(zip(learning_cases,learning_outputs))],
    'unsupportedDerivation':{'arguments':unsupported_arguments,'CLI':unsupported_error,
                             'MCP':unsupported_mcp['structuredContent']['error'],'passed':True},
    'otherProtocolChecksPassed':True,
}
receipt_path = ROOT/'artifacts/protocol/InterfaceResults.json'
receipt_path.parent.mkdir(parents=True,exist_ok=True)
receipt_path.write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
print('CLI/MCP interoperability passed: linked libraries, precision, 8 solver cases, 7 shared derivations, typed unsupported derivation, documents/sliders, plotting and cancellation. Receipt: artifacts/protocol/InterfaceResults.json')

