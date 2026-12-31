#!/usr/bin/env python3
"""Execute statistical graph persistence and SVG interchange through real helpers."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import subprocess
import uuid
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/StatisticalPlotPersistence.json'
OUTPUT = ROOT / 'artifacts/statistical-persistence/ReferenceResults.json'
CASE_COUNT = 17
BOUNDS = dict(xMin=-2, xMax=6, yMin=-1, yMax=7)
NS = '{http://www.w3.org/2000/svg}'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def identifier(role):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-statistical-persistence/' + role)).upper()


def graph(role, spec, options=None):
    value = dict(id=identifier('block/' + role), kind='plot2D', title=role,
                 source=spec['source'], enabled=True,
                 style=dict(color='#3264C8', lineWidth=2, opacity=0.75))
    if options is not None:
        value['statisticalPlot'] = options.copy()
    return value


def document(role, blocks):
    return dict(schemaVersion=1, id=identifier('document/' + role),
                revision=identifier('revision/' + role), title='统计设置 ' + role,
                mode='professional', variables={}, blocks=blocks,
                settings=dict(angleMode='radians', precision=30, **BOUNDS,
                              zMin=-5, zMax=5, showGrid=True))


def median(values):
    n = len(values)
    return values[n // 2] if n % 2 else (values[n // 2 - 1] + values[n // 2]) / 2


def reference(spec, options):
    values, width = list(map(Q, spec['data'])), Q(spec['width'])
    count, kind = len(values), spec['kind']
    if kind == 'boxplot':
        ordered = sorted(values)
        q1 = ordered[0] if count == 1 else median(ordered[:count // 2])
        q3 = ordered[0] if count == 1 else median(ordered[(count + 1) // 2:])
        fence = Q(3, 2) * (q3 - q1)
        included = [x for x in ordered if q1 - fence <= x <= q3 + fence]
        outliers = [x for x in ordered if x < q1 - fence or x > q3 + fence]
        whiskers = included if options['excludeOutliers'] else ordered
        offset, height = options['verticalOffset'], options['boxHeight']
        return dict(minimum=float(ordered[0]), maximum=float(ordered[-1]),
                    firstQuartile=float(q1), median=float(median(ordered)), thirdQuartile=float(q3),
                    lowerWhisker=float(whiskers[0]), upperWhisker=float(whiskers[-1]),
                    outliers=list(map(float, outliers)) if options['excludeOutliers'] else [],
                    identifiedOutlierCount=len(outliers), excludeOutliers=options['excludeOutliers'],
                    verticalOffset=offset, boxHeight=height, sampleCount=count)
    shift = Q(1, 2) if options['alignment'] == 'center' else Q(0)
    indices = [math.floor(x / width + shift) for x in values]
    if kind == 'dotplot':
        points = []
        for index in sorted(set(indices)):
            members = sorted((values[i], i) for i in range(count) if indices[i] == index)
            for stack, (value, ordinal) in enumerate(members, 1):
                position = value if options['position'] == 'exact' else (index - shift + Q(1, 2)) * width
                points.append(dict(sourceIndex=ordinal, value=float(value), x=float(position),
                                   stack=stack, binIndex=index))
        return dict(points=points, binWidth=float(width), alignment=options['alignment'],
                    position=options['position'], sampleCount=count)
    bins = []
    for index in range(min(indices), max(indices) + 1):
        frequency = indices.count(index)
        relative = Q(frequency, count)
        height = {'count': Q(frequency), 'relative': relative, 'density': relative / width}[options['scale']]
        bins.append(dict(lower=float((index - shift) * width),
                         upper=float((index - shift + 1) * width),
                         center=float((index - shift + Q(1, 2)) * width), count=frequency,
                         relativeFrequency=float(relative), density=float(relative / width), height=float(height)))
    return dict(bins=bins, binWidth=float(width), alignment=options['alignment'],
                scale=options['scale'], sampleCount=count)


def contains(expected, actual):
    require(isinstance(actual, dict), 'Missing statistical result')
    for key, value in expected.items():
        require(actual.get(key) == value, 'Independent statistical reference differs at ' + key)


def geometry(spec, options):
    result = reference(spec, options)
    if spec['kind'] == 'histogram':
        polygons = [[(b['lower'], 0), (b['upper'], 0), (b['upper'], b['height']), (b['lower'], b['height'])]
                    for b in result['bins'] if b['height'] > 0]
        dots = []
    elif spec['kind'] == 'dotplot':
        polygons = []
        dots = [(p['x'], p['stack']) for p in result['points']]
    else:
        y, half = result['verticalOffset'], result['boxHeight'] / 2
        a, b = result['firstQuartile'], result['thirdQuartile']
        polygons = [[(a, y - half), (b, y - half), (b, y + half), (a, y + half)]]
        dots = [(x, y) for x in result['outliers']]
    return polygons, dots


def check_svg(data, spec, options):
    root = ET.fromstring(data)
    require(root.tag == NS + 'svg', 'Actual export is not SVG')
    width, height = float(root.get('width')), float(root.get('height'))
    actual_polygons = [[tuple(map(float, point.split(','))) for point in p.get('points').split()]
                       for p in root.iter(NS + 'polygon')]
    actual_dots = [(float(p.get('cx')), float(p.get('cy'))) for p in root.iter(NS + 'circle')]
    polygons, dots = geometry(spec, options)
    def pixel(point):
        x, y = point
        return ((x - BOUNDS['xMin']) / (BOUNDS['xMax'] - BOUNDS['xMin']) * width,
                (1 - (y - BOUNDS['yMin']) / (BOUNDS['yMax'] - BOUNDS['yMin'])) * height)
    def points_equal(expected, actual):
        require(len(expected) == len(actual), 'Actual SVG mark count differs from the mathematical marks')
        for expected_point, actual_point in zip(expected, actual):
            for e, a in zip(pixel(expected_point), actual_point):
                require(math.isfinite(a) and abs(e - a) <= 4 * math.ulp(e),
                        'Actual SVG coordinate differs from the independent world-to-pixel projection')
    require(len(polygons) == len(actual_polygons), 'Actual SVG polygon count differs; blank graphs cannot pass')
    for expected, actual in zip(polygons, actual_polygons):
        points_equal(expected, actual)
    points_equal(dots, actual_dots)
    require(not any('not supported' in (item.text or '').lower() for item in root.iter(NS + 'desc')),
            'A failed statistical plot was exported as a successful empty image')
    return dict(polygons=actual_polygons, dots=actual_dots, width=width, height=height)


class Harness:
    def __init__(self, binary, actual_version, folder, fixture):
        self.runners = {p: ProtocolRunner(binary, p, actual_version) for p in ('CLI', 'MCP')}
        self.folder, self.fixture, self.rows, self.current = folder, fixture, [], None

    def request(self, protocol, phase, operation, arguments, error=False):
        key = self.current['id'] + '::' + phase
        packet = self.runners[protocol].exchange({key: dict(operation=operation, arguments=arguments)})[key]
        self.current['steps'].append(dict(packet, phase=phase, protocol=protocol))
        if not error:
            require(not packet['issues'], '; '.join(packet['issues']))
        return packet

    def case(self, spec, protocol):
        self.current = dict(id=protocol.lower() + '-' + spec['id'], protocol=protocol,
                            caseID=spec['id'], issues=[], steps=[])
        try:
            self.execute(spec, protocol)
        except Exception as error:
            self.current['issues'].append(type(error).__name__ + ': ' + str(error))
        self.current['passed'] = not self.current['issues']
        self.rows.append(self.current)
        self.current = None

    def execute(self, case, protocol):
        category = case['category']
        plots, defaults = self.fixture['plots'], self.fixture['defaults']
        other = 'MCP' if protocol == 'CLI' else 'CLI'
        folder = self.folder / self.current['id']
        folder.mkdir()
        if category == 'roundtrip':
            blocks = [graph(kind, spec, spec['options']) for kind, spec in plots.items()]
            doc = document(case['id'], blocks)
            path = folder / ('saved.' + case['format'])
            packet = self.request(protocol, 'export', 'export',
                                  dict(document=doc, format=case['format'], destination=str(path)))
            require(packet['value'].get('completeDocument') is True, 'Editable export is incomplete')
            original = path.read_bytes()
            restored = self.request(other, 'import', 'import', dict(format=case['format'], path=str(path)))['value']
            require(restored == doc, 'Saved graph sources, options or identities changed after reopen')
            require(path.read_bytes() == original, 'Readback changed the original exported file')
            self.current['savedFile'] = dict(path=str(path), sha256=digest(path), bytes=len(original))
            return
        kind = case.get('plot', 'histogram')
        spec = plots[kind]
        options = spec['options'] if case.get('stored', True) else defaults
        block = graph(kind, spec, options if case.get('stored', True) else None)
        doc = document(case['id'], [block])
        if category == 'svg':
            path = folder / 'actual.svg'
            args = dict(document=doc, blockID=block['id'], format='svg', destination=str(path), bounds=BOUNDS)
            value = self.request(protocol, 'export', 'export', args)['value']
            require(value.get('editableMathematicalSource') is False and value.get('scope') == 'graph',
                    'Rendered graph metadata is incorrect')
            data = path.read_bytes()
            require(value.get('bytes') == len(data), 'Actual SVG bytes differ from exported metadata')
            self.current['actualSVG'] = dict(path=str(path), bytes=len(data), sha256=digest(path),
                                             marks=check_svg(data, spec, options))
            return
        if category == 'invalid':
            doc['blocks'][0]['statisticalPlot']['boxHeight'] = 0
            path = folder / 'must-not-exist.svg'
            packet = self.request(protocol, 'invalid-export', 'export',
                                  dict(document=doc, blockID=block['id'], format='svg', destination=str(path)), error=True)
            require(packet['issues'] and 'boxHeight' in json.dumps(packet['rawResponse']),
                    'Invalid boxHeight did not receive its actual configuration diagnostic')
            require(not path.exists(), 'Invalid configuration wrote an output file')
            return
        if category == 'ambiguous':
            packet = self.request(protocol, 'ambiguous-source', 'plot2d',
                                  dict(document=doc, blockID=block['id'], expression=spec['source']), error=True)
            raw = packet['rawResponse']
            if protocol == 'CLI':
                error = raw.get('error')
                require(raw.get('ok') is False and 'result' not in raw, 'Expected a failed CLI request')
            else:
                tool = raw.get('result', {})
                error = tool.get('structuredContent', {}).get('error')
                texts = [part['text'] for part in tool.get('content', []) if part.get('type') == 'text']
                require(tool.get('isError') is True and len(texts) == 1 and json.loads(texts[0]) == error,
                        'MCP text and structured selection errors differ')
            require(packet['issues'] and isinstance(error, dict) and error.get('code') == 'invalid_argument'
                    and error.get('arguments') == ['expression', 'blockID'],
                    'Supplying both expression and blockID must identify the two conflicting fields')
            return
        if category == 'duplicate':
            alternate = graph('same-source-other-settings', spec, defaults)
            doc['blocks'].insert(0, alternate)
        args = dict(document=doc, blockID=block['id'])
        if category == 'override':
            options = dict(defaults, alignment='left', scale='count')
            args['statisticalOptions'] = options
        before = json.dumps(doc, sort_keys=True)
        output = self.request(protocol, 'plot-selected', 'plot2d', args)['value']
        require(output.get('kind') == 'statistical', 'Selected descriptor did not use the statistical route')
        contains(reference(spec, options), output['statistical']['chart'][spec['kind']])
        require(output.get('bounds') == BOUNDS, 'Selected graph did not retain its document viewport')
        require(json.dumps(doc, sort_keys=True) == before, 'The test mutated the supplied document')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, output = args.binary_dir.resolve(), args.output.resolve()
    fixture = json.loads(FIXTURE.read_text())
    require(fixture['caseCount'] == CASE_COUNT and len(fixture['cases']) == CASE_COUNT,
            'The fixed statistical persistence cases must not shrink')
    require(len({c['id'] for c in fixture['cases']}) == CASE_COUNT, 'Duplicate fixed case IDs')
    head, fingerprint = git_metadata('rev-parse', 'HEAD'), source_fingerprint()
    fixture_hash, script_hash = digest(FIXTURE), digest(Path(__file__))
    binary_hashes = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
    resources = adjacent_resources(binary)
    call = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT,
                          capture_output=True, text=True, timeout=30)
    issues, harness, actual = [], None, {}
    folder = output.parent / 'runs' / uuid.uuid4().hex
    folder.mkdir(parents=True)
    try:
        require(call.returncode == 0 and not call.stderr.strip(), 'Actual version request failed')
        actual = json.loads(call.stdout)
        require(actual['version'] == version()['semver'] and actual['build'] == str(version()['build']),
                'Helpers and checked-out source versions differ')
        harness = Harness(binary, actual, folder, fixture)
        for protocol in ('CLI', 'MCP'):
            for spec in fixture['cases']:
                harness.case(spec, protocol)
    except Exception as error:
        issues.append(type(error).__name__ + ': ' + str(error))
    rows = harness.rows if harness else []
    if len(rows) != 2 * CASE_COUNT:
        issues.append('Not every fixed case ran through both actual helpers')
    if source_fingerprint() != fingerprint or git_metadata('rev-parse', 'HEAD') != head:
        issues.append('Source changed during the run')
    if digest(FIXTURE) != fixture_hash or digest(Path(__file__)) != script_hash:
        issues.append('The fixed cases or checker changed during the run')
    if any(digest(binary / n) != h for n, h in binary_hashes.items()) or adjacent_resources(binary) != resources:
        issues.append('The actual helpers or resources changed during the run')
    counts = {p: sum(r['passed'] for r in rows if r['protocol'] == p) for p in ('CLI', 'MCP')}
    receipt = dict(schemaVersion=1, recordedAt=datetime.now(timezone.utc).isoformat(),
                   sourceCommit=head, sourceFingerprint=fingerprint,
                   worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                   system=platform.system(), architecture=platform.machine(), actualVersion=actual,
                   fixtureSHA256=fixture_hash, scriptSHA256=script_hash,
                   binarySHA256=binary_hashes, adjacentResourceSHA256=resources,
                   caseCount=CASE_COUNT, cliPassed=counts['CLI'], mcpPassed=counts['MCP'],
                   verificationIssues=issues, passed=not issues and all(c == CASE_COUNT for c in counts.values()),
                   nativeUIExecuted=False, nativePixelsInspected=False,
                   results=rows, versionTranscript=dict(exitCode=call.returncode, stdout=call.stdout, stderr=call.stderr),
                   transcripts={p: r.transcripts for p, r in harness.runners.items()} if harness else {})
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({k: receipt[k] for k in ('sourceCommit','caseCount','cliPassed','mcpPassed','verificationIssues','passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
