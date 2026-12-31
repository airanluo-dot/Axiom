#!/usr/bin/env python3
"""Fixed nonreal-complex RREF references through the actual CLI and MCP."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import sys

if hasattr(sys, 'set_int_max_str_digits'):
    sys.set_int_max_str_digits(0)

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_normal_tail_reference import unpack_tool
from test_complex_matrix_inverse_reference import add, neg, mul, divide, product, cell, decode_preserving_zero
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ComplexMatrixRREF.json'
CASE_COUNT = 31
ZERO = (Q(0), Q(0))
ONE = (Q(1), Q(0))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def source_matrix(case):
    rows = case['sourceValues']
    require(1 <= len(rows) <= 4 and 1 <= len(rows[0]) <= 4 and
            all(len(row) == len(rows[0]) for row in rows), 'Reference dimensions changed')
    scalar = (lambda x: Q.from_float(float(x))) if case['sourceArithmetic'] == 'binary64-components' else Q
    return [[(scalar(value[0]), scalar(value[1])) for value in row] for row in rows]


def reference_rref(case):
    """Development-only Fraction Gauss-Jordan, independent of FLINT's fraction-free path."""
    original = source_matrix(case)
    rows = [row[:] for row in original]
    m, n = len(rows), len(rows[0])
    pivot_columns = []
    for column in range(n):
        selected = next((i for i in range(len(pivot_columns), m) if rows[i][column] != ZERO), None)
        if selected is None:
            continue
        k = len(pivot_columns)
        rows[k], rows[selected] = rows[selected], rows[k]
        divisor = rows[k][column]
        rows[k] = [divide(value, divisor) for value in rows[k]]
        for i in range(m):
            if i != k and rows[i][column] != ZERO:
                factor = rows[i][column]
                rows[i] = [add(value, neg(mul(factor, pivot))) for value, pivot in zip(rows[i], rows[k])]
        pivot_columns.append(column)
        if len(pivot_columns) == m:
            break
    rank = len(pivot_columns)
    for i, column in enumerate(pivot_columns):
        require(rows[i][column] == ONE and all(value == ZERO for value in rows[i][:column]),
                'Independent canonical pivot normalization failed')
        require(all(rows[j][column] == (ONE if i == j else ZERO) for j in range(m)),
                'Independent pivot column is not canonical')
    require(all(value == ZERO for row in rows[rank:] for value in row), 'Independent trailing rows are nonzero')
    coefficients = [[row[column] for column in pivot_columns] for row in original]
    reconstructed = product(coefficients, rows[:rank]) if rank else [[ZERO for _ in range(n)] for _ in range(m)]
    require(reconstructed == original, 'Independent exact A[:,P] R = A identity failed')
    return rows, pivot_columns


def block_norm(rows):
    return max((sum(abs(real) + abs(imaginary) for real, imaginary in row) for row in rows), default=Q(0))


def rounded_residual(case):
    original = source_matrix(case)
    exact, pivots = reference_rref(case)
    rounded = [[(Q.from_float(float(x)), Q.from_float(float(y))) for x, y in row] for row in exact]
    coefficients = [[row[column] for column in pivots] for row in original]
    reconstructed = product(coefficients, rounded[:len(pivots)]) if pivots else [[ZERO for _ in row] for row in original]
    error = [[add(a, neg(b)) for a, b in zip(row, expected)] for row, expected in zip(reconstructed, original)]
    tolerance = Q.from_float(float(case['request']['arguments'].get('tolerance', 1e-12)))
    limit = tolerance * max(Q(1), block_norm(coefficients) * block_norm(rounded[:len(pivots)]))
    return block_norm(error), limit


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
        require(exact and value == (Q(expected['value']), Q(0)), 'User override or unselected branch changed')
        return
    if case['request']['operation'] == 'matrix':
        require(output['arithmetic'] == ('exact-rational' if expected['exact'] else 'binary64-real-or-complex'),
                'Matrix arithmetic provenance changed')
    actual = output['value']['matrix']['_0']['values']
    target, pivots = reference_rref(case)
    require(len(actual) == len(target) and all(len(row) == len(target[0]) for row in actual),
            'RREF dimensions differ')
    for i, row in enumerate(actual):
        for j, value in enumerate(row):
            rational, numbers, is_exact = cell(value)
            if expected['exact']:
                require(is_exact and rational == target[i][j], 'Retained exact real RREF changed')
                continue
            require(not is_exact, 'Rounded complex RREF must not claim exact rational output')
            for k, name in enumerate(('real', 'imaginary')):
                reference = target[i][j][k]
                rounded = float(reference)
                require(math.isfinite(rounded) and (rounded != 0 or reference == 0),
                        'Successful fixture requires an unrepresentable component')
                require(numbers[k] == rounded,
                        f'({i},{j}).{name}: {numbers[k]!r} != independent 0-ULP {rounded!r}')
                require((numbers[k] == 0) == (reference == 0), 'A required nonzero RREF component was lost')
    if not expected['exact']:
        residual, limit = rounded_residual(case)
        require(residual <= limit, 'The returned nearest-binary64 RREF exceeds the frozen residual contract')


def verify(case, output, error):
    try:
        check(case, output, error)
        return []
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as failure:
        return [str(failure)]


def preflight(cases):
    require(len(cases) == CASE_COUNT and len({case['id'] for case in cases}) == CASE_COUNT,
            'The 31 fixed cases are missing or duplicated')
    for case in cases:
        require(case['requirements'] == ['MAT-010'] and case['reference'], 'Missing scope or independent reference')
        require(case['request']['operation'] in ('evaluate', 'matrix'), 'Unexpected product operation')
        expected = case['expected']
        if expected['kind'] == 'rref':
            require(expected['maximumULPs'] == 0, 'Fixed zero-ULP comparison changed')
            reference_rref(case)
            if not expected['exact']:
                residual, limit = rounded_residual(case)
                require(residual <= limit, 'Successful fixture violates its own residual bound')
        proof = case.get('referenceProof')
        if proof == 'strict-residual':
            residual, limit = rounded_residual(case)
            require(residual > limit and expected['code'] == 'non_convergence',
                    'Strict tolerance control does not actually exceed its independent residual bound')
        elif proof == 'range':
            result, _ = reference_rref(case)
            outside = False
            for row in result:
                for value in row:
                    for q in value:
                        try:
                            projected = float(q)
                            outside |= not math.isfinite(projected) or (projected == 0 and q != 0)
                        except OverflowError:
                            outside = True
            require(outside and expected['code'] == 'unsupported_operation', 'Range control is representable')
        elif proof == 'dense-work':
            require(8 * 86 * 86 * 86 > 5_000_000 and expected['code'] == 'resource_limit',
                    'Dense work control does not exceed the published bound')
    first, pivots = reference_rref(cases[0])
    require(first == [[ONE, (Q(0), Q(-1)), ZERO], [ZERO, ZERO, ZERO]] and pivots == [0],
            'Original analytic rank-one counterexample changed')
    return {'caseCount': len(cases),
            'reference': 'Exact Fraction Gaussian elimination and canonical pivots, exact reconstruction and rounded residual identities'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-rref/ReferenceResults.json')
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
                   scope='Fixed complex RREF references; native UI and complete matrix acceptance remain pending.')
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
            'clientInfo': {'name': 'axiom-complex-rref-reference', 'version': '1'}}},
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
            if case['expected']['kind'] == 'rref':
                exact_rref, pivots = reference_rref(case)
                item['independentRREF'] = [[[str(real), str(imaginary)] for real, imaginary in row]
                                          for row in exact_rref]
                item['independentPivotColumns'] = pivots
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
