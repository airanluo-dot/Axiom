#!/usr/bin/env python3
"""Fixed exact discrete-measure references through the actual CLI and MCP."""
from fractions import Fraction
import math
from pathlib import Path

from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/DiscreteDistribution.json'


def scalar(value):
    if isinstance(value, dict):
        if set(value) == {'real'}:
            value = value['real']['_0']
        elif set(value) == {'exact'}:
            fraction = value['exact']['_0']
            value = float(Fraction(int(fraction['numerator']), int(fraction['denominator'])))
        else:
            raise ValueError('Expected a real scalar mathematical value')
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError('Expected a finite binary64 scalar')
    return value


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        if output is not None or not isinstance(error, dict) or error.get('code') != expected['error']:
            return ['Expected the specified explicit domain/range error']
        if expected.get('messageContains') and expected['messageContains'] not in error.get('message', ''):
            return ['The invalid envelope was not rejected for its missing requests array']
        return []
    if error is not None:
        return ['Unexpected operation error: ' + str(error)]
    try:
        if 'batchSamples' in expected:
            if not isinstance(output, dict) or output.get('atomic') is not False:
                raise ValueError('Missing structured batch result')
            packets = output.get('results')
            if not isinstance(packets, list) or len(packets) != 1:
                raise ValueError('Expected one structured distribution sampling result')
            packet = packets[0]
            if not isinstance(packet, dict) or packet.get('ok') is not True or 'error' in packet:
                raise ValueError('The actual structured sampling operation failed')
            samples = packet.get('result')
            if not isinstance(samples, list):
                raise ValueError('Structured sampling must return a numeric list')
            if [scalar(value) for value in samples] != expected['batchSamples']:
                raise ValueError('The fixed seed stream or weighted support choices differ')
            return []
        if case['request']['operation'] == 'evaluate':
            if not isinstance(output, dict) or 'value' not in output:
                raise ValueError('Missing structured evaluation result')
            value = output['value']
        else:
            value = output
        if 'samples' in expected:
            if not isinstance(value, dict) or set(value) != {'list'}:
                raise ValueError('Random(count) must return a mathematical list')
            samples = value['list']['_0']
            if not isinstance(samples, list) or len(samples) != expected['count']:
                raise ValueError('Random sample cardinality differs')
            allowed = expected['samples']
            if any(scalar(sample) not in allowed for sample in samples):
                raise ValueError('A sample lies outside positive-mass support')
            return []
        actual = scalar(value)
        target = (float(Fraction(expected['rational'])) if 'rational' in expected
                  else float(expected['binary64']))
        if actual != target:
            return [f'Actual {actual!r} differs from independently rounded {target!r}']
        return []
    except (KeyError, TypeError, ValueError, ArithmeticError) as failure:
        return [str(failure)]


if __name__ == '__main__':
    raise SystemExit(main(
        fixture_path=FIXTURE,
        check_case=check,
        entry_point=Path(__file__),
        scope=__doc__,
        default_output=ROOT / 'artifacts/discrete-distribution/ReferenceResults.json',
    ))
