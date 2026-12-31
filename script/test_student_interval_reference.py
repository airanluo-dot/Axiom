#!/usr/bin/env python3
"""Fixed Student-t interval references through actual CLI and MCP helpers."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
from fractions import Fraction
import json
import math
from pathlib import Path
import platform
import struct

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_rational_partial_fractions_reference import decimal_atan, reference_pi
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/StudentIntervalProbability.json'
OUTPUT = ROOT / 'artifacts/student-interval/ReferenceResults.json'
REFERENCE_HELPER = ROOT / 'script/test_rational_partial_fractions_reference.py'


def primitive(x, degrees):
    """Centered integer-df primitive via a finite cosine-power identity."""
    n = Decimal(degrees)
    angle = decimal_atan(x / n.sqrt())
    exponent = degrees - 1
    if exponent == 0:
        return angle / reference_pi()
    length = (n + x * x).sqrt()
    sine, cosine = x / length, n.sqrt() / length
    integrals = [angle, sine]
    normalizers = [reference_pi() / 2, Decimal(1)]
    for power in range(2, exponent + 1):
        k = Decimal(power)
        integrals.append(sine * cosine ** (power - 1) / k
                         + Decimal(power - 1) * integrals[power - 2] / k)
        normalizers.append(Decimal(power - 1) * normalizers[power - 2] / k)
    return integrals[exponent] / (2 * normalizers[exponent])


def references(fixed):
    results = {}
    for precision in (1200, 1600):
        with localcontext() as context:
            context.prec = precision
            reference_pi.cache_clear()
            for case in fixed:
                if 'expectedErrors' in case:
                    continue
                values = {key: Decimal.from_float(float.fromhex(case[key]))
                          for key in ('lower', 'upper', 'location', 'scale')}
                degrees = case['degrees']
                if type(degrees) is not int or not 1 <= degrees <= 30:
                    raise ValueError('The independent fixed primitive requires integer df in 1...30')
                lower = (values['lower'] - values['location']) / values['scale']
                upper = (values['upper'] - values['location']) / values['scale']
                probability = primitive(upper, degrees) - primitive(lower, degrees)
                if not 0 <= probability <= 1:
                    raise ValueError('Independent probability is outside [0,1]: ' + case['id'])
                rounded = float(probability)
                if precision == 1200:
                    results[case['id']] = {'decimal': str(probability), 'binary64Hex': rounded.hex()}
                elif results[case['id']]['binary64Hex'] != rounded.hex():
                    raise ValueError('The independently refined IEEE projections differ: ' + case['id'])
    return results


def rational_literal(value):
    exact = Fraction(value)
    return str(exact.numerator) if exact.denominator == 1 else '(' + str(exact.numerator) + '/' + str(exact.denominator) + ')'


def cases():
    fixture = json.loads(FIXTURE.read_text())
    fixed = fixture['cases']
    if len(fixed) != 39 or len({case['id'] for case in fixed}) != 39:
        raise ValueError('The original 39 fixed interval cases changed')
    values = references(fixed)
    requests = []
    for case in fixed:
        x = {key: float.fromhex(case[key]) for key in ('lower', 'upper', 'location', 'scale')}
        expression = 'tdist(' + ','.join(rational_literal(v) for v in
            (case['degrees'], x['location'], x['scale'])) + ').cdf(' + ','.join(
                rational_literal(x[key]) for key in ('lower', 'upper')) + ')'
        structured = {'operation': 'distribution', 'arguments': {
            'name': 'tdist', 'op': 'probability', 'df': case['degrees'],
            'shift': x['location'], 'scale': x['scale'], 'lower': x['lower'], 'upper': x['upper']}}
        for route, request in (('structured', structured),
                               ('expression', {'operation': 'evaluate', 'arguments': {'expression': expression}})):
            expected = {'error': case['expectedErrors'][route]} if 'expectedErrors' in case else values[case['id']]
            requests.append({'id': case['id'] + '/' + route, 'route': route,
                             'request': request, 'reference': expected, 'input': case})
    return requests


def check(case, output, error):
    target = case['reference']
    if 'error' in target:
        return [] if isinstance(error, dict) and error.get('code') == target['error'] and error.get('message') else [
            'Expected ' + target['error'] + ' with a diagnostic, received ' + str(error)]
    if error is not None:
        return ['Unexpected operation error: ' + str(error)]
    try:
        actual = output['value']['real']['_0'] if case['route'] == 'expression' else output
        if type(actual) not in (int, float) or not math.isfinite(actual):
            raise ValueError('Expected one finite probability')
        if case['route'] == 'expression' and (output.get('exact') is not False or not output.get('text')):
            raise ValueError('The distribution result lost its numerical value classification')
        expected = float.fromhex(target['binary64Hex'])
        if struct.pack('>d', actual) != struct.pack('>d', expected):
            return [f'Expected exact nearest binary64 {expected.hex()} ({expected!r}), received {float(actual).hex()} ({actual!r})']
        return []
    except (TypeError, ValueError, KeyError, ArithmeticError) as failure:
        return [str(failure)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--check-reference', action='store_true')
    args = parser.parse_args()
    requested = cases()
    if args.check_reference:
        print(json.dumps({'referenceChecked': True, 'fixedInputs': 39, 'protocolCases': len(requested),
                          'decimalPrecisions': [1200, 1600], 'productExecuted': False}))
        return 0
    binary = args.binary_dir.resolve()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'platform': platform.platform(), 'system': platform.system(), 'architecture': platform.machine(),
               'nativeUIExecuted': False, 'fixtureSHA256': digest(FIXTURE), 'scriptSHA256': digest(Path(__file__)),
               'referenceHelperSHA256': digest(REFERENCE_HELPER),
               'binaryDirectory': str(binary), 'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
               'adjacentResourceSHA256': adjacent_resources(binary), 'caseCount': len(requested),
               'referencePrecisions': [1200, 1600], 'referenceULPTolerance': 0,
               'results': {case['id']: {'request': case['request'], 'reference': case['reference']} for case in requested},
               'transcripts': {}, 'protocols': {}, 'verificationIssues': [],
               'scope': 'Fixed Student-t interval probabilities and retained domain controls, not complete distribution/native acceptance.'}
    args.output.parent.mkdir(parents=True, exist_ok=True)

    def retain():
        args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')

    retain()
    version_call = run([binary / 'axiom', '--version'])
    receipt['transcripts']['version'] = version_call
    retain()
    versions, issues = decoded_lines(version_call, 'version')
    receipt['verificationIssues'] += issues
    if len(versions) == 1:
        receipt['version'] = versions[0]
        if versions[0].get('version') != version()['semver'] or versions[0].get('build') != str(version()['build']):
            receipt['verificationIssues'].append('Actual helper version differs from source metadata')
    else:
        receipt['verificationIssues'].append('Expected one actual helper version')

    for protocol in ('CLI', 'MCP'):
        state = {'status': 'not-run', 'executedCases': 0, 'checkedCases': 0, 'passedCases': 0, 'issues': []}
        receipt['protocols'][protocol] = state
        if protocol == 'CLI':
            messages = [case['request'] for case in requested]
            command = [binary / 'axiom', 'serve']
        else:
            messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': PROTOCOL, 'capabilities': {},
                'clientInfo': {'name': 'axiom-student-interval-reference', 'version': '1'}}},
                {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
            messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call', 'params': {
                'name': case['request']['operation'], 'arguments': case['request']['arguments']}} for case in requested]
            command = [binary / 'axiom-mcp']
        record = run(command, ''.join(json.dumps(message, allow_nan=False) + '\n' for message in messages))
        receipt['transcripts'][protocol] = record
        state['status'] = 'transport-recorded'
        retain()  # Original stdout/stderr/exit/timeout survive decode or cardinality failure.
        try:
            replies, issues = decoded_lines(record, protocol)
            state['issues'] += issues
            if protocol == 'CLI':
                pairs = list(zip(requested, replies))
                if len(replies) != len(requested):
                    state['issues'].append('Incomplete or extra CLI replies')
            else:
                by_id = {reply.get('id'): reply for reply in replies if isinstance(reply, dict)}
                if len(by_id) != len(replies):
                    raise ValueError('Nonobject or duplicate MCP replies')
                if by_id.get('initialize', {}).get('result', {}).get('protocolVersion') != PROTOCOL:
                    state['issues'].append('MCP initialization mismatch')
                expected_ids = {case['id'] for case in requested}
                if set(by_id) != expected_ids | {'initialize'}:
                    state['issues'].append('Incomplete or extra MCP response identities')
                pairs = [(case, by_id[case['id']]) for case in requested if case['id'] in by_id]
            state['executedCases'] = len(pairs)
            for case, reply in pairs:
                output, error, problems = unpack_cli(reply) if protocol == 'CLI' else unpack_mcp(
                    reply, numeric_scalar=case['route'] == 'structured')
                problems += check(case, output, error)
                receipt['results'][case['id']][protocol] = {'reply': reply, 'passed': not problems, 'issues': problems}
                state['checkedCases'] += 1
                state['passedCases'] += not problems
            state['status'] = 'complete' if not state['issues'] and len(pairs) == len(requested) else 'incomplete'
        except (ValueError, TypeError, KeyError, ArithmeticError) as failure:
            state['issues'].append(type(failure).__name__ + ': ' + str(failure))
            state['status'] = 'incomplete'
        retain()  # A CLI exception does not prevent the independent MCP batch.

    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']:
        receipt['verificationIssues'].append('Source changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('Actual helper bytes changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']:
        receipt['verificationIssues'].append('Actual helper resources changed during verification')
    for path, key in ((FIXTURE, 'fixtureSHA256'), (Path(__file__), 'scriptSHA256'),
                      (REFERENCE_HELPER, 'referenceHelperSHA256')):
        if digest(path) != receipt[key]:
            receipt['verificationIssues'].append('A fixed input or reference implementation changed: ' + str(path))
    # Use the same count contract as the installed, relocated helper checks.
    # Missing replies have no count. A completed protocol can have 0 passes.
    for protocol, key in (('CLI', 'cliPassed'), ('MCP', 'mcpPassed')):
        state = receipt['protocols'][protocol]
        receipt[key] = state['passedCases'] if state['status'] == 'complete' else None
    receipt['passed'] = not receipt['verificationIssues'] and all(
        state['status'] == 'complete' and state['passedCases'] == len(requested)
        for state in receipt['protocols'].values())
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    retain()
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'protocols', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
