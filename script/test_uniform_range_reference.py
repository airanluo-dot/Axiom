#!/usr/bin/env python3
"""Independent exact-range uniform references through real CLI and MCP."""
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
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/UniformDistributionRange.json'
OUTPUT = ROOT / 'artifacts/uniform-range/ReferenceResults.json'


def original_number(value):
    return -0.0 if value == '-0' else int(value)


def exact(value):
    return Fraction(float.fromhex(value))


def literal(value):
    q = Fraction(value)
    return str(q.numerator) if q.denominator == 1 else '(' + str(q.numerator) + '/' + str(q.denominator) + ')'


def projected(q):
    return {'rational': str(q), 'binary64Hex': float(q).hex()}


def moment(q, square_root=False):
    # Preserve the existing optional-summary contract on the unrounded value.
    # In particular, a positive value below least stays omitted even when its
    # nearest IEEE rounding would equal least.
    least = Fraction(float.fromhex('0x0.0000000000001p-1022'))
    greatest = Fraction(float.fromhex('0x1.fffffffffffffp+1023'))
    lower, upper = (least * least, greatest * greatest) if square_root else (least, greatest)
    if q != 0 and not lower <= abs(q) <= upper:
        return {'state': 'outside-binary64-range', 'rational': str(q), 'squareRoot': square_root}
    if square_root:
        projections = []
        for precision in (1400, 1800):
            with localcontext() as context:
                context.prec = precision
                value = (Decimal(q.numerator) / Decimal(q.denominator)).sqrt()
                projections.append(float(value))
        if projections[0].hex() != projections[1].hex():
            raise ValueError('Independent standard-deviation projections disagree')
        rounded = projections[0]
    else:
        try:
            rounded = float(q)
        except OverflowError:
            rounded = math.inf if q > 0 else -math.inf
    if not math.isfinite(rounded) or rounded == 0 and q != 0:
        return {'state': 'outside-binary64-range', 'rational': str(q), 'squareRoot': square_root}
    return {'state': 'finite', 'binary64Hex': rounded.hex(), 'rational': str(q), 'squareRoot': square_root}


def moments(a, b):
    mean, variance = (a + b) / 2, (b - a) ** 2 / 12
    return {'mean': moment(mean), 'median': {'state': 'finite', **projected(mean)},
            'variance': moment(variance), 'standardDeviation': moment(variance, square_root=True)}


def grid(seed, count):
    # The existing documented SimulationRandom open grid; arithmetic is
    # independent of the product's uniform-distribution/quantile implementation.
    mask = (1 << 64) - 1
    state = seed
    result = []
    for _ in range(count):
        state = (state + 0x9e3779b97f4a7c15) & mask
        word = state
        word = ((word ^ (word >> 30)) * 0xbf58476d1ce4e5b9) & mask
        word = ((word ^ (word >> 27)) * 0x94d049bb133111eb) & mask
        word ^= word >> 31
        result.append(Fraction(2 * (word >> 12) + 1, 1 << 53))
    return result


