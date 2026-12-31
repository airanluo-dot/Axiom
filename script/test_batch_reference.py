#!/usr/bin/env python3
"""Exercise ordered calls and real file effects, malformed rows and the batch envelope limit."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from version import ROOT, version


def call(operation, **arguments):
    return {'operation': operation, 'arguments': arguments}


def cases():
    create = call('document.create', path='first.axiom', title='原始文件')
    copied = call('document.copy', path='first.axiom', destination='second.axiom')
    opened = call('document.open', path='second.axiom')
    return {
        'malformed-between-real-writes': [create, {'operation': 'document.open', 'arguments': 'wrong'},
                                         copied, opened],
        'nested-is-never-executed': [create, call('batch', requests=[call('document.create', path='nested.axiom')]),
                                     copied, opened],
        'shape-errors': [None, [], {}, {'operation': ''}, {'operation': 'version'}, call('evaluate', expression='1/3+1/6')],
        'math-and-unknown': [call('evaluate', expression='1/0'), call('missing.operation'),
                             call('evaluate', expression='2^10')],
        'ordered-collision': [create, create, copied, opened],
        'empty': [],
        'at-limit': [call('version')] * 1000,
        'above-limit': [create] + [call('version')] * 1000,
        'missing-array': 'invalid',
    }


def require(ok, message):
    if not ok:
        raise ValueError(message)


def check(name, packet, folder, candidate):
    if name in ('above-limit', 'missing-array'):
        require(packet['issues'], 'An invalid container must fail before executing the first item')
        raw = packet['rawResponse']
        error = raw.get('error') or raw.get('result', {}).get('structuredContent', {}).get('error')
        require(isinstance(error, dict) and 'requests' in error.get('message', ''),
                'Expected a batch envelope diagnostic, not an unrelated operation error')
        require(not any(folder.iterdir()), 'Invalid batch created files')
        return
    require(not packet['issues'], 'Independent rows were replaced with a single batch failure')
    result = packet['value']
    require(result['atomic'] is False, 'Batch did not disclose independent commit semantics')
    rows = result['results']
    flags = {'malformed-between-real-writes': [True, False, True, True],
             'nested-is-never-executed': [True, False, True, True],
             'shape-errors': [False]*5 + [True], 'math-and-unknown': [False,False,True],
             'ordered-collision': [True,False,True,True], 'at-limit': [True]*1000, 'empty': []}[name]
    require(len(rows) == len(flags), 'Rows were dropped or duplicated')
    for index, (entry, ok) in enumerate(zip(rows, flags), 1):
        require(entry['ok'] is ok, f'Unexpected result at {index}')
        if ok:
            require('result' in entry and 'error' not in entry, 'Successful row lost its result')
        else:
            error = entry['error']
            require('result' not in entry and error.get('requestIndex') == index
                    and error.get('code') and error.get('message'), 'Error lost its original position or diagnostic')
            if name in ('nested-is-never-executed','malformed-between-real-writes','shape-errors'):
                require(error['code'] == 'invalid_batch_item', 'Expected malformed entry diagnostic')
    if name in ('malformed-between-real-writes','nested-is-never-executed','ordered-collision'):
        original, copy = folder/'first.axiom', folder/'second.axiom'
        require(original.is_file() and copy.is_file() and not (folder/'nested.axiom').exists(),
                'Wrong real files after the mixed batch')
        require(original.read_bytes() == copy.read_bytes(), 'Copy changed the source bytes')
        require(rows[0]['result'] == json.loads(original.read_bytes()) == rows[2]['result']['document']
                == rows[-1]['result'] and rows[-1]['result']['title'] == '原始文件',
                'Later operations did not read the preceding document')
    elif name == 'at-limit':
        require(all(row['result']['build'] == candidate['build'] for row in rows),
                'The maximum valid batch lost version results')
    elif name in ('shape-errors', 'math-and-unknown'):
        require(rows[-1]['result']['text'] == ('1/2' if name == 'shape-errors' else '1024')
                and rows[-1]['result']['exact'] is True, 'The final exact calculation was lost')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/batch/ReferenceResults.json')
    args = parser.parse_args()
    binary = ROOT/'.build/debug'
    candidate = version()
    live = json.loads(subprocess.check_output([str(binary/'axiom'), '--version']))
    require(live['version'] == candidate['semver'] and live['build'] == str(candidate['build']),
            'Stale helper build')
    tests = cases()
    report = dict(sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status','--porcelain').splitlines(), version=live,
                  binarySHA256={p: digest(binary/p) for p in ['axiom','axiom-mcp']},
                  caseCount=len(tests), protocols={}, nativeUIExecuted=False)
    for protocol in ['CLI','MCP']:
        rows = []
        for name, inputs in tests.items():
            with tempfile.TemporaryDirectory(prefix='Axiom batch ') as scratch:
                folder = Path(scratch).resolve()
                runner = ProtocolRunner(binary, protocol, live, root=folder)
                row = dict(name=name, passed=False, issues=[])
                try:
                    packet = runner.exchange({name: call('batch', requests=inputs)})[name]
                    check(name, packet, folder, candidate)
                    row['passed'] = True
                except Exception as error:
                    row['issues'].append(str(error))
                row['files'] = {p.name: digest(p) for p in folder.glob('*.axiom')}
                row['transcripts'] = runner.transcripts
                rows.append(row)
        report['protocols'][protocol] = dict(results=rows, passedCases=sum(t['passed'] for t in rows))
    report['passed'] = all(p['passedCases'] == len(tests) for p in report['protocols'].values())
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False)+'\n')
    print({name: entry['passedCases'] for name, entry in report['protocols'].items()})
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
