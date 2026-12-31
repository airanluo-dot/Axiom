#!/usr/bin/env python3
"""Original binary64 bin edges across direct statistics, tables and expressions."""
from fractions import Fraction as Q
import json
import math
from pathlib import Path
from test_native_polynomial_solve_reference import main
from test_statistical_plot_expressions_reference import require, subset, rational
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/StatisticalBinEdges.json'
CASE_COUNT = 36


def reference(expected):
    values = [float.fromhex(x) for x in expected['hexData']]
    width = float.fromhex(expected['hexWidth'])
    data, exact_width = [Q.from_float(x) for x in values], Q.from_float(width)
    offset = Q(1, 2) if expected['alignment'] == 'center' else Q(0)
    indices = [math.floor(x / exact_width + offset) for x in data]
    require(indices == expected['binIndices'], 'The independent exact arithmetic disagrees with the fixed bin assignment')
    n = len(values)
    if expected['kind'] == 'histogram':
        bins = []
        for index in range(min(indices), max(indices) + 1):
            count = indices.count(index)
            bins.append(dict(lower=float((index - offset) * exact_width),
                             upper=float((index + 1 - offset) * exact_width),
                             center=float((index + Q(1, 2) - offset) * exact_width),
                             count=count, relativeFrequency=float(Q(count, n)),
                             density=float(Q(count, n) / exact_width), height=count))
        return dict(bins=bins, binWidth=width, alignment=expected['alignment'], scale='count', sampleCount=n), data, exact_width
    points = []
    for index in sorted(set(indices)):
        center = float((index + Q(1, 2) - offset) * exact_width)
        members = sorted((data[i], i) for i in range(n) if indices[i] == index)
        for stack, (_, source_index) in enumerate(members, 1):
            points.append(dict(sourceIndex=source_index, value=values[source_index], x=center, stack=stack, binIndex=index))
    return dict(points=points, binWidth=width, alignment=expected['alignment'], position='binned', sampleCount=n), data, exact_width


def check(case, output, error):
    if error:
        return ['Unexpected statistical operation error: ' + str(error)]
    try:
        expected = case['expected']
        value, data, width = reference(expected)
        kind, route = expected['kind'], expected['route']
        if route == 'statistics':
            actual = output
        elif route == 'table':
            actual = output[kind]
            require(output['configuration']['kind'] == kind, 'The table chart changed kind')
        else:
            require(output['kind'] == 'statistical', 'The expression did not produce its actual statistical geometry')
            geometry = output['statistical']
            actual = geometry['chart'][kind]
            source = geometry['source']
            require([rational(item) for item in source['data']] == data and rational(source['binWidth']) == width,
                    'The expression changed the original binary64 data or width')
            require(all('real' in item for item in source['data']) and 'real' in source['binWidth'],
                    'This binary64 control was replaced with decimal exact inputs')
        subset(value, actual, kind + '/' + route)
        return []
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        return [str(failure)]


if __name__ == '__main__':
    fixture = json.loads(FIXTURE.read_text())
    if fixture.get('caseCount') != CASE_COUNT or len(fixture['cases']) != CASE_COUNT or fixture.get('datasetCount') != 6:
        raise ValueError('The fixed six-dataset 36-case bin-edge suite must not shrink')
    for case in fixture['cases']:
        reference(case['expected'])
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT / 'artifacts/statistical-plot-expressions/BinEdgeResults.json'))
