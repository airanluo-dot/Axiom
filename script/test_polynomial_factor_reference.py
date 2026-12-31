#!/usr/bin/env python3
"""Verify actual factor CLI/MCP structure, exact products, text round trips and domains."""
import argparse
from copy import deepcopy
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import subprocess

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_polynomial_factor_candidate import multiply, trim
from version import ROOT, version

FIXTURE = ROOT / 'Tests/Fixtures/polynomial-factor-reference.json'


def cases():
    result = deepcopy(json.loads(FIXTURE.read_text())['cases'])
    for item in result:
        terms = ['(' + str(Q(value)) + ')' + ('*x^' + str(index) if index else '')
                 for index, value in enumerate(item['coefficients']) if Q(value)]
        expression = '+'.join(terms) or '0'
        if item['id'] == 'original-x4-plus4': expression = 'x^4+4'
        if item['id'] == 'original-biquadratic': expression = 'x^4+5*x^2+4'
        item['request'] = {'operation': 'factor', 'arguments': {'expression': expression}}
        item['variable'] = 'x'
    greek = deepcopy(result[0]); greek.update(id='selected-unicode-variable', variable='theta')
    greek['request'] = {'operation': 'factor', 'arguments': {'expression': 'θ^4+4', 'variable': 'θ'}}
    result.append(greek)
    excluded = deepcopy(result[0]); excluded['id'] = 'original-zero-power-exclusion'
    excluded['request']['arguments']['expression'] = '(x^4+4)*(x-1)^0'
    excluded['domainSamples'] = [{'x': 1, 'error': 'domain_error'}, {'x': 2, 'value': 20}]
    result.append(excluded)
    nested = deepcopy(result[1]); nested['id'] = 'nested-denominator-exclusion'
    nested['request']['arguments']['expression'] = '((x^4+5*x^2+4)/2)/(1/x)'
    nested['coefficients'] = ['0'] + [str(Q(value) / 2) for value in nested['coefficients']]
    nested['content'] = '1/2'; nested['factors'].append({'coefficients': ['0', '1'], 'multiplicity': 1})
    nested['domainSamples'] = [{'x': 0, 'error': 'domain_error'}, {'x': 2, 'value': 40}]
    result.append(nested)
    return result


def coefficient(node):
    if node.get('kind') != 'number': raise ValueError('Expected an exact rational number in the AST')
    return Q(int(node['value']['numerator']), int(node['value']['denominator']))


def polynomial(node, variable):
    kind = node['kind']
    if kind == 'number': return [coefficient(node)]
    if kind == 'symbol':
        if node['name'] != variable: raise ValueError('The output changed the selected variable or retained a foreign symbol')
        return [Q(0), Q(1)]
    if kind == 'unary' and node['operation'] in ('+', '-'):
        return [value * (-1 if node['operation'] == '-' else 1) for value in polynomial(node['value'], variable)]
    if kind != 'binary': raise ValueError('Unexpected nonpolynomial AST node')
    a, b, operation = polynomial(node['left'], variable), polynomial(node['right'], variable), node['operation']
    if operation in ('+', '-'):
        a += [Q(0)] * max(0, len(b) - len(a)); b += [Q(0)] * max(0, len(a) - len(b))
        return trim([x + y * (1 if operation == '+' else -1) for x, y in zip(a, b)])
    if operation == '*': return trim(multiply(a, b))
    if operation == '/' and len(trim(b)) == 1 and b[0]: return trim([value / b[0] for value in a])
    if operation == '^' and len(trim(b)) == 1 and b[0].denominator == 1 and 0 <= b[0] <= 64:
        result = [Q(1)]
        for _ in range(int(b[0])): result = multiply(result, a)
        return trim(result)
    raise ValueError('Unsupported polynomial AST operation in the independent verifier')


