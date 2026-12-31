#!/usr/bin/env python3
"""Independent fixed nonreal rank and vector-space references through CLI and MCP."""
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
from test_complex_matrix_inverse_reference import neg, product, cell, decode_preserving_zero
from test_complex_matrix_rref_reference import ZERO, ONE, source_matrix, reference_rref, block_norm, rounded_residual
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ComplexMatrixSpaces.json'
CASE_COUNT = 48


def require(condition, message):
    if not condition:
        raise ValueError(message)


def transpose(matrix):
    return [list(column) for column in zip(*matrix)]


def reduced(matrix):
    return reference_rref(dict(sourceValues=[[[str(x), str(y)] for x, y in row] for row in matrix],
                               sourceArithmetic='exact-rational-components'))


def independent_space(case):
    original = source_matrix(case)
    operation = case['spaceOperation']
    matrix = transpose(original) if operation == 'leftnullspace' else original
    rref, pivots = reduced(matrix)
    rank = len(pivots)
    if operation == 'rank':
        return rank, [], pivots
    if operation == 'columnspace':
        basis = [[[row[column]] for row in original] for column in pivots]
        require(product([[row[column] for column in pivots] for row in original], rref[:rank]) == original,
                'Original-column membership certificate failed')
    elif operation == 'rowspace':
        basis = [[row] for row in rref[:rank]]
    else:
        free = [column for column in range(len(matrix[0])) if column not in pivots]
        basis = []
        for column in free:
            vector = [ZERO for _ in matrix[0]]
            vector[column] = ONE
            for row, pivot in enumerate(pivots):
                vector[pivot] = neg(rref[row][column])
            column_matrix = [[value] for value in vector]
            require(product(matrix, column_matrix) == [[ZERO] for _ in matrix],
                    'The independent kernel vector does not satisfy its original equation')
            basis.append(column_matrix)
        require(len(basis) + rank == len(matrix[0]), 'Independent rank-nullity failed')
        # Distinct free coordinates form an identity submatrix, proving basis independence.
        for index, vector in enumerate(basis):
            require(all(vector[column][0] == (ONE if position == index else ZERO)
                        for position, column in enumerate(free)), 'Independent free coordinates are not canonical')
    return rank, basis, pivots


def kernel_residuals(case, basis):
    original = source_matrix(case)
    if case['spaceOperation'] == 'leftnullspace':
        original = transpose(original)
    tolerance = Q.from_float(float(case['request']['arguments'].get('tolerance', 1e-12)))
    checks = []
    for vector in basis:
        rounded = [[(Q.from_float(float(x)), Q.from_float(float(y))) for x, y in row] for row in vector]
        residual = block_norm(product(original, rounded))
        limit = tolerance * max(Q(1), block_norm(original) * block_norm(rounded))
        checks.append((residual, limit))
    return checks


def residuals(case, basis):
    if case['spaceOperation'] == 'rowspace':
        return [rounded_residual(case)]
    if case['spaceOperation'] in ('nullspace', 'leftnullspace'):
        return kernel_residuals(case, basis)
    return []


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
            'Incorrect input-provenance metadata or missing display text')
    if case['request']['operation'] == 'matrix':
        require(output['arithmetic'] == ('exact-rational' if expected['exact'] else 'binary64-real-or-complex'),
                'Structured matrix arithmetic provenance changed')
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
        require(exact and value == (Q(expected['value']), Q(0)), 'User override or lazy branch changed')
        return
    rank, basis, pivots = independent_space(case)
    if expected['kind'] == 'rank':
        value, _, exact = cell(output['value'])
        require(exact and value == (Q(rank), Q(0)), 'Rank differs from the original exact input rank')
        return
    actual = output['value']['list']['_0']
    require(len(actual) == len(basis), 'The number of basis vectors violates the required rank/nullity')
    operation = case['spaceOperation']
    decoded = []
    for index, (item, target) in enumerate(zip(actual, basis)):
        values = item['matrix']['_0']['values']
        require(len(values) == len(target) and all(len(row) == len(target[0]) for row in values),
                'A basis vector has the wrong row/column shape')
        decoded.append(values)
        for row in range(len(target)):
            for column in range(len(target[0])):
                raw = values[row][column]
                exact_value, numbers, exact = cell(raw)
                wanted = target[row][column]
                if operation == 'columnspace':
                    source_kind = case['sourceKinds'][row][pivots[index]]
                    require(list(raw) == [source_kind], 'Original pivot-column cell type changed')
                    require(exact_value == wanted, 'An original pivot-column value or exact fraction was projected')
                    require(exact is (source_kind == 'exact'), 'Original column exactness changed')
                else:
                    require(not exact, 'A rounded complex basis entry claimed exact rational arithmetic')
                    for part, name in enumerate(('real', 'imaginary')):
                        reference = wanted[part]
                        rounded = float(reference)
                        require(math.isfinite(rounded) and (rounded != 0 or reference == 0),
                                'Successful fixture needs an unrepresentable basis component')
                        require(numbers[part] == rounded,
                                f'Basis {index} ({row},{column}).{name} differs from independent 0-ULP projection')
                        require((numbers[part] == 0) == (reference == 0),
                                'A required nonzero basis component was lost')
    for orientation in expected.get('negativeZeroComponents', []):
        value = decoded[orientation['basis']][orientation['row']][orientation['column']]
        _, numbers, _ = cell(value)
        number = numbers[0 if orientation['component'] == 'real' else 1]
        require(number == 0 and math.copysign(1.0, number) < 0, 'An original column zero orientation was lost')
    require(all(error <= limit for error, limit in residuals(case, basis)),
            'A returned basis exceeds its frozen original-equation residual contract')


