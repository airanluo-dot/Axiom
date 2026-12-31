#!/usr/bin/env python3
"""Check matrix dimensions, row/column comprehensions and retained list syntax through actual CLI and MCP."""
import json
from pathlib import Path

from test_exact_geometry_reference import check as check_typed
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/MatrixInput.json'


def check(case, output, error):
    issues = check_typed(case, output, error)
    target = case['expected']
    if 'sourceSpan' in target:
        start, end = target['sourceSpan']
        if (error or {}).get('sourceRange') != {'start': start, 'end': end, 'unit': 'utf8'}:
            issues.append('The UTF-8 diagnostic range does not cover the original matrix shortcut')
    if target.get('kind') == 'evaluation' and case['request']['arguments'].get('digits') is not None:
        if (output or {}).get('arithmetic') != 'exact-rational':
            issues.append('Structured precision mode lost rational matrix arithmetic')
    return issues


if __name__ == '__main__':
    fixture = json.loads(FIXTURE.read_text())
    if fixture.get('schemaVersion') != 1 or not all(
        case['request']['operation'] == 'evaluate' and case['expected'].get('requirements')
        and case['expected'].get('reference') for case in fixture['cases']
    ):
        raise ValueError('Expected fixed evaluation cases with requirement IDs and independent references')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
                          default_output=ROOT / 'artifacts/matrix-input/ReferenceResults.json'))
