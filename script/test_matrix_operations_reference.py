#!/usr/bin/env python3
"""Exercise fixed typed and numerical matrix references through real CLI and MCP."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction as Q
from itertools import combinations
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

FIXTURE = ROOT / 'Docs/ValidationCases/MatrixOperations.json'
REQUIRED = {f'MAT-{n:03}' for n in [*range(1, 15), 17]}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def determinant(rows):
    """Small independent Laplace expansion. No row reduction is used."""
    if not rows:
        return Q(1)
    return sum((-1)**i * x * determinant([row[:i] + row[i+1:] for row in rows[1:]])
               for i, x in enumerate(rows[0]))


def rank(rows):
    """Largest nonzero minor, bounded by the small fixed reference inputs."""
    if not rows:
        return 0
    width = len(rows[0])
    require(len(rows) <= 8 and width <= 6 and all(len(row) == width for row in rows), 'Invalid reference dimensions')
    for size in range(min(len(rows), width), 0, -1):
        for chosen in combinations(rows, size):
            for columns in combinations(range(width), size):
                if determinant([[Q(row[j]) for j in columns] for row in chosen]):
                    return size
    return 0


def check_basis(reference, vectors):
    values, space = reference['source'], reference['space']
    r = rank(values)
    require(r == reference['rank'], 'Reference rank disagrees with independent minors')
    columns = [list(column) for column in zip(*values)]
    source = columns if space in ('columnspace', 'leftnullspace') else values
    kernel = space in ('nullspace', 'leftnullspace')
    expected = len(source[0]) - r if kernel else r
    require(len(vectors) == expected and all(len(v) == len(source[0]) for v in vectors),
            'Basis cardinality or vector dimension differs')
    require(rank(vectors) == expected, 'Returned vectors are linearly dependent')
    if kernel:
        for row in source:
            for vector in vectors:
                require(sum(Q(x) * Q(y) for x, y in zip(row, vector)) == 0, 'Kernel vector has a nonzero exact residual')
    else:
        require(rank(source + vectors) == r, 'Returned basis exceeds the original vector space')


def number(value):
    require(type(value) in (int, float) and math.isfinite(value), 'Expected a finite binary64 scalar')
    return float(value)


def numeric(actual, expected, ulps):
    if isinstance(expected, list):
        require(isinstance(actual, list) and len(actual) == len(expected), 'Numeric result dimensions differ')
        for left, right in zip(actual, expected):
            numeric(left, right, ulps)
        return
    a, b = number(actual), number(expected)
    require((a == 0) == (b == 0), 'An exact zero or a representable nonzero component changed')
    require(abs(Q(a) - Q(b)) <= ulps * Q(math.ulp(b)), f'{a!r} differs from {b!r} by more than {ulps} ULP')


def cell(value):
    require(isinstance(value, dict) and len(value) == 1, 'Missing typed numeric scalar')
    if 'real' in value:
        return {'real': number(value['real']['_0'])}
    raw = value['exact']['_0']
    fraction = Q(int(raw['numerator']), int(raw['denominator']))
    require(raw == {'numerator': str(fraction.numerator), 'denominator': str(fraction.denominator)},
            'An exact rational was not encoded in canonical form')
    return str(fraction)


def matrix(value):
    return [[cell(x) for x in row] for row in value['matrix']['_0']['values']]


def system(output, expected):
    require(output['exact'] is True and output['arithmetic'] == 'exact-rational', 'Missing exact solve semantics')
    values, rhs = expected['coefficients'], expected['rhs']
    r = rank(values)
    augmented = [row + [b] for row, b in zip(values, rhs)]
    status = 'none' if rank(augmented) > r else 'unique' if r == len(values[0]) else 'infinite'
    require(output['status'] == expected['status'] == status and output['rank'] == r, 'Rank or solution kind differs')
    require(output['pivotColumns'] == expected['pivotColumns'] and output['freeColumns'] == expected['freeColumns'],
            'Zero-based pivot/free column offsets differ')
    reduced = matrix(output['rref'])
    require(len(reduced) == len(augmented) and rank(augmented + reduced) == rank(augmented),
            'The reduced augmented matrix changed the row space')
    if status == 'none':
        require('particularSolution' not in output and 'nullspaceBasis' not in output,
                'Inconsistent system must not return solution vectors')
        return
    solution = list(map(cell, output['particularSolution']['list']['_0']))
    basis = [list(map(cell, row)) for row in output['nullspaceBasis']]
    require(solution == expected['particular'], 'Exact particular solution differs')
    for row, target in zip(values, rhs):
        require(sum(Q(x) * Q(y) for x, y in zip(row, solution)) == target, 'Original exact equation is not satisfied')
    require(basis == [list(map(str, row)) for row in expected['nullspace']], 'Canonical homogeneous basis differs')
    check_basis({'source': values, 'rank': r, 'space': 'nullspace'}, basis)


def check(case, output, error):
    expected = case['expected']
    kind = expected['kind']
    if kind == 'error':
        require(isinstance(error, dict) and error.get('code') == expected['code'], 'Expected error ' + expected['code'])
        require(isinstance(error.get('message'), str) and error['message'] and
                expected.get('messageContains', '').lower() in error['message'].lower(), 'Missing diagnostic distinction')
        return
    require(error is None, 'Unexpected operation error: ' + str(error))
    if kind == 'system':
        system(output, expected)
        return
    if kind in ('numeric', 'numericalMatrix', 'numericalReduction', 'numericalSolution'):
        actual = output
        if kind == 'numericalMatrix':
            actual = output['values']
        if kind == 'numericalReduction':
            actual = output['matrix']['values']
            require(output['pivotColumns'] == expected['pivotColumns'], 'Numerical pivot columns differ')
            require(output['tolerance'] == case['request']['arguments'].get('tolerance', 1e-12), 'Tolerance changed')
        if kind == 'numericalSolution':
            require(output['kind'] == 'unique' and output['rank'] == len(expected['value']), 'Numerical solution kind differs')
            require(number(output['maximumResidual']) <= 2e-15, 'Numerical solution reports a large residual')
            actual = output['particular']
            args = case['request']['arguments']
            for row, target in zip(args['values'], args['rhs']):
                residual = sum(Q(x) * Q(y) for x, y in zip(row, actual)) - Q(target)
                require(abs(residual) <= Q(2e-15), 'Independent exact-bit numerical residual is too large')
        numeric(actual, expected['value'], expected['maximumULPs'])
        if 'basis' in expected:
            check_basis(expected['basis'], actual)
        return
    require(output['exact'] is expected['exact'] and isinstance(output['text'], str) and output['text'],
            'Exactness flag or display text differs')
    if case['request']['operation'] == 'matrix':
        label = 'exact-rational' if expected['exact'] else 'binary64-real-or-complex'
        require(output['arithmetic'] == label, 'Matrix arithmetic provenance differs')
    value = output['value']
    if kind == 'matrix':
        actual = matrix(value)
    elif kind == 'scalar':
        actual = cell(value)
    elif kind == 'point':
        actual = list(map(cell, value['point']['_0']['coordinates']))
    elif kind == 'listOfMatrices':
        actual = list(map(matrix, value['list']['_0']))
    else:
        raise ValueError('Unknown matrix expectation kind')
    require(actual == expected['value'], f'Actual typed values or shape differ: {actual}')
    if 'basis' in expected:
        check_basis(expected['basis'], [[x for row in vector for x in row] for vector in actual])
    if 'productIdentity' in expected:
        for i, row in enumerate(expected['productIdentity']):
            for j, col in enumerate(zip(*actual)):
                require(sum(Q(a) * Q(b) for a, b in zip(row, col)) == int(i == j), 'Inverse product is not identity')


def verify(case, output, error):
    try:
        check(case, output, error)
        return []
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError) as failure:
        return [str(failure)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/matrix-operations/ReferenceResults.json')
    parser.add_argument('--baseline', action='store_true', help='Record older helpers without substituting their source identity')
    args = parser.parse_args()
    binary = args.binary_dir.resolve()
    fixture = json.loads(FIXTURE.read_text())
    cases = fixture['cases']
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'system': platform.system(), 'architecture': platform.machine(), 'baselineOnly': args.baseline,
               'binaryDirectory': str(binary), 'scriptSHA256': digest(Path(__file__)), 'fixtureSHA256': digest(FIXTURE),
               'caseCount': len(cases), 'results': [], 'transcripts': {}, 'verificationIssues': [],
               'scope': 'Real CLI/MCP fixed matrices, basis identities and boundary cases. Source fingerprint is the checker checkout. Native UI and complete matrix coverage are not inferred.'}
    issues = receipt['verificationIssues']
    try:
        require(fixture['schemaVersion'] == 1 and len({c['id'] for c in cases}) == len(cases), 'Duplicate or invalid fixture')
        require(all(c['requirements'] and c['reference'] and c['request']['operation'] in ('evaluate', 'matrix')
                    for c in cases), 'Every case requires a mathematical reference and requirement IDs')
        require({key for c in cases for key in c['requirements']} == REQUIRED, 'Original matrix requirement mapping changed')
        receipt['binarySHA256'] = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
        receipt['adjacentResourceSHA256'] = adjacent_resources(binary)
        if args.baseline and (binary / 'source.txt').is_file():
            receipt['snapshotSourceMetadata'] = (binary / 'source.txt').read_text().splitlines()
        version_call = run([binary / 'axiom', '--version'])
        receipt['transcripts']['version'] = version_call
        versions, failures = decoded_lines(version_call, 'version')
        issues += failures
        require(len(versions) == 1, 'Missing actual version')
        receipt['version'] = versions[0]
        if not args.baseline:
            require(versions[0]['version'] == version()['semver'] and versions[0]['build'] == str(version()['build']),
                    'Actual helper version differs from this source')
        cr = run([binary / 'axiom', 'serve'], ''.join(json.dumps(c['request']) + '\n' for c in cases))
        receipt['transcripts']['CLI'] = cr
        cli, failures = decoded_lines(cr, 'CLI')
        issues += failures
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
            'protocolVersion': PROTOCOL, 'capabilities': {}, 'clientInfo': {'name': 'axiom-matrix-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': c['id'], 'method': 'tools/call',
                      'params': {'name': c['request']['operation'], 'arguments': c['request']['arguments']}} for c in cases]
        mr = run([binary / 'axiom-mcp'], ''.join(json.dumps(message) + '\n' for message in messages))
        receipt['transcripts']['MCP'] = mr
        mcp, failures = decoded_lines(mr, 'MCP')
        issues += failures
        by_id = {reply['id']: reply for reply in mcp}
        require(len(cli) == len(cases) and len(mcp) == len(cases) + 1 == len(by_id), 'Missing or duplicate replies')
        require(by_id['initialize']['result']['protocolVersion'] == PROTOCOL and
                by_id['initialize']['result']['serverInfo']['version'] == versions[0]['version'], 'MCP protocol or version mismatch')
        for case, reply in zip(cases, cli):
            tool_reply = by_id[case['id']]
            a, e, left = unpack_cli(reply)
            # JSON-RPC wraps scalar and array results only. Formula and typed
            # matrix operations return objects even for scalar values.
            params = case['request']['arguments']
            wrapped = 'values' in params and params.get('op') in (
                'trace', 'det', 'determinant', 'rank', 'rowspace', 'columnspace', 'nullspace', 'leftnullspace')
            b, f, right = unpack_tool(tool_reply, wrapped)
            left += verify(case, a, e)
            right += verify(case, b, f)
            if a != b or e != f:
                right.append('MCP and CLI results differ')
            receipt['results'].append({**case, 'CLI': {'passed': not left, 'issues': left, 'reply': reply},
                                      'MCP': {'passed': not right, 'issues': right, 'reply': tool_reply}})
        require(receipt['binarySHA256'] == {n: digest(binary / n) for n in ('axiom', 'axiom-mcp')} and
                receipt['adjacentResourceSHA256'] == adjacent_resources(binary), 'Helper bytes or resources changed')
    except (KeyError, TypeError, ValueError, IndexError, ArithmeticError, OSError) as failure:
        issues.append(str(failure))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if (receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint'] or
            receipt['fixtureSHA256'] != digest(FIXTURE) or receipt['scriptSHA256'] != digest(Path(__file__))):
        issues.append('Source, references or checker changed during verification')
    for protocol in ('CLI', 'MCP'):
        receipt[protocol.lower() + 'Passed'] = sum(c[protocol]['passed'] for c in receipt['results'])
    receipt['requirementResults'] = {}
    for key in sorted(REQUIRED):
        subset = [c for c in receipt['results'] if key in c['requirements']]
        receipt['requirementResults'][key] = {'caseIDs': [c['id'] for c in subset],
            'cliPassed': sum(c['CLI']['passed'] for c in subset), 'mcpPassed': sum(c['MCP']['passed'] for c in subset)}
    receipt['passed'] = not issues and receipt['cliPassed'] == receipt['mcpPassed'] == len(cases)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
