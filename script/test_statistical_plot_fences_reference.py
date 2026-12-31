#!/usr/bin/env python3
"""Exact box fences and actual statistical/table/SVG paths through both helpers."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import re
import subprocess
import uuid
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/StatisticalPlotFences.json'
OUTPUT = ROOT / 'artifacts/statistical-plot-fences/ReferenceResults.json'
PHASES = ('statistics', 'table.chart', 'svg')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def median(values):
    n = len(values)
    return values[n // 2] if n % 2 else (values[n // 2 - 1] + values[n // 2]) / 2


def reference(case):
    data = [float.fromhex(value) for value in case['hexData']]
    exact = sorted(Q.from_float(value) for value in data)
    n = len(exact)
    q1 = exact[0] if n == 1 else median(exact[:n // 2])
    q3 = exact[0] if n == 1 else median(exact[(n + 1) // 2:])
    lower, upper = q1 - Q(3, 2) * (q3 - q1), q3 + Q(3, 2) * (q3 - q1)
    source_indices = [i for i, value in enumerate(data) if Q.from_float(value) < lower or Q.from_float(value) > upper]
    require(source_indices == case['outlierSourceIndices'], 'The independent exact fence differs from the fixed classification: ' + case['id'])
    outliers = [value for value in exact if value < lower or value > upper]
    inliers = [value for value in exact if lower <= value <= upper]
    excluded = case['excludeOutliers']
    values = dict(minimum=float(exact[0]), maximum=float(exact[-1]),
                  firstQuartile=float(q1), median=float(median(exact)), thirdQuartile=float(q3),
                  lowerWhisker=float(inliers[0] if excluded else exact[0]),
                  upperWhisker=float(inliers[-1] if excluded else exact[-1]),
                  outliers=[float(value) for value in outliers] if excluded else [],
                  identifiedOutlierCount=len(outliers), excludeOutliers=excluded,
                  verticalOffset=1.0, boxHeight=1.0, sampleCount=n)
    proof = dict(firstQuartile=str(q1), thirdQuartile=str(q3), lowerFence=str(lower), upperFence=str(upper),
                 sourceOutlierIndices=source_indices)
    return data, values, proof


def table(data, excluded):
    chart = dict(kind='boxplot', column=0, binWidth=1, alignment='center', scale='count',
                 position='exact', excludeOutliers=excluded, verticalOffset=1, boxHeight=1)
    return dict(columns=['sample'], rows=[[repr(value)] for value in data], chart=chart)


def identifier(role):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-statistical-plot-fences/' + role)).upper()


def document(case, table_value):
    block = dict(id=identifier('block/' + case['id']), kind='table', title=case['id'], source='',
                 enabled=True, style=dict(color='#FF0000', lineWidth=2, opacity=1), table=table_value)
    return dict(schemaVersion=1, id=identifier('document/' + case['id']),
                revision=identifier('revision/' + case['id']), title='Box fence ' + case['id'],
                mode='learning', blocks=[block], variables={},
                settings=dict(angleMode='radians', precision=15, xMin=-10, xMax=10, yMin=-10,
                              yMax=10, zMin=-10, zMax=10, showGrid=True))


def check_values(actual, expected):
    require(isinstance(actual, dict), 'A box plot result is missing')
    for key, value in expected.items():
        observed = actual.get(key)
        if isinstance(value, bool):
            require(type(observed) is bool, 'A box plot Boolean changed type: ' + key)
        elif type(value) in (int, float):
            require(type(observed) in (int, float) and math.isfinite(observed), 'A box plot number is not finite: ' + key)
        elif isinstance(value, list):
            require(isinstance(observed, list) and all(type(item) in (int, float) and math.isfinite(item) for item in observed),
                    'Outlier coordinates are not finite real values')
        require(actual.get(key) == value, 'Box plot ' + key + ' differs: expected ' + repr(value) + ', actual ' + repr(actual.get(key)))
    require('Moore' in actual.get('quartileMethod', ''), 'The documented quartile convention is missing')


def check_svg(path, response, doc, expected):
    require(path.is_file(), 'The actual renderer did not write its SVG')
    raw = path.read_bytes()
    require(response.get('path') == str(path) and response.get('bytes') == len(raw), 'The SVG receipt differs from the actual file')
    require(response.get('scope') == 'chart' and response.get('completeDocument') is False
            and response.get('editableMathematicalSource') is False, 'Rendered chart scope is misreported')
    require(response.get('includedBlockIDs') == [doc['blocks'][0]['id']], 'A different table was rendered')
    svg = ET.fromstring(raw)
    namespace = {'s': 'http://www.w3.org/2000/svg'}
    rectangles = [item for item in svg.findall('s:rect', namespace) if 'x' in item.attrib]
    circles = svg.findall('s:circle', namespace)
    lines = [item for item in svg.findall('s:polyline', namespace) if item.get('stroke') == '#FF0000']
    require(len(rectangles) == 1 and len(lines) == 5, 'The actual box, two whiskers, two caps and median were not all retained')
    require(len(circles) == len(expected['outliers']), 'The actual SVG has a missing or fabricated outlier mark')
    minimum, maximum = Q.from_float(expected['minimum']), Q.from_float(expected['maximum'])
    if minimum == maximum:
        extent = max(Q(1, 2), abs(minimum) / 20)
        minimum, maximum = minimum - extent, maximum + extent

    def x(value):
        return float(82 + 1088 * (Q.from_float(value) - minimum) / (maximum - minimum))

    def y(value):
        return float(76 + 758 * (1 - Q(value) / 2))

    def near(actual, expected_value, label):
        value = float(actual)
        require(math.isfinite(value) and abs(value - expected_value) <= 1e-10,
                'SVG ' + label + ' differs from independently projected chart geometry')

    rectangle = rectangles[0]
    near(rectangle.get('x'), x(expected['firstQuartile']), 'box left')
    near(rectangle.get('y'), y(Q(3, 2)), 'box top')
    near(rectangle.get('width'), x(expected['thirdQuartile']) - x(expected['firstQuartile']), 'box width')
    near(rectangle.get('height'), y(Q(1, 2)) - y(Q(3, 2)), 'box height')
    segments = [
        [(expected['lowerWhisker'], Q(1)), (expected['firstQuartile'], Q(1))],
        [(expected['thirdQuartile'], Q(1)), (expected['upperWhisker'], Q(1))],
        [(expected['lowerWhisker'], Q(3, 4)), (expected['lowerWhisker'], Q(5, 4))],
        [(expected['upperWhisker'], Q(3, 4)), (expected['upperWhisker'], Q(5, 4))],
        [(expected['median'], Q(1, 2)), (expected['median'], Q(3, 2))],
    ]
    for line, points in zip(lines, segments):
        rendered = [part.split(',') for part in line.get('points', '').split()]
        require(len(rendered) == 2 and all(len(part) == 2 for part in rendered), 'Malformed data segment')
        for actual, (px, py) in zip(rendered, points):
            near(actual[0], x(px), 'line x')
            near(actual[1], y(py), 'line y')
    for circle, value in zip(circles, expected['outliers']):
        near(circle.get('cx'), x(value), 'outlier x')
        near(circle.get('cy'), y(Q(1)), 'outlier y')
        title = circle.find('s:title', namespace)
        require(title is not None and isinstance(title.text, str) and title.text.startswith('outlier=')
                and float(title.text.split('=', 1)[1]) == value, 'The actual mark lost its observation identity')
    return {'path': str(path), 'SHA256': digest(path), 'bytes': len(raw), 'svg': raw.decode('utf-8')}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, output = args.binary_dir.resolve(), args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    receipt = dict(schemaVersion=1, startedAt=datetime.now(timezone.utc).isoformat(),
                   sourceCommit=None, system=platform.system(), architecture=platform.machine(),
                   verificationIssues=[], results=[], rawTranscripts={}, referenceValues={},
                   nativeUIExecuted=False, nativePixelsInspected=False, releaseAcceptance='pending', passed=False)
    runners = {}
    try:
        source = git_metadata('rev-parse', 'HEAD')
        require(re.fullmatch('[0-9a-f]{40}', source) is not None, 'The actual source commit is missing')
        fixture = json.loads(FIXTURE.read_text())
        cases = fixture['cases']
        require(fixture['schemaVersion'] == 1 and fixture['datasetCount'] == len(cases) == 13
                and fixture['operationsPerDataset'] == len(PHASES) == 3
                and len({case['id'] for case in cases}) == len(cases), 'The fixed 13-dataset, 39-operation suite changed')
        receipt.update(sourceCommit=source, sourceFingerprint=source_fingerprint(),
                       worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                       fixtureSHA256=digest(FIXTURE), scriptSHA256=digest(Path(__file__)),
                       binarySHA256={name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
                       adjacentResourceSHA256=adjacent_resources(binary), reference=fixture['reference'])
        invocation = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT, capture_output=True, text=True, timeout=30)
        receipt['versionTranscript'] = dict(exitCode=invocation.returncode, stdout=invocation.stdout, stderr=invocation.stderr)
        require(invocation.returncode == 0 and not invocation.stderr.strip(), 'The actual helper version failed')
        actual_version = json.loads(invocation.stdout)
        receipt['version'] = actual_version
        require(actual_version.get('version') == version()['semver'] and actual_version.get('build') == str(version()['build']),
                'Built helper resources differ from source')
        prepared = {}
        for case in cases:
            data, expected, proof = reference(case)
            value = table(data, case['excludeOutliers'])
            prepared[case['id']] = dict(data=data, expected=expected, table=value, document=document(case, value))
            receipt['referenceValues'][case['id']] = dict(expected=expected, exactProof=proof)
        protocols = {}
        for name in ('CLI', 'MCP'):
            runner = ProtocolRunner(binary, name, actual_version)
            runners[name] = runner
            directory = output.parent / name.lower()
            directory.mkdir(exist_ok=True)
            requests, paths = {}, {}
            for case in cases:
                key, item = case['id'], prepared[case['id']]
                path = directory / (key + '.svg')
                paths[key] = path
                requests[key + '::statistics'] = dict(operation='statistics', arguments=dict(
                    op='boxplot', data=item['data'], excludeOutliers=case['excludeOutliers']))
                requests[key + '::table.chart'] = dict(operation='statistics.chart', arguments=dict(table=item['table']))
                requests[key + '::svg'] = dict(operation='export', arguments=dict(document=item['document'],
                    format='svg', destination=str(path), blockID=item['document']['blocks'][0]['id'], overwrite=True))
            records = {}
            try:
                packets = runner.exchange(requests)
                for case in cases:
                    key, item = case['id'], prepared[case['id']]
                    for phase in PHASES:
                        identifier = key + '::' + phase
                        packet = packets[identifier]
                        issues = list(packet['issues'])
                        presentation = None
                        try:
                            require(not issues, 'The actual operation failed')
                            if phase == 'statistics':
                                check_values(packet['value'], item['expected'])
                            elif phase == 'table.chart':
                                check_values(packet['value'].get('boxplot'), item['expected'])
                                require(packet['value'].get('configuration') == item['table']['chart'],
                                        'The actual table lost its stored chart configuration')
                                require(packet['value']['boxplot'] == packets[key + '::statistics']['value'],
                                        'Direct and table box plots disagree')
                            else:
                                presentation = check_svg(paths[key], packet['value'], item['document'], item['expected'])
                        except (OSError, ValueError, TypeError, KeyError, ArithmeticError, ET.ParseError) as error:
                            issues.append(str(error))
                            if phase == 'svg' and paths[key].is_file():
                                presentation = dict(path=str(paths[key]), SHA256=digest(paths[key]),
                                                    svg=paths[key].read_text())
                        records[identifier] = dict(packet, issues=issues, presentation=presentation, passed=not issues)
            except Exception as error:
                receipt['verificationIssues'].append(name + ': ' + type(error).__name__ + ': ' + str(error))
            protocols[name] = records
        for case in cases:
            for phase in PHASES:
                identifier = case['id'] + '::' + phase
                cli, mcp = protocols['CLI'].get(identifier), protocols['MCP'].get(identifier)
                agreement = []
                if cli and mcp and cli['passed'] and mcp['passed']:
                    if phase == 'svg':
                        if cli['presentation']['svg'] != mcp['presentation']['svg']:
                            agreement.append('CLI and MCP rendered different SVG bytes')
                    elif cli['value'] != mcp['value']:
                        agreement.append('CLI and MCP mathematical results differ')
                receipt['results'].append(dict(id=identifier, dataset=case['id'], phase=phase,
                    CLI=cli, MCP=mcp, agreementIssues=agreement,
                    cliPassed=bool(cli and cli['passed']), mcpPassed=bool(mcp and mcp['passed'] and not agreement)))
        require(git_metadata('rev-parse', 'HEAD') == source and source_fingerprint() == receipt['sourceFingerprint'],
                'The actual source changed during verification')
        require(digest(FIXTURE) == receipt['fixtureSHA256'] and digest(Path(__file__)) == receipt['scriptSHA256'],
                'The independent fixture or checker changed during verification')
        require(all(digest(binary / name) == value for name, value in receipt['binarySHA256'].items())
                and adjacent_resources(binary) == receipt['adjacentResourceSHA256'], 'Actual helpers or resources changed')
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    receipt['rawTranscripts'] = {name: runner.transcripts for name, runner in runners.items()}
    receipt['datasetCount'] = 13
    receipt['caseCount'] = len(receipt['results'])
    receipt['cliPassed'] = sum(row['cliPassed'] for row in receipt['results'])
    receipt['mcpPassed'] = sum(row['mcpPassed'] for row in receipt['results'])
    receipt['failedCases'] = [row['id'] for row in receipt['results'] if not row['cliPassed'] or not row['mcpPassed']]
    receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and receipt['caseCount'] == 39
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('sourceCommit','datasetCount','caseCount','cliPassed','mcpPassed',
                                                 'failedCases','verificationIssues','passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