def check(case, output, error):
    issues = []
    observed = {}
    try:
        if error is not None: raise ValueError('Unexpected operation error: ' + str(error))
        if not isinstance(output, dict) or not isinstance(output.get('expression'), str) or not output['expression']:
            raise ValueError('Missing factor expression text')
        ast = output['ast']
        if ast.get('kind') == 'piecewise':
            if ast.get('otherwise') is not None or len(ast.get('branches', [])) != 1:
                raise ValueError('Unexpected original-domain guard structure')
            ast = ast['branches'][0]['value']
        elif case.get('domainSamples'):
            raise ValueError('Original domain exclusions were not retained in the factor AST')
        content, factors = Q(1), {}

        def collect(node, exponent=1):
            nonlocal content
            if node.get('kind') == 'binary' and node['operation'] == '*':
                collect(node['left'], exponent); collect(node['right'], exponent); return
            if node.get('kind') == 'unary' and node['operation'] in ('+', '-'):
                if node['operation'] == '-': content *= Q(-1) ** exponent
                collect(node['value'], exponent); return
            if node.get('kind') == 'binary' and node['operation'] == '^':
                power = coefficient(node['right'])
                if power.denominator != 1 or not 1 <= power <= 64: raise ValueError('Invalid returned factor multiplicity')
                collect(node['left'], exponent * int(power)); return
            values = trim(polynomial(node, case['variable']))
            if len(values) == 1:
                content *= values[0] ** exponent; return
            denominator = math.lcm(*(value.denominator for value in values))
            integers = [int(value * denominator) for value in values]
            scale = math.gcd(*integers) * (1 if integers[-1] > 0 else -1)
            primitive = tuple(value // scale for value in integers)
            content *= Q(scale, denominator) ** exponent
            factors[primitive] = factors.get(primitive, 0) + exponent

        collect(ast)
        expected = {tuple(map(int, factor['coefficients'])): factor['multiplicity'] for factor in case['factors']}
        if content != Q(case['content']) or factors != expected:
            issues.append('The returned expression does not contain all fixed irreducible rational factors with their content and multiplicities')
        product = [content]
        for values, exponent in factors.items():
            for _ in range(exponent): product = multiply(product, values)
        if trim(product) != trim(map(Q, case['coefficients'])):
            issues.append('Independent exact multiplication differs from the original coefficients')
        observed = {'content': str(content), 'factors': [{'coefficients': list(map(str, values)), 'multiplicity': exponent}
                                                       for values, exponent in sorted(factors.items())]}
    except (KeyError, TypeError, ValueError, ZeroDivisionError, OverflowError) as failure:
        issues.append(str(failure))
    return issues, observed


def invoke(binary, protocol, requests, *, observe=None):
    if protocol == 'CLI':
        record = run([binary / 'axiom', 'serve'], ''.join(json.dumps(item['request']) + '\n' for item in requests))
        if observe is not None:
            observe(record)
        replies, issues = decoded_lines(record, protocol)
        if len(replies) != len(requests):
            raise ValueError(f'Incomplete CLI factor verification replies ({len(replies)}/{len(requests)}): {issues}')
        return {item['id']: (reply, *unpack_cli(reply)) for item, reply in zip(requests, replies)}, record, issues
    messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params':
                 {'protocolVersion': PROTOCOL, 'capabilities': {}, 'clientInfo': {'name': 'axiom-factor-reference', 'version': '1'}}},
                {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
    messages += [{'jsonrpc': '2.0', 'id': item['id'], 'method': 'tools/call',
                  'params': {'name': item['request']['operation'], 'arguments': item['request']['arguments']}} for item in requests]
    record = run([binary / 'axiom-mcp'], ''.join(json.dumps(item) + '\n' for item in messages))
    if observe is not None:
        observe(record)
    replies, issues = decoded_lines(record, protocol); by_id = {reply.get('id'): reply for reply in replies}
    if len(by_id) != len(requests) + 1 or len(replies) != len(by_id): raise ValueError('Incomplete or duplicate MCP replies')
    if by_id['initialize'].get('result', {}).get('protocolVersion') != PROTOCOL: raise ValueError('MCP protocol mismatch')
    def scalar_result(item):
        # The fixed conic suite declares the bare measurement type in
        # expected.outputKind. Never infer a return type from the reply.
        declared = item.get('expected')
        return item.get('numericScalar') is True or (
            isinstance(declared, dict) and declared.get('outputKind') == 'number')

    return {item['id']: (by_id[item['id']], *unpack_mcp(by_id[item['id']], numeric_scalar=scalar_result(item)))
            for item in requests}, record, issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/polynomial-factor/ReferenceResults.json')
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--binary-source-root', type=Path)
    args = parser.parse_args(); binary = args.binary_dir.resolve(); fixture_cases = cases()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(), 'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'sourceFingerprint': source_fingerprint(), 'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'system': platform.system(), 'architecture': platform.machine(), 'baselineOnly': args.baseline, 'swiftWasRun': False,
               'fixtureSHA256': digest(FIXTURE), 'scriptSHA256': digest(Path(__file__)),
               'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
               'adjacentResourceSHA256': adjacent_resources(binary), 'caseCount': len(fixture_cases),
               'scope': 'Actual fixed QQ[x] CLI/MCP factoring, exact structural products and original domain checks; not full CAS or native UI acceptance.',
               'results': [], 'transcripts': {}, 'verificationIssues': []}
    if args.binary_source_root:
        source = args.binary_source_root.resolve()
        receipt['separatelyInspectedBinarySource'] = {'path': str(source),
            'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source, text=True).strip(),
            'status': subprocess.check_output(['git', 'status', '--porcelain'], cwd=source, text=True).splitlines(),
            'limit': 'This identifies the inspected checkout; actual executable hashes/version are recorded separately.'}
    try:
        version_call = run([binary / 'axiom', '--version']); receipt['transcripts']['version'] = version_call
        versions, issues = decoded_lines(version_call, 'version'); receipt['verificationIssues'] += issues
        if len(versions) != 1: raise ValueError('Expected one actual version response')
        receipt['version'] = versions[0]
        if not args.baseline and (versions[0]['version'] != version()['semver'] or versions[0]['build'] != str(version()['build'])):
            raise ValueError('Executable resources do not match this checkout version')
        capabilities_call = run([binary / 'axiom', 'capabilities']); receipt['transcripts']['capabilities'] = capabilities_call
        capabilities, issues = decoded_lines(capabilities_call, 'capabilities'); receipt['verificationIssues'] += issues
        receipt['nativeMath'] = capabilities[0]['nativeMath']
        if not args.baseline and (receipt['nativeMath'].get('polynomialFactorLibrary') != 'FLINT'
                                  or receipt['nativeMath'].get('polynomialFactorVersion') != '3.6.0'):
            raise ValueError('The actual product does not report the locked FLINT factor backend')
        protocol_results = {}
        for protocol in ('CLI', 'MCP'):
            replies, record, issues = invoke(binary, protocol, fixture_cases)
            receipt['transcripts'][protocol] = {'factor': record}; receipt['verificationIssues'] += issues
            records, derived = {}, []
            for case in fixture_cases:
                raw, value, error, envelope_issues = replies[case['id']]
                issues, observed = check(case, value, error)
                records[case['id']] = {'reply': raw, 'observed': observed, 'issues': envelope_issues + issues}
                if isinstance(value, dict) and isinstance(value.get('expression'), str):
                    derived.append({'id': case['id'] + '/roundtrip', 'case': case, 'text': value['expression'],
                                    'request': {'operation': 'parse', 'arguments': {'expression': value['expression']}}})
                    for index, sample in enumerate(case.get('domainSamples', [])):
                        derived.append({'id': case['id'] + '/domain/' + str(index), 'case': case, 'sample': sample,
                                        'request': {'operation': 'evaluate', 'arguments': {'expression': value['expression'], 'variables': {'x': sample['x']}}}})
                else:
                    records[case['id']]['issues'].append('No returned expression is available for actual text round-trip checks')
            if derived:
                derived_replies, record, issues = invoke(binary, protocol, derived)
                receipt['transcripts'][protocol]['roundtripAndDomains'] = record; receipt['verificationIssues'] += issues
                for item in derived:
                    raw, value, error, issues = derived_replies[item['id']]
                    if 'sample' not in item:
                        extra, _ = check(item['case'], {'ast': value, 'expression': item['text']}, error); issues += extra
                    else:
                        sample = item['sample']
                        if 'error' in sample:
                            if not isinstance(error, dict) or error.get('code') != sample['error']:
                                issues.append('The actual evaluator lost an original domain exclusion')
                        elif (error is not None or not isinstance(value, dict)
                              or value.get('value', {}).get('real', {}).get('_0') != sample['value']):
                            issues.append('The actual evaluator changed an allowed-domain value')
                    entry = records[item['case']['id']]
                    entry.setdefault('derivedReplies', []).append({'id': item['id'], 'request': item['request'], 'reply': raw, 'issues': issues})
                    entry['issues'] += issues
            for entry in records.values(): entry['passed'] = not entry['issues']
            protocol_results[protocol] = records
        for case in fixture_cases:
            a, b = protocol_results['CLI'][case['id']], protocol_results['MCP'][case['id']]
            if a['observed'] != b['observed']:
                b['issues'].append('CLI/MCP mathematical factor structures differ'); b['passed'] = False
            receipt['results'].append({'id': case['id'], 'request': case['request'], 'reference': case, 'CLI': a, 'MCP': b})
    except (ValueError, KeyError, IndexError, TypeError, ArithmeticError) as error:
        receipt['verificationIssues'].append(str(error))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']: receipt['verificationIssues'].append('Source changed during verification')
    if digest(FIXTURE) != receipt['fixtureSHA256'] or digest(Path(__file__)) != receipt['scriptSHA256']:
        receipt['verificationIssues'].append('The verifier or fixed fixture changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('An executable changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']: receipt['verificationIssues'].append('Executable resources changed during verification')
    receipt['cliPassed'] = sum(item['CLI']['passed'] for item in receipt['results'])
    receipt['mcpPassed'] = sum(item['MCP']['passed'] for item in receipt['results'])
    receipt['passed'] = not receipt['verificationIssues'] and receipt['cliPassed'] == receipt['mcpPassed'] == len(fixture_cases)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True); args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
