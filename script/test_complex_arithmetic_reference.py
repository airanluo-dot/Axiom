#!/usr/bin/env python3
"""Exercise actual CLI/MCP with fixed exact-rational complex arithmetic references."""
import argparse
import json
from pathlib import Path
import platform
import sys

from release_gate import source_fingerprint
from test_precision_reference import git_metadata
from test_complex_hyperbolic_reference import digest, tool_checks

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/ComplexArithmetic.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex/ComplexArithmeticResults.json')
    args = parser.parse_args()
    fingerprint = source_fingerprint()
    fixture = json.loads(FIXTURE.read_text())
    cases = fixture['cases']
    if fixture['schemaVersion'] != 1 or len({case['id'] for case in cases}) != len(cases):
        raise RuntimeError('Invalid independent complex arithmetic fixture')
    receipt = {'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'sourceFingerprint': fingerprint, 'platform': platform.platform(),
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE)}
    passed = False
    try:
        passed = tool_checks(cases, receipt, args.binary_dir.resolve())
    except Exception as error:
        receipt['executionError'] = f'{type(error).__name__}: {error}'
    if source_fingerprint() != fingerprint:
        receipt['executionError'] = 'Source fingerprint changed during verification'
        passed = False
    receipt['passed'] = passed
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')
    print(f"Complex arithmetic: CLI {receipt.get('cliPassed', 0)}/{len(cases)}, MCP {receipt.get('mcpPassed', 0)}/{len(cases)}.")
    if not passed:
        print('Failed:', ', '.join(r['id'] for r in receipt.get('machineResults', []) if not (r['cliPassed'] and r['mcpPassed'])))
        if 'executionError' in receipt: print(receipt['executionError'])
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main())