def verify(case, output, error):
    try:
        check(case, output, error)
        return []
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as failure:
        return [str(failure)]


def preflight(cases):
    require(len(cases) == CASE_COUNT and len({case['id'] for case in cases}) == CASE_COUNT,
            'The 48 fixed cases are missing or duplicated')
    for case in cases:
        require(case['requirements'] == ['MAT-017'] and case['reference'], 'Missing scope or independent reference')
        expected = case['expected']
        if 'sourceValues' in case:
            matrix = source_matrix(case)
            require(len(case['sourceKinds']) == len(matrix) and
                    all(len(kinds) == len(row) for kinds, row in zip(case['sourceKinds'], matrix)),
                    'Source cell kinds do not match the original matrix')
            _, basis, _ = independent_space(case)
            if expected['kind'] in ('rank', 'basis'):
                require(expected['maximumULPs'] == 0, 'Fixed zero-ULP comparison changed')
                if case['spaceOperation'] != 'columnspace':
                    for vector in basis:
                        for row in vector:
                            for value in row:
                                for q in value:
                                    rounded = float(q)
                                    require(math.isfinite(rounded) and (rounded != 0 or q == 0),
                                            'Successful fixture has an unrepresentable component')
                require(all(error <= limit for error, limit in residuals(case, basis)),
                        'Successful fixture exceeds its own rounded residual contract')
            elif case.get('referenceProof') == 'strict-residual':
                require(any(error > limit for error, limit in residuals(case, basis))
                        and expected['code'] == 'non_convergence',
                        'Strict tolerance does not actually violate the independent residual bound')
            elif case.get('referenceProof') == 'range':
                outside = False
                for vector in basis:
                    for row in vector:
                        for value in row:
                            for q in value:
                                try:
                                    projected = float(q)
                                    outside |= not math.isfinite(projected) or (projected == 0 and q != 0)
                                except OverflowError:
                                    outside = True
                require(outside and expected['code'] == 'unsupported_operation',
                        'The declared range failure is actually representable')
        if case.get('referenceProof') == 'dense-work':
            require(8 * 86**3 > 5_000_000 and expected['code'] == 'resource_limit',
                    'The original dense work limit is not exceeded')
    first = {case['spaceOperation']: independent_space(case) for case in cases[:5]}
    require(first['rank'][0] == 1 and first['nullspace'][1] ==
            [[[(Q(0), Q(1))], [ONE], [ZERO]], [[ZERO], [ZERO], [ONE]]],
            'The original right-kernel closed form changed')
    require(first['leftnullspace'][1] == [[[(Q(0), Q(-1))], [ONE]]],
            'The left kernel must use the original transpose, without conjugation')
    require(first['rowspace'][1] == [[[ONE, (Q(0), Q(-1)), ZERO]]] and
            first['columnspace'][1] == [[[(Q(0), Q(1))], [(Q(-1), Q(0))]]],
            'The original row/column basis closed forms changed')
    return dict(caseCount=len(cases), reference='Independent Fraction rank-nullity, canonical free coordinates, original-column identities and per-vector rounded residuals')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-spaces/ReferenceResults.json')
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
                   scope='Fixed nonreal rank/vector-space references; native UI and complete matrix acceptance remain pending.')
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
            'clientInfo': {'name': 'axiom-complex-spaces-reference', 'version': '1'}}},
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
            if 'sourceValues' in case:
                rank, basis, pivots = independent_space(case)
                item['independentRank'] = rank
                item['independentBasis'] = [[[[str(real), str(imaginary)] for real, imaginary in row]
                                             for row in vector] for vector in basis]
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
