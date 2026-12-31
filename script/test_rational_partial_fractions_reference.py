#!/usr/bin/env python3
"""Check real rational integration helpers against independent component primitives."""
import argparse
import ast
from copy import deepcopy
from datetime import datetime, timezone
from decimal import Decimal, getcontext
from fractions import Fraction
from functools import lru_cache
import json
import math
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_exact_geometry_reference import decoded_lines, digest, run
from test_formula_context_reference import git_metadata, rational_text
from test_list_control_reference import adjacent_resources
from test_polynomial_factor_reference import invoke
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/RationalPartialFractionIntegration.json'
OUTPUT = ROOT / 'artifacts/rational-partial-fractions/ReferenceResults.json'


def decimal_rational(source):
    value = Fraction(source)
    return Decimal(value.numerator) / Decimal(value.denominator)


def atan_small(value):
    square, power, total = value * value, value, value
    threshold = Decimal(1).scaleb(-getcontext().prec - 2)
    for index in range(1, 10000):
        power *= -square
        term = power / (2 * index + 1)
        total += term
        if abs(term) <= threshold:
            return total
    raise ValueError('The independent atan series did not converge')


@lru_cache(maxsize=1)
def reference_pi():
    # Test-only Machin identity; no product answer is sent to the engine.
    return 16 * atan_small(Decimal(1) / 5) - 4 * atan_small(Decimal(1) / 239)


def decimal_atan(value):
    if value < 0:
        return -decimal_atan(-value)
    if value > 1:
        return reference_pi() / 2 - decimal_atan(1 / value)
    scale = 1
    while value > Decimal('0.1'):
        value = value / (1 + (1 + value * value).sqrt())
        scale *= 2
    return Decimal(scale) * atan_small(value)


def independent_dual(source, point):
    """Bounded test-only AST interpreter for fixed independent primitives."""
    def visit(node):
        if isinstance(node, ast.Constant) and type(node.value) is int:
            return Decimal(node.value), Decimal(0)
        if isinstance(node, ast.Name) and node.id == 'x':
            return point, Decimal(1)
        if isinstance(node, ast.UnaryOp):
            a, da = visit(node.operand)
            if isinstance(node.op, ast.USub):
                return -a, -da
            if isinstance(node.op, ast.UAdd):
                return a, da
        if isinstance(node, ast.BinOp):
            a, da = visit(node.left)
            b, db = visit(node.right)
            if isinstance(node.op, ast.Add):
                return a + b, da + db
            if isinstance(node.op, ast.Sub):
                return a - b, da - db
            if isinstance(node.op, ast.Mult):
                return a * b, da * b + a * db
            if isinstance(node.op, ast.Div):
                return a / b, (da * b - a * db) / (b * b)
            if isinstance(node.op, ast.Pow) and db == 0 and b == int(b) and abs(b) <= 64:
                exponent = int(b)
                if exponent == 0:
                    return Decimal(1), Decimal(0)
                if exponent == 1:
                    return a, da
                return a ** exponent, Decimal(exponent) * a ** (exponent - 1) * da
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and len(node.args) == 1 and not node.keywords:
            a, da = visit(node.args[0])
            if node.func.id == 'log':
                return a.ln(), da / a
            if node.func.id == 'atan':
                return decimal_atan(a), da / (1 + a * a)
            if node.func.id == 'abs':
                if a == 0 and da != 0:
                    raise ValueError('A fixed reference uses abs at a nondifferentiable point')
                return abs(a), da if a >= 0 else -da
        raise ValueError('Unsupported node in the fixed independent primitive')
    return visit(ast.parse(source, mode='eval').body)