def requests():
    fixture = json.loads(FIXTURE.read_text())
    fixed = fixture['cases']
    if len(fixed) != 48 or len({case['id'] for case in fixed}) != 48:
        raise ValueError('The original 48 fixed inputs changed')
    result = []
    for case in fixed:
        a, b = exact(case['minimum']), exact(case['maximum'])
        prefix = 'uniformdist(' + literal(a) + ',' + literal(b) + ')'
        arguments = {'name': 'uniform', 'minimum': float(a), 'maximum': float(b)}
        op = case['op']
        expected = case.get('expectedErrors')
        scalar = None
        if op in ('pdf', 'cdf'):
            x = exact(case['x'])
            arguments.update(op=op, x=float(x))
            expression = prefix + '.' + op + '(' + literal(x) + ')'
            if not expected:
                scalar = (Fraction(1, 1) / (b - a) if a <= x <= b else Fraction(0)) if op == 'pdf' else (
                    Fraction(0) if x <= a else Fraction(1) if x >= b else (x - a) / (b - a))
        elif op == 'probability':
            lower, upper = exact(case['lower']), exact(case['upper'])
            arguments.update(op=op, lower=float(lower), upper=float(upper))
            expression = prefix + '.cdf(' + literal(lower) + ',' + literal(upper) + ')'
            if not expected:
                scalar = max(Fraction(0), min(b, upper) - max(a, lower)) / (b - a)
        elif op == 'quantile':
            p = exact(case['p'])
            arguments.update(op=op, p=float(p))
            expression = prefix + '.inversecdf(' + literal(p) + ')'
            if not expected:
                scalar = a * (1 - p) + b * p
        elif op == 'summary':
            summary = moments(a, b)
            arguments['op'] = 'summary'
            result.append({'id': case['id'] + '/structured', 'route': 'structured', 'kind': 'summary',
                           'request': {'operation': 'distribution', 'arguments': arguments},
                           'reference': summary, 'input': case})
            for field, member in (('mean', 'mean'), ('median', 'median'), ('variance', 'variance'),
                                  ('standardDeviation', 'stdev')):
                field_expected = summary[field]
                target = field_expected if field_expected['state'] == 'finite' else {
                    'error': 'domain_error', 'messageContains': field + ' is undefined or outside binary64'}
                result.append({'id': case['id'] + '/' + field, 'route': 'expression', 'kind': 'number',
                    'request': {'operation': 'evaluate', 'arguments': {'expression': prefix + '.' + member}},
                    'reference': target, 'input': case})
            continue
        elif op == 'sample':
            count, seed = case['count'], case['seed']
            arguments.update(op='sample', count=count, seed=seed)
            values = [float(a * (1 - p) + b * p).hex() for p in grid(seed, count)]
            result.append({'id': case['id'] + '/structured', 'route': 'structured', 'kind': 'sample',
                'request': {'operation': 'distribution', 'arguments': arguments},
                'reference': {'count': count, 'sampleHex': values}, 'input': case})
            result.append({'id': case['id'] + '/expression', 'route': 'expression', 'kind': 'sample',
                'request': {'operation': 'evaluate', 'arguments': {
                    'expression': prefix + '.random(' + str(count) + ')', 'randomSeed': str(seed)}},
                'reference': {'count': count, 'lowerHex': float(a).hex(), 'upperHex': float(b).hex(),
                              'checks': 'finite support, cardinality and cross-protocol seed repeatability'},
                'input': case})
            continue
        else:
            raise ValueError('Unknown fixed operation: ' + op)
        for route, request in (
            ('structured', {'operation': 'distribution', 'arguments': arguments}),
            ('expression', {'operation': 'evaluate', 'arguments': {'expression': expression}})):
            target = {'error': expected[route]} if expected else projected(scalar)
            result.append({'id': case['id'] + '/' + route, 'route': route, 'kind': 'number',
                           'request': request, 'reference': target, 'input': case})
    if len(result) != 111 or len({case['id'] for case in result}) != 111:
        raise ValueError('The original 111 expanded requests changed')
    return result


def same(actual, target):
    if type(actual) not in (int, float) or not math.isfinite(actual):
        return False
    return struct.pack('>d', actual) == struct.pack('>d', float.fromhex(target))


def sample_values(case, output):
    if case['route'] == 'structured':
        values = output
    else:
        if output.get('exact') is not (case['reference']['count'] == 0) or not output.get('text'):
            raise ValueError('A sampled list lost its actual numerical/exact-empty classification')
        values = [value['real']['_0'] for value in output['value']['list']['_0']]
    if not isinstance(values, list) or any(type(value) not in (int, float) or not math.isfinite(value) for value in values):
        raise ValueError('Samples must be actual finite numeric values')
    return values


