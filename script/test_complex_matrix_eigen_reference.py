#!/usr/bin/env python3
"""Fixed independent nonreal eigenvalue and right-eigenvector references."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
from fractions import Fraction as Q
from itertools import permutations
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
from test_complex_matrix_inverse_reference import cell, decode_preserving_zero, product
from test_complex_matrix_rref_reference import ZERO, ONE, reference_rref, block_norm
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ComplexMatrixEigen.json'
CASE_COUNT = 56


def require(condition, message):
    if not condition:
        raise ValueError(message)


# Independent reference-only arithmetic in Q(sqrt(d), i). These four rational
# coordinates verify fixed characteristic-polynomial identities; they are not
# a product root solver and no reference expression is sent back to Axiom.
def field(value):
    return (Q(value), Q(0), Q(0), Q(0))


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def neg(a):
    return tuple(-x for x in a)


def mul(a, b, d):
    ar, br, ai, bi = a
    cr, dr, ci, di = b
    return (ar*cr + br*dr*d - ai*ci - bi*di*d,
            ar*dr + br*cr - ai*di - bi*ci,
            ar*ci + br*di*d + ai*cr + bi*dr*d,
            ar*di + br*ci + ai*dr + bi*cr)


def polynomial_product(a, b, d):
    result = [field(0) for _ in range(len(a) + len(b) - 1)]
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            result[i+j] = add(result[i+j], mul(x, y, d))
    return result


def source(case):
    return [[(Q(r), Q(i)) for r, i in row] for row in case['sourceValues']]


def reference_roots(case):
    roots = [tuple(Q(x) for x in item['real'] + item['imaginary']) for item in case['roots']]
    if case.get('order') == 'diagonal':
        return roots
    with localcontext() as context:
        context.prec = 900
        return sorted(roots, key=lambda root: decimal_parts(root, Q(case['radicand'])))


def decimal_parts(root, d):
    def decimal(q):
        return Decimal(q.numerator) / Decimal(q.denominator)
    radical = decimal(d).sqrt() if d else Decimal(0)
    return (decimal(root[0]) + decimal(root[1])*radical,
            decimal(root[2]) + decimal(root[3])*radical)


def projected(root, d):
    with localcontext() as context:
        context.prec = 900
        decimals = decimal_parts(root, d)
        result = []
        for a, b, decimal in ((root[0], root[1], decimals[0]), (root[2], root[3], decimals[1])):
            try:
                result.append(float(a) if b == 0 else float(decimal))
            except OverflowError:
                result.append(math.copysign(math.inf, -1 if (a < 0 if b == 0 else decimal < 0) else 1))
        return tuple(result)


def characteristic_identity(case):
    matrix = source(case)
    n = len(matrix)
    d = Q(case['radicand'])
    expected = [field(0) for _ in range(n+1)]
    for order in permutations(range(n)):
        term = [field(1)]
        sign = -1 if sum(order[i] > order[j] for i in range(n) for j in range(i+1, n)) % 2 else 1
        for row, column in enumerate(order):
            real, imaginary = matrix[row][column]
            coefficients = [(-real, Q(0), -imaginary, Q(0))]
            if row == column:
                coefficients.append(field(1))
            term = polynomial_product(term, coefficients, d)
        for index, coefficient in enumerate(term):
            expected[index] = add(expected[index], coefficient if sign > 0 else neg(coefficient))
    actual = [field(1)]
    for root in reference_roots(case):
        actual = polynomial_product(actual, [neg(root), field(1)], d)
    require(actual == expected, 'The independent algebraic roots do not reconstruct det(xI-A)')
    require(len(case['roots']) == n and 0 < case['geometricDimension'] <= n,
            'Invalid independent spectrum dimensions')
    return matrix


def exact_rank(matrix):
    fixture = dict(sourceValues=[[[str(r), str(i)] for r, i in row] for row in matrix],
                   sourceArithmetic='exact-rational-components')
    return len(reference_rref(fixture)[1])


def vector_residual(matrix, eigenvalue, vector):
    actual = product(matrix, [[x] for x in vector])
    r, i = eigenvalue
    errors = []
    for (a, b), item in zip(vector, actual):
        x, y = item[0]
        errors.append(abs(x - (r*a - i*b)) + abs(y - (r*b + i*a)))
    norm_vector = max(abs(r) + abs(i) for r, i in vector)
    norm_matrix = block_norm(matrix)
    scale = (norm_matrix + abs(r) + abs(i)) * norm_vector
    return max(errors), scale


def check(case, output, error):
    expected = case['expected']
    if expected['kind'] == 'error':
        require(isinstance(error, dict) and error.get('code') == expected['code'],
                'Expected ' + expected['code'] + ', received ' + str(error))
        require(expected.get('messageContains', '').lower() in error.get('message', '').lower(),
                'Required range/tolerance distinction is missing')
        return
    require(error is None, 'Unexpected operation error: ' + str(error))
    require(output['exact'] is expected['exact'] and isinstance(output['text'], str) and output['text'],
            'Incorrect input-provenance metadata or missing display text')
    if expected['kind'] == 'scalar':
        value, _, exact = cell(output['value'])
        require(exact and value == (Q(expected['value']), Q(0)), 'Override or lazy control changed')
        return
    if case['request']['operation'] == 'matrix':
        require(output['arithmetic'] == 'binary64-real-or-complex', 'Incorrect structured arithmetic provenance')
    roots = reference_roots(case)
    targets = [projected(root, Q(case['radicand'])) for root in roots]
    actual = output['value']['list']['_0']
    n = len(roots)
    require(len(actual) == n, 'The complete algebraic multiplicity was not returned')
    if expected['kind'] == 'eigenvalues':
        for index, (item, target) in enumerate(zip(actual, targets)):
            _, numbers, exact = cell(item)
            require(not exact and numbers == target,
                    'Root ' + str(index) + ' differs from independent zero-ULP projection')
        for orientation in expected.get('negativeZero', []):
            _, numbers, _ = cell(actual[orientation['root']])
            value = numbers[0 if orientation['component'] == 'real' else 1]
            require(value == 0 and math.copysign(1.0, value) < 0, 'Original diagonal signed zero changed')
        return
    matrix = source(case)
    tolerance = Q.from_float(float(case['request']['arguments'].get('tolerance', 1e-12)))
    vectors = []
    for index, (item, eigenvalue) in enumerate(zip(actual, targets)):
        entries = item['matrix']['_0']['values']
        require(len(entries) == n and all(len(row) == 1 for row in entries), 'A right vector is not an n-by-1 column')
        column = []
        numbers = []
        for row in entries:
            value, real_imaginary, exact = cell(row[0])
            require(not exact and all(math.isfinite(x) for x in real_imaginary),
                    'A projected eigenvector claimed exactness or contains a nonfinite entry')
            column.append(value)
            numbers.extend(real_imaginary)
        require(abs(math.hypot(*numbers) - 1) <= expected['maximumNormError'],
                'The right eigenvector is not unit normalized')
        first = next((value for value in column if value != ZERO), None)
        require(first is not None and first[0] > 0 and first[1] == 0,
                'The first nonzero component does not have the canonical positive-real phase')
        rounded_root = tuple(Q.from_float(value) for value in eigenvalue)
        residual, scale = vector_residual(matrix, rounded_root, column)
        require(residual <= tolerance * scale,
                'The actual original-equation residual exceeds the unchanged requested tolerance')
        vectors.append(column)
    rows = [list(row) for row in zip(*vectors)]
    require(exact_rank(rows) == case['geometricDimension'],
            'The returned rounded vectors lost a required eigendirection or fabricated a full defective basis')
    if case['id'] == 'smallest-vector-component-eigenvectors':
        require(vectors[1][1][0] == Q(1, 2**1074), 'The smallest nonzero right-vector component was lost')
    if 'defective' in case['id']:
        require(case['geometricDimension'] < n, 'Defective spectrum control was removed')


def verify(case, output, error):
    try:
        check(case, output, error)
        return []
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as failure:
        return [str(failure)]


def preflight(cases):
    require(len(cases) == CASE_COUNT and len({case['id'] for case in cases}) == CASE_COUNT,
            'The 56 fixed cases are missing or duplicated')
    certificates = 0
    for case in cases:
        require(case['requirements'] in (['MAT-015'], ['MAT-016']) and case['reference'],
                'Missing exact original requirement or independent reference')
        if 'sourceValues' not in case:
            continue
        characteristic_identity(case)
        certificates += 1
        roots = reference_roots(case)
        numbers = [projected(root, Q(case['radicand'])) for root in roots]
        expected = case['expected']
        if expected['kind'] in ('eigenvalues', 'eigenvectors'):
            require(expected['maximumRootULPs'] == 0 and expected['maximumNormError'] == 2e-15,
                    'A frozen numerical comparison changed')
            for root, pair in zip(roots, numbers):
                for part in range(2):
                    require(math.isfinite(pair[part]), 'Successful root overflows binary64')
                    mathematically_zero = root[2*part] == 0 and root[2*part+1] == 0
                    require(pair[part] != 0 or mathematically_zero, 'Successful nonzero root underflows binary64')
        if case.get('referenceProof') == 'root-range':
            require(any(not math.isfinite(number) or (number == 0 and (root[2*k] != 0 or root[2*k+1] != 0))
                        for root, pair in zip(roots, numbers) for k, number in enumerate(pair)),
                    'The root range failure is not independently established')
        if case.get('referenceProof') == 'root-collision':
            require(len(set(roots)) > len(set(numbers)), 'The distinct-root collision is not real')
        if case.get('referenceProof') == 'root-tolerance':
            error = abs(Q.from_float(numbers[1][0]) - Q(1, 3))
            require(error > Q.from_float(1e-20), 'The frozen strict tolerance does not fail')
    return dict(caseCount=len(cases), characteristicCertificates=certificates,
                reference='Independent rational characteristic identities, algebraic multiplicities, original-bits paired residuals and rounded geometric rank')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-eigen/ReferenceResults.json')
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
                   scope='Fixed bounded nonreal eigenspectrum references; native UI and complete matrix acceptance remain pending.')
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
            'clientInfo': {'name': 'axiom-complex-eigen-reference', 'version': '1'}}},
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
                item['independentOrderedRoots'] = [[str(part) for part in root] for root in reference_roots(case)]
                item['independentGeometricDimension'] = case['geometricDimension']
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