def fixed_cases():
    document = json.loads(FIXTURE.read_text())
    cases, reference = document['cases'], document['reference']
    if len(cases) != 20 or reference['caseCount'] != 20 or len({case['id'] for case in cases}) != 20:
        raise ValueError('All original 20 integration cases must remain present')
    getcontext().prec = reference['decimalDigits']
    for case in cases:
        if 'expectedError' in case:
            continue
        points = list(case['points'])
        for lower, upper in case['components']:
            if Fraction(lower) >= Fraction(upper):
                raise ValueError('A reference component must be a nonempty increasing interval')
            if any(Fraction(lower) <= Fraction(pole) <= Fraction(upper) for pole in case['undefinedAt']):
                raise ValueError('A fixed primitive increment crosses an original singularity')
            points += [lower, upper]
        for source in set(points):
            point = decimal_rational(source)
            rational = independent_dual(case['oracleIntegrand'], point)[0]
            derivative = independent_dual(case['referencePrimitive'], point)[1]
            if abs(rational - derivative) > Decimal('1e-85'):
                raise ValueError('Independent fixed primitive identity failed: ' + case['id'] + ' at ' + source)
    return document


def request(case, operation, expression, *, point=None):
    arguments = deepcopy(case['context'])
    arguments['expression'] = expression if point is None else f'with(({expression}),{case["variable"]},({point}))'
    if operation in ('integrate', 'differentiate'):
        arguments['variable'] = case['variable']
    return {'operation': operation, 'arguments': arguments}


def real_decimal(output):
    value = output['value']
    if 'exact' in value:
        return decimal_rational(rational_text(value['exact']['_0']))
    if 'real' in value:
        number = value['real']['_0']
        if type(number) not in (int, float) or not math.isfinite(number):
            raise ValueError('The actual evaluator did not return a finite real value')
        return Decimal.from_float(float(number))
    raise ValueError('The actual evaluator did not return a real scalar')