def check(case, output, error):
    target = case['reference']
    if 'error' in target:
        if (not isinstance(error, dict) or error.get('code') != target['error']
                or not isinstance(error.get('message'), str) or not error['message']):
            return ['Expected ' + target['error'] + ' with a diagnostic, received ' + str(error)]
        if target.get('messageContains') and target['messageContains'] not in error['message']:
            return ['Expected the actual field-range diagnostic, received ' + error['message']]
        return []
    if error is not None:
        return ['Unexpected operation error: ' + str(error)]
    try:
        if case['kind'] == 'summary':
            if not isinstance(output, dict):
                raise ValueError('Expected the actual structured distribution summary')
            omitted = False
            for field, expected in target.items():
                if expected['state'] == 'finite':
                    if not same(output.get(field), expected['binary64Hex']):
                        raise ValueError('Summary ' + field + ' differs from independent nearest binary64')
                else:
                    omitted = True
                    if output.get(field) is not None:
                        raise ValueError('A genuinely unrepresentable ' + field + ' must be omitted')
            if omitted and not output.get('notes'):
                raise ValueError('Omitted moments require an explicit diagnostic note')
            return []
        if case['kind'] == 'sample':
            values = sample_values(case, output)
            if len(values) != target['count']:
                raise ValueError('Sample cardinality differs')
            if 'sampleHex' in target:
                if any(not same(actual, expected) for actual, expected in zip(values, target['sampleHex'])):
                    raise ValueError('Fixed seed samples differ from exact final affine projections')
            elif any(not float.fromhex(target['lowerHex']) <= value <= float.fromhex(target['upperHex']) for value in values):
                raise ValueError('A sample lies outside the actual finite support')
            return []
        actual = output['value']['real']['_0'] if case['route'] == 'expression' else output
        if case['route'] == 'expression' and (output.get('exact') is not False or not output.get('text')):
            raise ValueError('The result lost its numerical value classification')
        if not same(actual, target['binary64Hex']):
            raise ValueError('Expected nearest binary64 ' + target['binary64Hex'] + ', received ' + repr(actual))
        return []
    except (TypeError, ValueError, KeyError, ArithmeticError) as failure:
        return [str(failure)]


