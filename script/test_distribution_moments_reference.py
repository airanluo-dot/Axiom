#!/usr/bin/env python3
"""Check real CLI/MCP distribution moments against independent Decimal closed forms."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
import hashlib
import json
import math
from pathlib import Path
import platform
import subprocess
import sys
from release_gate import source_fingerprint

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/DistributionMomentScaling.json'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def independent_moments(arguments):
    """Mathematical closed forms, evaluated before any binary64 projection."""
    def value(name, default=None):
        raw = arguments.get(name, default)
        return Decimal.from_float(float(raw))
    name = arguments['name']
    with localcontext() as context:
        context.prec = 2400
        if name == 'normal':
            mean, variance = value('mean', 0), value('sd', 1) ** 2
        elif name == 'exponential':
            mean = 1 / value('rate')
            variance = mean ** 2
        elif name == 'beta':
            a, b = value('alpha'), value('beta')
            mean = a / (a + b)
            variance = a * b / ((a + b) ** 2 * (a + b + 1))
        elif name == 'f':
            a, b = value('df1'), value('df2')
            mean = b / (b - 2) if b > 2 else None
            variance = 2 * b ** 2 * (a + b - 2) / (a * (b - 2) ** 2 * (b - 4)) if b > 4 else None
        elif name == 't':
            degrees, scale = value('df'), value('scale', 1)
            mean = value('shift', 0) if degrees > 1 else None
            variance = degrees / (degrees - 2) * scale ** 2 if degrees > 2 else None
        elif name == 'chiSquare':
            mean, variance = value('df'), 2 * value('df')
        elif name == 'poisson':
            mean = variance = value('rate')
        elif name == 'binomial':
            n, p = value('trials'), value('probability')
            mean, variance = n * p, n * p * (1 - p)
        elif name == 'gamma':
            a, scale = value('shape'), value('scale')
            mean, variance = a * scale, a * scale ** 2
        elif name == 'uniform':
            a, b = value('minimum', 0), value('maximum', 1)
            mean, variance = (a + b) / 2, (b - a) ** 2 / 12
        elif name == 'geometric':
            p = value('probability')
            mean = (1 - p) / p if p else None
            variance = (1 - p) / p ** 2 if p else None
        else:
            raise ValueError('No independent reference for ' + name)
        sd = variance.sqrt() if variance is not None else None
        smallest = Decimal.from_float(float.fromhex('0x0.0000000000001p-1022'))
        largest = Decimal.from_float(sys.float_info.max)
        reference = {}
        for field, exact in [('mean', mean), ('variance', variance), ('standardDeviation', sd)]:
            if exact is None:
                reference[field] = {'state': 'mathematically-undefined-or-nonfinite'}
            elif exact and (abs(exact) < smallest or abs(exact) > largest):
                reference[field] = {'state': 'outside-binary64-range', 'decimal': format(exact, '.100g')}
            else:
                reference[field] = {'state': 'finite', 'decimal': format(exact, '.100g'),
                                    'nearestBinary64Hex': float(exact).hex()}
        return reference


def check(output, reference):
    issues = []
    if not isinstance(output, dict):
        return ['Expected an actual structured distribution summary']
    omitted = False
    for field, expected in reference.items():
        actual = output.get(field)
        if expected['state'] != 'finite':
            omitted = True
            if actual is not None:
                issues.append(field + ' must be omitted for ' + expected['state'])
        elif isinstance(actual, bool) or not isinstance(actual, (int, float)) or not math.isfinite(actual):
            issues.append(field + ' is missing or not finite')
        elif float(actual).hex() != expected['nearestBinary64Hex']:
            issues.append(field + ': actual ' + float(actual).hex() + ', expected ' + expected['nearestBinary64Hex'])
    if omitted and not output.get('notes'):
        issues.append('Omitted moments require an explicit note')
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--skip-build', action='store_true')
    args = parser.parse_args()
    fingerprint, fixture_hash = source_fingerprint(), digest(FIXTURE)
    if not args.skip_build:
        for product in ('axiom', 'axiom-mcp'):
            subprocess.run(['swift', 'build', '--jobs', '2', '--product', product], cwd=ROOT, check=True)
    binary = ROOT / '.build/debug'
    binaries = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
    fixture = json.loads(FIXTURE.read_text())
    cases = fixture['cases']
    assert fixture['schemaVersion'] == 1 and len({case['id'] for case in cases}) == len(cases)
    cli = subprocess.run([str(binary / 'axiom'), 'serve'], cwd=ROOT,
        input=''.join(json.dumps(case['request']) + '\n' for case in cases),
        text=True, capture_output=True, timeout=120, check=True)
    cli_replies = [json.loads(line) for line in cli.stdout.splitlines()]
    if len(cli_replies) != len(cases) or cli.stderr.strip():
        raise RuntimeError('Incomplete or noisy CLI transcript')
    messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
        'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                   'clientInfo': {'name': 'axiom-moment-reference', 'version': '1'}}},
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
    messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call',
        'params': {'name': case['request']['operation'], 'arguments': case['request']['arguments']}}
        for case in cases]
    mcp = subprocess.run([str(binary / 'axiom-mcp')], cwd=ROOT,
        input=''.join(json.dumps(message) + '\n' for message in messages),
        text=True, capture_output=True, timeout=120, check=True)
    replies = [json.loads(line) for line in mcp.stdout.splitlines()]
    by_id = {reply['id']: reply for reply in replies}
    if len(replies) != len(cases) + 1 or len(by_id) != len(replies) or mcp.stderr.strip():
        raise RuntimeError('Incomplete or noisy MCP transcript')
    results = []
    for case, cli_reply in zip(cases, cli_replies):
        reference = independent_moments(case['request']['arguments'])
        cli_issues = check(cli_reply.get('result') if cli_reply.get('ok') else None, reference)
        tool = by_id[case['id']].get('result', {})
        structured = tool.get('structuredContent')
        mcp_issues = check(structured if tool.get('isError') is False else None, reference)
        texts = [item['text'] for item in tool.get('content', []) if item.get('type') == 'text']
        if len(texts) != 1 or json.loads(texts[0]) != structured:
            mcp_issues.append('MCP text and structured output disagree')
        if cli_reply.get('result') != structured:
            mcp_issues.append('Actual CLI and MCP outputs disagree')
        results.append({'id': case['id'], 'request': case['request'], 'reference': reference,
            'cliPassed': not cli_issues, 'mcpPassed': not mcp_issues,
            'cliIssues': cli_issues, 'mcpIssues': mcp_issues, 'CLI': cli_reply, 'MCP': structured})
    if fingerprint != source_fingerprint() or fixture_hash != digest(FIXTURE):
        raise RuntimeError('Source or fixture changed during moment verification')
    if any(digest(binary / name) != hash_value for name, hash_value in binaries.items()):
        raise RuntimeError('A binary changed during moment verification')
    failed = [result['id'] for result in results if not result['cliPassed'] or not result['mcpPassed']]
    receipt = {'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': subprocess.check_output(['git', '-c', 'safe.directory='+str(ROOT), 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'sourceFingerprint': fingerprint, 'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': fixture_hash,
        'system': platform.system(), 'architecture': platform.machine(), 'binarySHA256': binaries,
        'version': json.loads(subprocess.check_output([str(binary / 'axiom'), '--version'], text=True)),
        'reference': fixture['reference'], 'caseCount': len(cases),
        'cliPassed': sum(result['cliPassed'] for result in results),
        'mcpPassed': sum(result['mcpPassed'] for result in results), 'failedCases': failed, 'results': results}
    output = ROOT / 'artifacts/distribution-moments/MomentReferenceResults.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, indent=2) + '\n')
    if failed:
        print('Distribution-moment reference failures: ' + ', '.join(failed), file=sys.stderr)
        return 1
    print(f'{len(cases)} independent distribution moment cases passed through CLI/MCP; nearest binary64 values and genuine omission/zero states agree.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
