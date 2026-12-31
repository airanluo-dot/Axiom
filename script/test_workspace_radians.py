#!/usr/bin/env python3
"""Check workspace angles across a real edit, file reopen and independent CLI/MCP reads."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import subprocess
import tempfile
import uuid

from release_gate import source_fingerprint
from test_exact_geometry_reference import unpack_cli, unpack_mcp
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from test_radian_propagation_reference import check
from version import ROOT, version

OUTPUT = ROOT / 'artifacts/workspace-radians/ReferenceResults.json'
SOURCES = (
    ('half', 'h=pi/2'),
    ('previous', 'tan(ans)'),
    ('list', 'L=[pi,pi/2,3*pi]'),
    ('function', 'f(t)=tan(t)'),
    ('apply', 'Assign(t)=a->if(true,t,1/0)'),
)
ACTION = 'Assign(h), L[2]->1, b->(pi+10000000000000000)-10000000000000000, c->mean([pi,3*pi])'
REFERENCE_COUNT = 14


def block(label, source):
    return {'id': str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-workspace-radians/' + label)).upper(),
            'kind': 'action' if label == 'apply' else 'expression', 'title': label,
            'source': source, 'enabled': True,
            'style': {'color': '#0A84FF', 'lineWidth': 2, 'opacity': 1}}


def request(name, **arguments):
    return {'operation': name, 'arguments': arguments}


def exchange(runner, requests):
    unpack = unpack_cli if runner.protocol == 'CLI' else unpack_mcp
    return {key: unpack(reply['rawResponse']) for key, reply in runner.exchange(requests).items()}


def perform(runner, operation, **arguments):
    value, error, issues = exchange(runner, {'operation': request(operation, **arguments)})['operation']
    if issues or error or value is None:
        raise ValueError(f'{runner.protocol} {operation} failed: {issues}, {error}')
    return value


def references():
    # The projected value of (pi+10^16)-10^16 is 4. The exact linear form
    # represents pi. This pair cannot be checked by retaining only one of them.
    pole = {'error': 'domain_error'}
    zero = {'bits': 0.0.hex()}
    return [
        ('angle', 'a', {'bits': (math.pi/2).hex()}, {}),
        ('alias', 'tan(a)', pole, {}),
        ('function', 'f(a)', pole, {}),
        ('override', 'f(a)', {'bits': math.tan(math.pi/2).hex(), 'ulps': 2}, {'a': math.pi/2}),
        ('raw', 'sin(real(complex(pi,0)))', {'bits': math.sin(math.pi).hex(), 'ulps': 2}, {}),
        ('projected', 'b', {'bits': (4.0).hex()}, {}),
        ('projected-source', 'sin(b)', zero, {}),
        ('mean', 'cos(c)', {'bits': (1.0).hex()}, {}),
        ('mean-source', 'sin(c)', zero, {}),
        ('first-unmodified', 'sin(L[1])', zero, {}),
        ('changed', 'sin(L[2])', {'bits': math.sin(1.0).hex(), 'ulps': 2}, {}),
        ('last-unmodified', 'sin(L[3])', zero, {}),
        ('nested-selection', 'sin(if([true,false],[L[3],1/0],[1/0,L[1]]))', {'values': [0, 0]}, {}),
        ('discarded', 'tan(if(false,1/0,a))', pole, {}),
    ]


def run_direction(writer, reader, path, result):
    problems = result['issues']
    blocks = [block(*entry) for entry in SOURCES]
    initial = perform(writer, 'document.create', path=str(path), title='Angle sources', blocks=blocks)
    before = perform(reader, 'document.evaluate', path=str(path))
    previous = before['results'][blocks[1]['id']]
    if before['diagnostics'] or previous.get('value') is not None or not previous.get('error'):
        problems.append('tan(ans) after h=pi/2 did not report a pole')
    saved = perform(writer, 'document.action', path=str(path), expectedRevision=initial['revision'], expression=ACTION)
    reopened = perform(reader, 'document.open', path=str(path))
    snapshot = path.read_bytes()
    result['documentText'] = snapshot.decode('utf-8')
    result['documentSHA256'] = digest(path)
    if saved != reopened or json.loads(snapshot) != saved or saved['revision'] == initial['revision']:
        problems.append('The persisted and reopened editable documents differ or the revision was not advanced')
    if initial['id'] != reopened['id'] or [b['id'] for b in reopened['blocks'][:len(blocks)]] != [b['id'] for b in blocks]:
        problems.append('Workspace or existing block identity changed')
    if saved['actionState']['executionIndex'] != '1':
        problems.append('Action event index did not advance exactly once')
    definitions = [b['source'] for b in reopened['blocks'] if b.get('isValueDefinition')]
    for name in ['a', 'b', 'L', 'c']:
        entries = [s for s in definitions if s.startswith(name + '=')]
        if len(entries) != 1 or 'builtin(pi)' not in entries[0] or any(x in entries[0] for x in ['if(', '1/0', 'Assign(']):
            problems.append('Expected a closed, editable binding for ' + name)

    checks = references()
    requests = {key: request('evaluate', document=reopened, expression=expression, variables=variables)
                for key, expression, _, variables in checks}
    replies = exchange(reader, requests)
    for key, expression, expected, _ in checks:
        value, error, issues = replies[key]
        issues += check({'expected': expected}, value, error)
        result['reads'].append({'id': key, 'expression': expression, 'expected': expected, 'issues': issues})
        problems.extend(key + ': ' + issue for issue in issues)

    # The failing second assignment must leave the file, revision and event index untouched.
    attempted = request('document.action', path=str(path), expectedRevision=saved['revision'],
                        expression='safe->1, failure->tan(a)')
    value, error, issues = exchange(reader, {'atomic': attempted})['atomic']
    if issues or value is not None or (error or {}).get('code') != 'domain_error':
        problems.append('The singular action did not fail at its mathematical domain')
    if snapshot != path.read_bytes() or perform(writer, 'document.open', path=str(path)) != saved:
        problems.append('The failed assignment published a partial update')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary = args.binary_dir.resolve()
    fixed = references()
    if len(fixed) != REFERENCE_COUNT or len({row[0] for row in fixed}) != REFERENCE_COUNT:
        raise ValueError('The fixed workspace reference count or IDs changed')
    executable = json.loads(subprocess.check_output([binary / 'axiom', '--version'], text=True))
    release = version()
    if executable['version'] != release['semver'] or executable['build'] != str(release['build']):
        raise ValueError('Wrong build of the real executable')
    result = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
              'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
              'worktreeChanges': git_metadata('status', '--porcelain').splitlines(), 'version': executable,
              'system': platform.system(), 'architecture': platform.machine(), 'entryPointSHA256': digest(Path(__file__)),
              'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
              'adjacentResourceSHA256': adjacent_resources(binary), 'directions': [],
              'caseCount': REFERENCE_COUNT, 'expectedDirections': 2, 'verificationIssues': [],
              'scope': 'Editable document operations only. No native view or physical acceptance.'}
    (ROOT / 'artifacts').mkdir(exist_ok=True)
    for first, second in [('CLI', 'MCP'), ('MCP', 'CLI')]:
        writer, reader = (ProtocolRunner(binary, protocol, executable) for protocol in (first, second))
        item = {'writer': first, 'reader': second, 'issues': [], 'reads': [],
                'transcripts': {first: writer.transcripts, second: reader.transcripts}}
        result['directions'].append(item)
        try:
            with tempfile.TemporaryDirectory(prefix='axiom-angle-', dir=ROOT / 'artifacts') as directory:
                run_direction(writer, reader, Path(directory) / 'angles.axiom', item)
        except (RuntimeError, ValueError, TypeError, KeyError, IndexError, OSError, subprocess.SubprocessError) as exc:
            item['issues'].append(str(exc))
        item['passed'] = not item['issues'] and len(item['reads']) == len(references())
        print(first, 'to', second, sum(not check['issues'] for check in item['reads']), '/', len(references()),
              'reads;', 'passed' if item['passed'] else item['issues'])
    result['sourceFingerprintAfter'] = source_fingerprint()
    if result['sourceFingerprintAfter'] != result['sourceFingerprint']:
        result['verificationIssues'].append('Source changed during workspace verification')
    if digest(Path(__file__)) != result['entryPointSHA256']:
        result['verificationIssues'].append('The fixed reference script changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != result['binarySHA256']:
        result['verificationIssues'].append('An executable changed during workspace verification')
    if adjacent_resources(binary) != result['adjacentResourceSHA256']:
        result['verificationIssues'].append('Executable resources changed during workspace verification')
    result['mathReadCount'] = sum(len(direction['reads']) for direction in result['directions'])
    for protocol in ('CLI', 'MCP'):
        result[protocol.lower() + 'Passed'] = sum(
            not read['issues'] for direction in result['directions']
            if direction['reader'] == protocol for read in direction['reads'])
    result['passed'] = (not result['verificationIssues']
                        and len(result['directions']) == result['expectedDirections']
                        and result['mathReadCount'] == 2 * REFERENCE_COUNT
                        and all(d['passed'] for d in result['directions']))
    result['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
