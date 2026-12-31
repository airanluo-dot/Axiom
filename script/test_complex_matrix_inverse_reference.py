#!/usr/bin/env python3
"""Fixed complex-inverse references through the actual CLI and MCP."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_normal_tail_reference import unpack_tool
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ComplexMatrixInverse.json'
CASE_COUNT = 32
ZERO = (Q(0), Q(0))
ONE = (Q(1), Q(0))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def add(a, b):
    return (a[0] + b[0], a[1] + b[1])


def neg(a):
    return (-a[0], -a[1])


def mul(a, b):
    return (a[0]*b[0] - a[1]*b[1], a[0]*b[1] + a[1]*b[0])


def divide(a, b):
    norm = b[0]*b[0] + b[1]*b[1]
    require(norm != 0, 'Independent reference division by zero')
    return ((a[0]*b[0] + a[1]*b[1])/norm, (a[1]*b[0] - a[0]*b[1])/norm)


def determinant(rows):
    """Independent small Laplace expansion, with no row reduction."""
    if not rows:
        return ONE
    result = ZERO
    for column, value in enumerate(rows[0]):
        minor = [row[:column] + row[column+1:] for row in rows[1:]]
        term = mul(value, determinant(minor))
        result = add(result, term if column % 2 == 0 else neg(term))
    return result


def product(a, b):
    return [[sum_complex(mul(x, y) for x, y in zip(row, column))
             for column in zip(*b)] for row in a]


def sum_complex(values):
    result = ZERO
    for value in values:
        result = add(result, value)
    return result


def source_matrix(case):
    rows = case['sourceValues']
    scalar = (lambda x: Q.from_float(float(x))) if case['sourceArithmetic'] == 'binary64-components' else Q
    require(1 <= len(rows) <= 4 and all(len(row) == len(rows) for row in rows), 'Reference dimensions changed')
    return [[(scalar(cell[0]), scalar(cell[1])) for cell in row] for row in rows]


def reference_inverse(case):
    a = source_matrix(case)
    d, n = determinant(a), len(a)
    require(d != ZERO, 'Inverse fixture is singular')
    inverse = []
    for row in range(n):
        values = []
        for column in range(n):
            # The adjugate transposes the cofactor matrix.
            minor = [[a[i][j] for j in range(n) if j != row] for i in range(n) if i != column]
            cofactor = determinant(minor)
            if (row + column) % 2:
                cofactor = neg(cofactor)
            values.append(divide(cofactor, d))
        inverse.append(values)
    identity = [[ONE if i == j else ZERO for j in range(n)] for i in range(n)]
    require(product(a, inverse) == identity and product(inverse, a) == identity,
            'Independent adjugate failed an exact two-sided identity')
    result = inverse
    for _ in range(1, case['expected'].get('power', 1)):
        result = product(result, inverse)
    return result


def finite(value):
    require(type(value) in (int, float) and math.isfinite(value), 'Expected a finite numeric scalar')
    return float(value)


def cell(value):
    require(isinstance(value, dict) and len(value) == 1, 'Missing typed matrix scalar')
    if 'complex' in value:
        raw = value['complex']['_0']
        real, imaginary = finite(raw['real']), finite(raw['imaginary'])
        return (Q(real), Q(imaginary)), (real, imaginary), False
    if 'real' in value:
        real = finite(value['real']['_0'])
        return (Q(real), Q(0)), (real, 0.0), False
    raw = value['exact']['_0']
    rational = Q(int(raw['numerator']), int(raw['denominator']))
    require(raw == {'numerator': str(rational.numerator), 'denominator': str(rational.denominator)},
            'Noncanonical exact scalar')
    return (rational, Q(0)), (None, None), True


def check(case, output, error):
    expected = case['expected']
    if expected['kind'] == 'error':
        require(isinstance(error, dict) and error.get('code') == expected['code'],
                'Expected structured error ' + expected['code'] + ', received ' + str(error))
        require(expected.get('messageContains', '').lower() in error.get('message', '').lower(),
                'Required error distinction is missing')
        return
    require(error is None, 'Unexpected operation error: ' + str(error))
    require(output['exact'] is expected['exact'] and isinstance(output['text'], str) and output['text'],
            'Incorrect exactness metadata or missing display text')
    if expected['kind'] == 'eigenvalues':
        actual = output['value']['list']['_0']
        require(expected['maximumULPs'] == 0 and len(actual) == len(expected['values']),
                'The retained diagonal spectrum has the wrong multiplicity or tolerance')
        for item, target in zip(actual, expected['values']):
            rational, numbers, exact = cell(item)
            require(not exact and rational == (Q(target[0]), Q(target[1]))
                    and numbers == (float(Q(target[0])), float(Q(target[1]))),
                    'The original diagonal eigenvalue differs from its exact characteristic factor')
        return
    if expected['kind'] == 'scalar':
        value, _, exact = cell(output['value'])
        require(exact and value == (Q(expected['value']), Q(0)), 'User function override changed')
        return
    if case['request']['operation'] == 'matrix':
        require(output['arithmetic'] == ('exact-rational' if expected['exact'] else 'binary64-real-or-complex'),
                'Matrix arithmetic provenance changed')
    actual = output['value']['matrix']['_0']['values']
    target = reference_inverse(case)
    require(len(actual) == len(target) and all(len(row) == len(target) for row in actual),
            'Inverse dimensions differ')
    for i, row in enumerate(actual):
        for j, value in enumerate(row):
            exact_value, numbers, is_exact = cell(value)
            if expected['exact']:
                require(is_exact and exact_value == target[i][j], 'Retained exact real inverse changed')
                continue
            require(not is_exact, 'Rounded complex inverse must not claim exact rational output')
            for k, name in enumerate(('real', 'imaginary')):
                reference = target[i][j][k]
                rounded = float(reference)
                require(math.isfinite(rounded) and (rounded != 0 or reference == 0),
                        'This successful fixture has a nonrepresentable required component')
                observed = numbers[k]
                require(observed == rounded, f'({i},{j}).{name}: {observed!r} != independent 0-ULP {rounded!r}')
                require((observed == 0) == (reference == 0), 'A nonzero inverse component was lost')
                sign = expected.get('zeroSigns', {}).get(f'{i},{j},{name}')
                if sign is not None:
                    require(reference == 0 and math.copysign(1.0, observed) == sign, 'IEEE zero orientation changed')


def verify(case, output, error):
    try:
        check(case, output, error)
        return []
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as failure:
        return [str(failure)]


def decode_preserving_zero(record, name):
    replies, issues = decoded_lines(record, name)
    if issues:
        return replies, issues
    # Swift JSON may spell the valid number -0. Preserve that sign rather
    # than replacing it with Python's unsigned integer zero in the verifier.
    integer = lambda token: -0.0 if token == '-0' else int(token)
    return [json.loads(line, parse_int=integer) for line in record['stdout'].splitlines() if line.strip()], issues


def preflight(cases):
    require(len(cases) == CASE_COUNT and len({c['id'] for c in cases}) == CASE_COUNT,
            'The 32 fixed cases are missing or duplicated')
    for case in cases:
        require(case['requirements'] == ['MAT-008'] and case['reference'], 'Missing mathematical scope/reference')
        require(case['request']['operation'] in ('evaluate', 'matrix'), 'Unexpected product operation')
        if case['expected']['kind'] == 'inverse':
            require(case['expected']['maximumULPs'] == 0, 'Fixed zero-ULP comparison changed')
            reference_inverse(case)
    return {'caseCount': len(cases), 'reference': 'exact Gaussian-rational Laplace adjugates and two-sided identities'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-inverse/ReferenceResults.json')
    parser.add_argument('--check-reference', action='store_true')
    args = parser.parse_args()
    cases = json.loads(FIXTURE.read_text())['cases']
    if args.check_reference:
        print(json.dumps(preflight(cases)))
        return 0
    binary = args.binary_dir.resolve()
    receipt = dict(schemaVersion=1, startedAt=datetime.now(timezone.utc).isoformat(),
                   sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                   worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                   system=platform.system(), architecture=platform.machine(), caseCount=len(cases),
                   binaryDirectory=str(binary), scriptSHA256=digest(Path(__file__)), fixtureSHA256=digest(FIXTURE),
                   results=[], transcripts={}, verificationIssues=[], nativeExecuted=False,
                   scope='Fixed complex inverse references; native UI and complete matrix acceptance remain pending.')
    issues = receipt['verificationIssues']
    try:
        receipt['referencePreflight'] = preflight(cases)
        receipt['binarySHA256'] = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
        receipt['adjacentResourceSHA256'] = adjacent_resources(binary)
        version_call = run([binary / 'axiom', '--version'])
        receipt['transcripts']['version'] = version_call
        versions, failures = decoded_lines(version_call, 'version')
        issues += failures
        require(len(versions) == 1, 'Missing actual helper version')
        receipt['version'] = versions[0]
        require(versions[0]['version'] == version()['semver'] and versions[0]['build'] == str(version()['build']),
                'The actual helper version differs from this source')
        cli_call = run([binary / 'axiom', 'serve'], ''.join(json.dumps(c['request']) + '\n' for c in cases))
        receipt['transcripts']['CLI'] = cli_call
        cli, failures = decode_preserving_zero(cli_call, 'CLI')
        issues += failures
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
            'protocolVersion': PROTOCOL, 'capabilities': {},
            'clientInfo': {'name': 'axiom-complex-matrix-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': c['id'], 'method': 'tools/call',
                      'params': {'name': c['request']['operation'], 'arguments': c['request']['arguments']}}
                     for c in cases]
        mcp_call = run([binary / 'axiom-mcp'], ''.join(json.dumps(message) + '\n' for message in messages))
        receipt['transcripts']['MCP'] = mcp_call
        mcp, failures = decode_preserving_zero(mcp_call, 'MCP')
        issues += failures
        by_id = {reply['id']: reply for reply in mcp}
        require(len(cli) == len(cases) and len(mcp) == len(cases) + 1 == len(by_id),
                'Missing or duplicate protocol replies')
        require(by_id['initialize']['result']['protocolVersion'] == PROTOCOL and
                by_id['initialize']['result']['serverInfo']['version'] == versions[0]['version'],
                'MCP protocol or version mismatch')
        for case, reply in zip(cases, cli):
            tool_reply = by_id[case['id']]
            left, left_error, a = unpack_cli(reply)
            right, right_error, b = unpack_tool(tool_reply, False)
            a += verify(case, left, left_error)
            b += verify(case, right, right_error)
            if left != right or left_error != right_error:
                b.append('MCP and CLI results differ')
            item = {**case, 'CLI': {'passed': not a, 'issues': a, 'reply': reply},
                    'MCP': {'passed': not b, 'issues': b, 'reply': tool_reply}}
            if case['expected']['kind'] == 'inverse':
                item['independentInverse'] = [[[str(real), str(imaginary)] for real, imaginary in row]
                                              for row in reference_inverse(case)]
            receipt['results'].append(item)
        require(receipt['binarySHA256'] == {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
                and receipt['adjacentResourceSHA256'] == adjacent_resources(binary), 'Helper bytes/resources changed')
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError, OSError) as failure:
        issues.append(str(failure))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if (receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint'] or
            receipt['fixtureSHA256'] != digest(FIXTURE) or receipt['scriptSHA256'] != digest(Path(__file__))):
        issues.append('Source, fixed fixture or checker changed during verification')
    for protocol in ('CLI', 'MCP'):
        receipt[protocol.lower() + 'Passed'] = sum(row[protocol]['passed'] for row in receipt['results'])
    receipt['passed'] = not issues and receipt['cliPassed'] == receipt['mcpPassed'] == CASE_COUNT
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