def protocol_check(binary, protocol, document, transcripts):
    # Capture the wire bytes before parsing or validating their count.
    # A crash, partial line or malformed reply must survive a raised error.
    def batch(stage, jobs):
        def retain(record):
            transcripts[stage] = dict(record, requestIDs=[item['id'] for item in jobs])
        replies, _, issues = invoke(binary, protocol, jobs, observe=retain)
        return replies, issues

    cases, reference = document['cases'], document['reference']
    initial = [{'id': case['id'], 'request': request(case, 'integrate', case['source'])} for case in cases]
    replies, transport = batch('integrate', initial)
    records, derivatives = {}, []
    for case in cases:
        raw, output, error, issues = replies[case['id']]
        entry = {'request': request(case, 'integrate', case['source']), 'reply': raw,
                 'issues': list(issues), 'derivedReplies': [], 'observed': {}}
        records[case['id']] = entry
        if 'expectedError' in case:
            if not isinstance(error, dict) or error.get('code') != case['expectedError']:
                entry['issues'].append('The unsupported higher factor did not retain its explicit error')
            else:
                entry['observed']['error'] = error['code']
            continue
        if error is not None or not isinstance(output, dict) or not isinstance(output.get('expression'), str):
            entry['issues'].append('No actual symbolic primitive returned: ' + str(error))
            continue
        source = output['expression']
        entry['observed']['primitive'] = source
        if output.get('integrationConstant') != 'C':
            entry['issues'].append('The arbitrary integration constant contract changed')
        original_domain = output.get('ast', {})
        if original_domain.get('kind') != 'call' or original_domain.get('name') != 'onDomain':
            entry['issues'].append('The primitive lost its original-source domain wrapper')
        derivatives.append({'id': case['id'] + '/differentiate', 'caseID': case['id'],
                            'request': request(case, 'differentiate', source)})
    if derivatives:
        replies, issues = batch('differentiateReturnedPrimitive', derivatives)
        transport += issues
        for item in derivatives:
            raw, output, error, issues = replies[item['id']]
            entry = records[item['caseID']]
            issues = list(issues)
            if error is not None or not isinstance(output, dict) or not isinstance(output.get('expression'), str):
                issues.append('The returned primitive could not be differentiated by the actual API: ' + str(error))
            else:
                entry['observed']['derivative'] = output['expression']
            entry['derivedReplies'].append({'id': item['id'], 'request': item['request'], 'reply': raw, 'issues': issues})
            entry['issues'] += issues
    evaluations = []
    for case in cases:
        entry = records[case['id']]
        if 'primitive' not in entry['observed']:
            continue
        points = list(dict.fromkeys(case['points'] + [point for pair in case['components'] for point in pair]))
        for kind in ('primitive', 'derivative'):
            source = entry['observed'].get(kind)
            if source is None:
                continue
            for index, point in enumerate(points):
                evaluations.append({'id': f'{case["id"]}/{kind}/{index}', 'caseID': case['id'],
                    'kind': kind, 'point': point, 'excluded': False,
                    'request': request(case, 'evaluate', source, point=point)})
            for index, point in enumerate(case['undefinedAt']):
                evaluations.append({'id': f'{case["id"]}/{kind}/excluded/{index}', 'caseID': case['id'],
                    'kind': kind, 'point': point, 'excluded': True,
                    'request': request(case, 'evaluate', source, point=point)})
    if evaluations:
        replies, issues = batch('evaluateReturnedExpressions', evaluations)
        transport += issues
        by_id = {case['id']: case for case in cases}
        for item in evaluations:
            raw, output, error, issues = replies[item['id']]
            entry, case = records[item['caseID']], by_id[item['caseID']]
            issues = list(issues)
            observed = None
            try:
                if item['excluded']:
                    if not isinstance(error, dict) or error.get('code') != 'division_by_zero':
                        issues.append('An original source singularity did not retain division_by_zero')
                else:
                    if error is not None:
                        raise ValueError('Actual returned expression failed at an allowed input: ' + str(error))
                    observed = real_decimal(output)
                    entry['observed'].setdefault(item['kind'] + 'Values', {})[item['point']] = str(observed)
                    if item['kind'] == 'derivative':
                        expected = independent_dual(case['oracleIntegrand'], decimal_rational(item['point']))[0]
                        if abs(observed - expected) > Decimal(reference['derivativeAbsoluteTolerance']):
                            issues.append('Actual primitive derivative differs from the independent rational integrand')
            except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
                issues.append(str(failure))
            entry['derivedReplies'].append({'id': item['id'], 'request': item['request'], 'reply': raw,
                                           'observed': None if observed is None else str(observed), 'issues': issues})
            entry['issues'] += issues
    for case in cases:
        entry = records[case['id']]
        if 'expectedError' not in case and 'primitive' in entry['observed']:
            values = entry['observed'].get('primitiveValues', {})
            entry['componentIncrements'] = []
            for lower, upper in case['components']:
                if lower not in values or upper not in values:
                    entry['issues'].append('A required original-domain component endpoint was not evaluated')
                    continue
                expected = (independent_dual(case['referencePrimitive'], decimal_rational(upper))[0]
                            - independent_dual(case['referencePrimitive'], decimal_rational(lower))[0])
                actual = Decimal(values[upper]) - Decimal(values[lower])
                correct = abs(actual - expected) <= Decimal(reference['primitiveIncrementAbsoluteTolerance'])
                entry['componentIncrements'].append({'lower': lower, 'upper': upper,
                    'reference': str(expected), 'actual': str(actual), 'passed': correct})
                if not correct:
                    entry['issues'].append('Actual primitive increment differs from the independent component integral')
        entry['passed'] = not entry['issues']
    return records, transport, len(initial) + len(derivatives) + len(evaluations)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--check-reference', action='store_true')
    args = parser.parse_args()
    document = fixed_cases()
    if args.check_reference:
        print(json.dumps({'independentReferenceChecked': True, 'caseCount': len(document['cases']),
                          'decimalDigits': document['reference']['decimalDigits'], 'productExecuted': False}))
        return 0
    binary = args.binary_dir.resolve()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'system': platform.system(), 'architecture': platform.machine(),
        'fixtureSHA256': digest(FIXTURE), 'scriptSHA256': digest(Path(__file__)),
        'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
        'adjacentResourceSHA256': adjacent_resources(binary), 'caseCount': len(document['cases']),
        'scope': __doc__, 'nativeExecuted': False, 'fullFeatureAcceptance': False,
        'results': [], 'transcripts': {}, 'verificationIssues': [], 'requestCounts': {}}
    try:
        actual = run([binary / 'axiom', '--version'])
        receipt['transcripts']['version'] = actual
        versions, issues = decoded_lines(actual, 'version')
        receipt['verificationIssues'] += issues
        if len(versions) != 1 or versions[0]['version'] != version()['semver'] or versions[0]['build'] != str(version()['build']):
            raise ValueError('Actual helper version does not match this source')
        receipt['version'] = versions[0]
        actual = run([binary / 'axiom', 'capabilities'])
        receipt['transcripts']['capabilities'] = actual
        capabilities, issues = decoded_lines(actual, 'capabilities')
        receipt['verificationIssues'] += issues
        receipt['nativeMath'] = capabilities[0]['nativeMath']
        if receipt['nativeMath'].get('polynomialFactorLibrary') != 'FLINT' or receipt['nativeMath'].get('polynomialFactorVersion') != '3.6.0':
            raise ValueError('The actual helper does not report the locked mature rational polynomial backend')
        protocols = {}
        for protocol in ('CLI', 'MCP'):
            transcripts = receipt['transcripts'][protocol] = {}
            try:
                records, issues, count = protocol_check(binary, protocol, document, transcripts)
                protocols[protocol] = records
                receipt['verificationIssues'] += issues
                receipt['requestCounts'][protocol] = count
            except (ValueError, KeyError, IndexError, TypeError, ArithmeticError, OSError) as failure:
                stage = next(reversed(transcripts), 'before-first-batch')
                last = transcripts.get(stage, {})
                problem = f"{protocol} {stage} exited {last.get('exitCode')}: {failure}"
                receipt['verificationIssues'].append(problem)
                receipt['requestCounts'][protocol] = sum(len(x['requestIDs']) for x in transcripts.values())
                protocols[protocol] = {
                    case['id']: {'passed': False, 'status': 'unverified', 'issues': [problem], 'observed': {}}
                    for case in document['cases']
                }
        for case in document['cases']:
            a, b = protocols['CLI'][case['id']], protocols['MCP'][case['id']]
            if a.get('status') != 'unverified' and b.get('status') != 'unverified' and a['observed'] != b['observed']:
                b['issues'].append('CLI and MCP returned different mathematical observations')
                b['passed'] = False
            receipt['results'].append({'id': case['id'], 'reference': case, 'CLI': a, 'MCP': b})
    except (ValueError, KeyError, IndexError, TypeError, ArithmeticError, OSError) as failure:
        receipt['verificationIssues'].append(str(failure))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']:
        receipt['verificationIssues'].append('Source changed during verification')
    if digest(FIXTURE) != receipt['fixtureSHA256'] or digest(Path(__file__)) != receipt['scriptSHA256']:
        receipt['verificationIssues'].append('Frozen references or checker changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('A helper executable changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']:
        receipt['verificationIssues'].append('Adjacent executable resources changed during verification')
    receipt['cliPassed'] = sum(item['CLI']['passed'] for item in receipt['results'])
    receipt['mcpPassed'] = sum(item['MCP']['passed'] for item in receipt['results'])
    receipt['passed'] = (not receipt['verificationIssues'] and len(receipt['results']) == len(document['cases'])
                         and receipt['cliPassed'] == receipt['mcpPassed'] == len(document['cases']))
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in
        ('sourceCommit', 'caseCount', 'cliPassed', 'mcpPassed', 'requestCounts', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
