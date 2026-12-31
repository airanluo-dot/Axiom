#!/usr/bin/env python3
"""Statistical expression descriptors and actual 2D geometry through CLI/MCP."""
from fractions import Fraction as Q
import json
import math
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/StatisticalPlotExpressions.json'
CASE_COUNT = 27


def require(condition, message):
    if not condition:
        raise ValueError(message)


def rational(value):
    if 'exact' in value:
        item = value['exact']['_0']
        return Q(int(item['numerator']), int(item['denominator']))
    if 'real' in value:
        return Q.from_float(float(value['real']['_0']))
    raise ValueError('Statistical source is not a retained exact/real scalar')


def descriptor(expected, actual):
    require(actual['kind'] == expected['kind'], 'Statistical descriptor kind differs')
    require([rational(value) for value in actual['data']] == list(map(Q, expected['data'])),
            'Original statistical observations were rounded, broadcast or reordered')
    require(rational(actual['binWidth']) == Q(expected['width']), 'Original exact bin width differs')


def median(values):
    n = len(values)
    return values[n // 2] if n % 2 else (values[n // 2 - 1] + values[n // 2]) / 2


def reference(expected):
    data, width = list(map(Q, expected['data'])), Q(expected['width'])
    kind, n = expected['kind'], len(data)
    if kind == 'boxplot':
        ordered = sorted(data)
        q1 = ordered[0] if n == 1 else median(ordered[:n // 2])
        q3 = ordered[0] if n == 1 else median(ordered[(n + 1) // 2:])
        distance = Q(3, 2) * (q3 - q1)
        inside = [x for x in ordered if q1 - distance <= x <= q3 + distance]
        outside = [x for x in ordered if x < q1 - distance or x > q3 + distance]
        return dict(minimum=float(ordered[0]), maximum=float(ordered[-1]),
                    firstQuartile=float(q1), median=float(median(ordered)), thirdQuartile=float(q3),
                    lowerWhisker=float(inside[0]), upperWhisker=float(inside[-1]),
                    outliers=list(map(float, outside)), identifiedOutlierCount=len(outside),
                    excludeOutliers=True, verticalOffset=1, boxHeight=1, sampleCount=n)
    indices = [math.floor(value / width + Q(1, 2)) for value in data]
    if kind == 'histogram':
        bins = []
        for index in range(min(indices), max(indices) + 1):
            count = indices.count(index)
            bins.append(dict(lower=float((index - Q(1, 2)) * width), upper=float((index + Q(1, 2)) * width),
                             center=float(index * width), count=count, relativeFrequency=float(Q(count, n)),
                             density=float(Q(count, n) / width), height=count))
        return dict(bins=bins, binWidth=float(width), alignment='center', scale='count', sampleCount=n)
    points = []
    for index in sorted(set(indices)):
        members = sorted((data[i], i) for i in range(n) if indices[i] == index)
        for stack, (value, source_index) in enumerate(members, 1):
            points.append(dict(sourceIndex=source_index, value=float(value), x=float(value), stack=stack, binIndex=index))
    return dict(points=points, binWidth=float(width), alignment='center', position='exact', sampleCount=n)


def subset(expected, actual, context):
    require(isinstance(actual, dict), context + ' is missing')
    for key, value in expected.items():
        observed = actual.get(key)
        if isinstance(value, list):
            require(isinstance(observed, list) and len(observed) == len(value), context + '.' + key + ' count differs')
            for index, (e, a) in enumerate(zip(value, observed)):
                if isinstance(e, dict):
                    subset(e, a, context + '.' + key + '[' + str(index) + ']')
                else:
                    require(type(a) in (float, int) and math.isfinite(a) and a == e,
                            context + '.' + key + ' has a changed coordinate')
        else:
            if isinstance(value, bool):
                require(type(observed) is bool, context + '.' + key + ' changed Boolean type')
            elif type(value) in (float, int):
                require(type(observed) in (float, int) and math.isfinite(observed), context + '.' + key + ' is nonfinite')
            require(observed == value, context + '.' + key + ' differs: ' + repr(observed) + ' != ' + repr(value))


def geometry(expected, value):
    descriptor(expected, value['source'])
    kind = expected['kind']
    chart = reference(expected)
    subset(chart, value['chart'][kind], kind)
    require(value['chart']['configuration']['kind'] == kind, 'Rendered chart and source kind disagree')
    region = value['region']
    polygons, segments = region['polygons'], region['boundary']['segments']
    if kind == 'histogram':
        expected_polygons = [[{'x': b['lower'], 'y': 0}, {'x': b['upper'], 'y': 0},
                              {'x': b['upper'], 'y': b['height']}, {'x': b['lower'], 'y': b['height']}]
                             for b in chart['bins'] if b['height'] > 0]
        expected_segments = [polygon + [polygon[0]] for polygon in expected_polygons]
    elif kind == 'dotplot':
        expected_polygons = []
        expected_segments = [[{'x': p['x'], 'y': p['stack']}] for p in chart['points']]
    else:
        q1, q3 = chart['firstQuartile'], chart['thirdQuartile']
        expected_polygons = [[{'x': q1, 'y': 0.5}, {'x': q3, 'y': 0.5},
                              {'x': q3, 'y': 1.5}, {'x': q1, 'y': 1.5}]]
        pairs = [((chart['lowerWhisker'], 1), (q1, 1)), ((q3, 1), (chart['upperWhisker'], 1)),
                 ((chart['lowerWhisker'], 0.75), (chart['lowerWhisker'], 1.25)),
                 ((chart['upperWhisker'], 0.75), (chart['upperWhisker'], 1.25)),
                 ((chart['median'], 0.5), (chart['median'], 1.5))]
        expected_segments = [expected_polygons[0] + [expected_polygons[0][0]]]
        expected_segments += [[{'x': x, 'y': y} for x, y in pair] for pair in pairs]
        expected_segments += [[{'x': x, 'y': 1}] for x in chart['outliers']]
    require(polygons == expected_polygons and segments == expected_segments,
            'Actual retained plot polygons/segments differ from independently computed geometry')
    require(region['boundary'].get('parameters') is None, 'A statistical observation gained fabricated function parameters')


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        return [] if isinstance(error, dict) and error.get('code') == expected['error'] else [
            'Expected ' + expected['error'] + ', received ' + str(error)]
    if error:
        return ['Unexpected error: ' + str(error)]
    try:
        if 'exact' in expected:
            require(rational(output['value']) == Q(expected['exact']), 'Scalar control differs')
        elif 'descriptor' in expected:
            descriptor(expected['descriptor'], output['value']['statisticalPlot']['_0'])
            require(output.get('exact') is False, 'A plot descriptor is not an exact scalar result')
        elif 'chart' in expected:
            subset(reference(expected['chart']), output, 'Existing statistical control')
        elif 'curve' in expected:
            require(output['kind'] == 'curve', 'Ordinary scalar plotting changed route')
            points = [point for segment in output['curve']['segments'] for point in segment]
            require(len(points) >= 16 and all(point['y'] == point['x'] + 2 for point in points),
                    'Ordinary affine curve control differs')
        else:
            paths = expected['paths']
            if paths == [[]]:
                require(output['kind'] == 'statistical', 'The scalar statistical plot used an unrelated graph route')
                values = [output['statistical']]
            else:
                require(output['kind'] == 'statisticalSeries' and output['dimension'] == 2,
                        'Statistical plot list route differs')
                series = output['series']
                require(series['isList'] is True and [m['path'] for m in series['members']] == paths,
                        'Statistical plot list lost stable component paths')
                values = [m['geometry'] for m in series['members']]
            require(len(values) == len(expected['plots']), 'Statistical plot count differs')
            for e, a in zip(expected['plots'], values):
                geometry(e, a)
        return []
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        return [str(failure)]


if __name__ == '__main__':
    fixture = json.loads(FIXTURE.read_text())
    if fixture.get('caseCount') != CASE_COUNT or len(fixture['cases']) != CASE_COUNT:
        raise ValueError('The fixed 27-case statistical expression suite must not shrink')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT / 'artifacts/statistical-plot-expressions/ReferenceResults.json'))
