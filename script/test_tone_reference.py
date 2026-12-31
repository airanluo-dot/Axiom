#!/usr/bin/env python3
"""Fixed nonmusical tone descriptors through actual CLI and MCP; never plays audio."""
from fractions import Fraction as Q
import json
import math
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/Tone.json'
CASE_COUNT = 39


def check_value(expected, actual):
    if 'exact' in expected:
        source = actual['exact']['_0']
        if Q(int(source['numerator']), int(source['denominator'])) != Q(expected['exact']):
            return ['Exact scalar control differs']
        return []
    if 'list' in expected:
        values = actual['list']['_0']
        if len(values) != len(expected['list']):
            return ['Tone list shape differs']
        return [issue for e, a in zip(expected['list'], values) for issue in check_value(e, a)]
    value = actual['tone']['_0']
    f = Q(expected['tone']['frequency'])
    g = Q(expected['tone']['gain'])
    maximum = min(Q(10), Q(660) / f)
    issues = []
    for key, rational in [('frequency', f), ('gain', g), ('maximumGain', maximum)]:
        number = value[key]
        if type(number) not in (float, int) or not math.isfinite(number) or number != float(rational):
            issues.append(key + ' differs from the independently rounded rational reference')
    if Q(value['frequencySource']) != f or Q(value['gainSource']) != g:
        issues.append('The original mathematical descriptor was not retained')
    return issues


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        return [] if isinstance(error, dict) and error.get('code') == expected['error'] else [
            'Expected ' + expected['error'] + ', received ' + str(error)]
    if error:
        return ['Unexpected error: ' + str(error)]
    try:
        issues = check_value(expected, output['value'])
        if 'tone' in expected and output.get('exact') is not False:
            issues.append('A playback descriptor is not an exact scalar calculation')
        return issues
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        return [str(failure)]


if __name__ == '__main__':
    fixture = json.loads(FIXTURE.read_text())
    if fixture.get('caseCount') != CASE_COUNT or len(fixture['cases']) != CASE_COUNT:
        raise ValueError('The fixed 39-case tone suite must not shrink')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT / 'artifacts/tone/ReferenceResults.json'))