def unpack_sample(reply):
    # A sample is an array, so its MCP structuredContent is the declared result
    # envelope. Do not infer this contract from the response's apparent shape.
    if isinstance(reply, dict) and isinstance(reply.get('result'), dict) and reply['result'].get('isError') is True:
        return unpack_mcp(reply)
    try:
        if reply.get('jsonrpc') != '2.0' or 'error' in reply:
            raise ValueError('MCP transport error or missing version')
        tool = reply['result']
        if tool.get('isError') is not False:
            raise ValueError('Missing explicit MCP success classification')
        structured, content = tool['structuredContent'], tool['content']
        if not isinstance(structured, dict) or set(structured) != {'result'} or not isinstance(structured['result'], list):
            raise ValueError('Expected exactly one MCP numeric-list result')
        if not isinstance(content, list) or len(content) != 1 or content[0].get('type') != 'text':
            raise ValueError('Expected exactly one raw MCP text response')
        parsed = json.loads(content[0]['text'], parse_int=original_number)
        if parsed != structured['result']:
            raise ValueError('MCP text and structured sample responses differ')
        return structured['result'], None, []
    except (ValueError, TypeError, KeyError) as failure:
        return None, None, [str(failure)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--check-reference', action='store_true')
    args = parser.parse_args()
    requested = requests()
    if args.check_reference:
        print(json.dumps({'fixedInputs': 48, 'protocolRequests': len(requested), 'referenceULPTolerance': 0,
                          'standardDeviationPrecisions': [1400, 1800], 'productExecuted': False}))
        return 0
    binary = args.binary_dir.resolve()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'platform': platform.platform(), 'system': platform.system(), 'architecture': platform.machine(),
        'nativeUIExecuted': False, 'fixtureSHA256': digest(FIXTURE), 'scriptSHA256': digest(Path(__file__)),
        'binaryDirectory': str(binary), 'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
        'adjacentResourceSHA256': adjacent_resources(binary), 'caseCount': len(requested),
        'referenceULPTolerance': 0,
        'results': {case['id']: {'request': case['request'], 'reference': case['reference']} for case in requested},
        'transcripts': {}, 'protocols': {}, 'verificationIssues': [],
        'scope': 'Fixed uniform finite-range operations and controls; not full distribution, native or release acceptance.'}
    args.output.parent.mkdir(parents=True, exist_ok=True)

    def retain():
        args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')

    retain()
    version_record = run([binary / 'axiom', '--version'])
    receipt['transcripts']['version'] = version_record
    retain()
    versions, issues = decoded_lines(version_record, 'version')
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
            messages, command = [case['request'] for case in requested], [binary / 'axiom', 'serve']
        else:
            messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': PROTOCOL, 'capabilities': {},
                'clientInfo': {'name': 'axiom-uniform-range-reference', 'version': '1'}}},
                {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
            messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call', 'params': {
                'name': case['request']['operation'], 'arguments': case['request']['arguments']}} for case in requested]
            command = [binary / 'axiom-mcp']
        record = run(command, ''.join(json.dumps(message, allow_nan=False) + '\n' for message in messages))
        receipt['transcripts'][protocol] = record
        state['status'] = 'transport-recorded'
        retain()
        try:
            replies, issues = decoded_lines(record, protocol)
            state['issues'] += issues
            # Preserve the sign of legitimate JSON "-0" number tokens.
            raw_lines = [line for line in record.get('stdout', '').splitlines() if line.strip()]
            if len(replies) == len(raw_lines):
                replies = [json.loads(line, parse_int=original_number) for line in raw_lines]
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
                if set(by_id) != {case['id'] for case in requested} | {'initialize'}:
                    state['issues'].append('Incomplete or extra MCP reply identities')
                pairs = [(case, by_id[case['id']]) for case in requested if case['id'] in by_id]
            state['executedCases'] = len(pairs)
            for case, reply in pairs:
                if protocol == 'CLI':
                    output, error, problems = unpack_cli(reply)
                elif case['route'] == 'structured' and case['kind'] == 'sample':
                    output, error, problems = unpack_sample(reply)
                else:
                    output, error, problems = unpack_mcp(reply, numeric_scalar=case['route'] == 'structured' and case['kind'] == 'number')
                problems += check(case, output, error)
                entry = {'reply': reply, 'passed': not problems, 'issues': problems}
                if not problems and case['kind'] == 'sample':
                    entry['sampleHex'] = [float(value).hex() for value in sample_values(case, output)]
                receipt['results'][case['id']][protocol] = entry
                state['checkedCases'] += 1
                state['passedCases'] += not problems
            state['status'] = 'complete' if not state['issues'] and len(pairs) == len(requested) else 'incomplete'
        except (ValueError, TypeError, KeyError, ArithmeticError) as failure:
            state['issues'].append(type(failure).__name__ + ': ' + str(failure))
            state['status'] = 'incomplete'
        retain()
    for case in requested:
        if case['kind'] == 'sample':
            actual = receipt['results'][case['id']]
            if 'sampleHex' in actual.get('CLI', {}) and 'sampleHex' in actual.get('MCP', {}):
                if actual['CLI']['sampleHex'] != actual['MCP']['sampleHex']:
                    receipt['verificationIssues'].append('Same explicit seed differs between interfaces: ' + case['id'])
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']:
        receipt['verificationIssues'].append('Source changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('Actual helper bytes changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']:
        receipt['verificationIssues'].append('Actual helper resources changed during verification')
    for path, key in ((FIXTURE, 'fixtureSHA256'), (Path(__file__), 'scriptSHA256')):
        if digest(path) != receipt[key]:
            receipt['verificationIssues'].append('Fixed inputs or reference source changed')
    receipt['cliPassed'] = receipt['protocols']['CLI']['passedCases']
    receipt['mcpPassed'] = receipt['protocols']['MCP']['passedCases']
    receipt['passed'] = not receipt['verificationIssues'] and all(
        state['status'] == 'complete' and state['passedCases'] == len(requested) for state in receipt['protocols'].values())
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    retain()
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'protocols', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
