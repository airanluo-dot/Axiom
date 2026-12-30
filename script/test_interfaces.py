#!/usr/bin/env python3
"""End-to-end executable protocol checks, distinct from kernel unit tests."""
import json
import pathlib
import subprocess
import tempfile
ROOT = pathlib.Path(__file__).resolve().parents[1]
subprocess.run(['swift', 'build', '--product', 'axiom'], cwd=ROOT, check=True)
subprocess.run(['swift', 'build', '--product', 'axiom-mcp'], cwd=ROOT, check=True)
binary = pathlib.Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=ROOT, text=True).strip())
cli = binary / 'axiom'
def call(operation, arguments=None):
    payload = json.dumps({'operation':operation,'arguments':arguments or {}})
    output = subprocess.check_output([str(cli), 'request', payload], text=True, timeout=30)
    return json.loads(output)

assert call('evaluate', {'expression':'1/3+1/6'})['text'] == '1/2'
assert call('solve.system', {'equations':['x+y=3','x-y=1'],'unknowns':['x','y']})['status'] == 'unique'
assert 'statisticalChart' in call('schema', {'name':'workspace'})['$defs']
assert call('evaluate', {'expression':'normaldist().cdf(0)'})['text'] == '0.5'
assert call('evaluate', {'expression':'ztest([1,2,3],.5).null(2).p'})['text'] == '1'
ode = call('ode', {'expression':'y','y0':1,'upper':1})
assert ode['success'] and abs(ode['finalState'][0] - 2.718281828459045) < 1e-7
assert ode['acceptedSteps'] > 0 and ode['stopReason'] == 'reachedEnd'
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
    messages = [
        {'jsonrpc':'2.0','id':1,'method':'initialize','params':{'protocolVersion':'2025-11-25','capabilities':{},'clientInfo':{'name':'axiom-integration','version':'1'}}},
        {'jsonrpc':'2.0','method':'notifications/initialized'},
        {'jsonrpc':'2.0','id':2,'method':'tools/list'},
        {'jsonrpc':'2.0','id':3,'method':'tools/call','params':{'name':'document.open','arguments':{'path':'workspace.axiom'}}},
        {'jsonrpc':'2.0','id':4,'method':'tools/call','params':{'name':'evaluate','arguments':{'expression':'sin(pi/2)'}}},
        {'jsonrpc':'2.0','id':5,'method':'tools/call','params':{'name':'evaluate','arguments':{'expression':'1/0'}}},
    ]
    process = subprocess.run([str(binary/'axiom-mcp'),'--root',folder], input='\n'.join(json.dumps(m) for m in messages)+'\n', text=True,capture_output=True,timeout=60,check=True)
    replies = [json.loads(line) for line in process.stdout.splitlines()]
    assert len(replies) == 5 and not process.stderr.strip()
    by_id = {reply['id']:reply for reply in replies}
    assert by_id[1]['result']['serverInfo']['version'] == json.loads(subprocess.check_output([str(cli),'--version'],text=True))['version']
    assert len(by_id[2]['result']['tools']) >= 25
    assert by_id[3]['result']['structuredContent']['variables']['a'] == 3
    assert by_id[4]['result']['isError'] is False
    assert by_id[5]['result']['isError'] is True
    cancellation = messages[:2] + [
        {'jsonrpc':'2.0','id':'mesh','method':'tools/call','params':{'name':'plot3d','arguments':{'kind':'implicit','expression':'x^2+y^2+z^2=1','resolution':128}}},
        {'jsonrpc':'2.0','method':'notifications/cancelled','params':{'requestId':'mesh','reason':'Integration cancellation check'}},
        {'jsonrpc':'2.0','id':'ping','method':'ping'},
    ]
    cancelled = subprocess.run([str(binary/'axiom-mcp'),'--root',folder], input='\n'.join(json.dumps(m) for m in cancellation)+'\n', text=True,capture_output=True,timeout=10,check=True)
    responses = [json.loads(line) for line in cancelled.stdout.splitlines()]
    assert {item['id'] for item in responses} == {1,'ping'} and not cancelled.stderr.strip()
print('CLI, actual decimal precision, disk revisions and MCP stdio interoperability passed.')

