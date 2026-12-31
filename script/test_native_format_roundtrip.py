#!/usr/bin/env python3
"""Inspect actual macOS PNG/PDF exports, source assets and cross-protocol saves."""
import argparse
import base64
import copy
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import re
import subprocess
import sys
import uuid

from release_gate import source_fingerprint
from test_formula_context_reference import digest, git_metadata
from test_list_control_reference import adjacent_resources
from test_format_roundtrip_reference import FIXTURE, Interchange, block, document, fixture_assets, require
from version import ROOT, version

INSPECTOR = ROOT / 'script/NativeFormatInspector.swift'
OUTPUT = ROOT / 'artifacts/native-format-roundtrip/NativeResults.json'
COLORS = ('red', 'green', 'blue', 'yellow')
EXPECTED_CASES = 12


def number(value):
    require(type(value) in (int, float) and math.isfinite(value), 'Inspection contains a nonfinite or nonnumeric coordinate')
    return value


def image_of(report):
    require(isinstance(report, dict) and report.get('schemaVersion') == 1, 'Missing native inspection schema')
    if report.get('kind') == 'png':
        require(report.get('frameCount') == 1, 'Expected one actual PNG frame')
        image = report.get('image')
    else:
        require(report.get('kind') == 'pdf', 'Unexpected native inspection format')
        pages = report.get('pages')
        require(isinstance(pages, list) and pages and len(pages) == report.get('pageCount'),
                'PDF page inventory is missing or incomplete')
        image = pages[0].get('image')
    require(isinstance(image, dict), 'Actual decoded pixels are missing')
    return image


def validate_canvas(image):
    require(image.get('width') == 1200 and image.get('height') == 900,
            'The native exported canvas is not 1200 by 900')
    require(number(image.get('nonWhitePixelCount')) > 64, 'The rendered canvas is blank')


def validate_quadrants(original, rendered):
    source, target = image_of(original), image_of(rendered)
    require(source.get('width') == 8 and source.get('height') == 6, 'Original PNG dimensions changed')
    validate_canvas(target)
    before, after = source.get('colors', {}), target.get('colors', {})
    for color in COLORS:
        require(isinstance(before.get(color), dict) and number(before[color].get('count')) > 0,
                'Original input quadrant cannot be decoded: ' + color)
        require(isinstance(after.get(color), dict) and number(after[color].get('count')) > 100,
                'A rendered original quadrant is missing: ' + color)
    sizes = [number(after[color]['count']) for color in COLORS]
    require(max(sizes) / min(sizes) < 1.15, 'Equal original quadrants lost their relative areas')
    # Compare the same ImageIO/CoreGraphics pixel convention for source and output;
    # no assumption about an external viewer's origin is needed.
    for first, second, axis in [('red', 'green', 'centroidX'), ('blue', 'yellow', 'centroidX'),
                                ('red', 'blue', 'centroidY'), ('green', 'yellow', 'centroidY')]:
        old = number(before[second].get(axis)) - number(before[first].get(axis))
        new = number(after[second].get(axis)) - number(after[first].get(axis))
        require(old * new > 0 and abs(new) > 100, 'Original quadrant orientation or spacing changed')


def validate_pdf(report, markers, minimum_pages):
    require(report.get('schemaVersion') == 1 and report.get('kind') == 'pdf', 'Expected a decoded PDF')
    pages = report.get('pages')
    require(isinstance(pages, list) and len(pages) == report.get('pageCount')
            and len(pages) >= minimum_pages, 'Actual PDF pages were lost')
    require([page.get('index') for page in pages] == list(range(len(pages))), 'PDF page indexes are incomplete')
    text = report.get('text')
    require(isinstance(text, str) and all(marker in text for marker in markers), 'PDF selectable text lost a source marker')
    combined = '\n'.join(page.get('text', '') for page in pages)
    require(all(marker in combined for marker in markers), 'Page text does not contain all required source markers')
    for page in pages:
        validate_canvas(page.get('image', {}))


def source_y_direction(report):
    require(report.get('kind') == 'png', 'The orientation reference must be the actual original PNG')
    image = image_of(report)
    require(image.get('width') == 8 and image.get('height') == 6, 'Original orientation reference dimensions differ')
    colors = image.get('colors', {})
    for name in COLORS:
        require(isinstance(colors.get(name), dict) and number(colors[name].get('count')) > 0,
                'The original orientation reference lost a color quadrant')
    left = number(colors['blue'].get('centroidY')) - number(colors['red'].get('centroidY'))
    right = number(colors['yellow'].get('centroidY')) - number(colors['green'].get('centroidY'))
    require(left * right > 0, 'The original PNG cannot establish a consistent vertical pixel direction')
    return 1 if left > 0 else -1


def validate_graph(report, pixel_y_direction):
    require(number(pixel_y_direction) in (-1, 1), 'An actual original PNG must establish pixel orientation')
    image = image_of(report)
    validate_canvas(image)
    group = image.get('colors', {}).get('graph', {})
    require(number(group.get('count', 0)) > 300, 'No real colored graph trace was decoded')
    low_x, high_x = number(group.get('minX')), number(group.get('maxX'))
    low_y, high_y = number(group.get('minY')), number(group.get('maxY'))
    require(high_x - low_x > 780 and high_y - low_y > 135, 'Graph trace lacks the required two-dimensional extent')
    columns = image.get('graphColumns')
    require(isinstance(columns, list) and len(columns) == 32, 'Graph pixel columns are missing')
    occupied = [cell for cell in columns if number(cell.get('count', 0)) > 0]
    require(len(occupied) >= 20, 'Too few independent pixel columns contain the graph')
    middle, radius = (high_x + low_x) / 2, (high_x - low_x) / 2
    samples = [(((number(cell.get('centroidX')) - middle) / radius) ** 2,
                number(cell.get('centroidY'))) for cell in occupied]
    average_u = sum(u for u, _ in samples) / len(samples)
    average_y = sum(y for _, y in samples) / len(samples)
    denominator = sum((u - average_u) ** 2 for u, _ in samples)
    require(denominator > 0, 'Graph shape cannot be independently checked')
    coefficient = sum((u - average_u) * (y - average_y) for u, y in samples) / denominator
    intercept = average_y - coefficient * average_u
    extent = high_y - low_y
    residual = max(abs(y - (coefficient * u + intercept)) for u, y in samples)
    require(coefficient * pixel_y_direction < 0, 'The decoded parabola opens in the wrong vertical direction')
    require(0.7 * extent < abs(coefficient) < 1.35 * extent
            and residual < 0.035 * extent + 3, 'Decoded colored pixels do not retain the fixed parabolic shape')
    return {'occupiedColumns': len(occupied), 'quadraticPixelCoefficient': coefficient,
            'maximumColumnResidualPixels': residual,
            'sourcePixelYDirection': pixel_y_direction,
            'scope': 'Decoded shape, source-calibrated orientation and extent; absolute plot-to-pixel coordinate mapping is not certified.'}


class NativeInterchange(Interchange):
    def __init__(self, binary, actual_version, directory, inspector):
        super().__init__(binary, actual_version, directory)
        self.inspector = inspector
        self.render_attempts = 0
        self.png_orientation_references = {}

    def native_case(self, name, category, writer, reader, phases, inspections, operation):
        super().case(name, category, writer, reader, phases, operation)
        row = self.results[-1]
        row['expectedInspectionCount'] = inspections
        if len(row.get('nativeInspections', [])) != inspections:
            row['issues'].append('Required native inspections did not all complete')
        row['passed'] = not row['issues']

    def inspect(self, path, label):
        destination = self.path('inspection-' + label)
        result = subprocess.run([str(self.inspector), str(path), str(destination)],
                                cwd=ROOT, text=True, capture_output=True, timeout=120)
        audit = {'input': str(path), 'inputSHA256': digest(path), 'exitCode': result.returncode,
                 'stdout': result.stdout, 'stderr': result.stderr}
        self.current.setdefault('nativeInspectorAttempts', []).append(audit)
        require(result.returncode == 0 and not result.stderr.strip(), 'Actual native pixel/PDF inspection failed')
        report = json.loads(result.stdout)
        require(report.get('input') == str(path) and report.get('inputBytes') == path.stat().st_size,
                'Native inspection does not identify the supplied actual file')
        persisted = json.loads((destination / 'Inspection.json').read_text())
        require(persisted == report, 'Native inspection stdout and saved result disagree')
        images = [report.get('image', {})] if report.get('kind') == 'png' else [page.get('image', {}) for page in report.get('pages', [])]
        require(images, 'Native inspection generated no decoded image')
        for image in images:
            attachment = Path(image.get('preview', ''))
            require(attachment.is_file() and attachment.parent == destination
                    and attachment.stat().st_size > 0, 'A real inspection raster attachment is missing')
        self.current.setdefault('nativeInspections', []).append(report)
        return report

    def save_reopen(self, value, writer, reader, prefix):
        path = self.path(prefix + '.axiom')
        saved = self.request(writer, prefix + '-save', 'document.save',
                             {'document': value, 'path': str(path)})
        require(isinstance(saved, dict) and isinstance(saved.get('revision'), str), 'Actual document save returned no revision')
        expected = copy.deepcopy(value)
        expected['revision'] = saved['revision']
        self.check(saved == expected and saved['revision'] != value.get('revision'),
                   'Saving changed content or failed to renew the revision')
        reopened = self.request(reader, prefix + '-open', 'document.open', {'path': str(path)})
        self.check(reopened == saved, 'Actual cross-protocol document reopen changed content')
        return reopened

    def reject_png(self, writer, value, name, *, existing):
        path = self.path(name + '.png')
        sentinel = b'AXIOM_EXISTING_DESTINATION_MUST_REMAIN'
        if existing:
            path.write_bytes(sentinel)
        arguments = {'document': value, 'format': 'png', 'destination': str(path), 'overwrite': True}
        key = self.current['id'] + '::reject-png'
        packet = self.runners[writer].exchange({key: {'operation': 'export', 'arguments': arguments}})[key]
        raw = packet['rawResponse']
        if writer == 'CLI':
            require(raw.get('ok') is False and raw.get('result') is None, 'Oversize PNG was not explicitly rejected')
            error = raw.get('error')
        else:
            tool = raw.get('result', {})
            require(tool.get('isError') is True, 'MCP oversize PNG was not explicitly rejected')
            error = tool.get('structuredContent', {}).get('error')
            texts = [part.get('text') for part in tool.get('content', []) if part.get('type') == 'text']
            require(len(texts) == 1 and json.loads(texts[0]) == error, 'Expected MCP error channels disagree')
        require(isinstance(error, dict) and error.get('code') == 'operation_error'
                and all(word in error.get('message', '') for word in ('PNG', 'pages')),
                'PNG export failed for a different reason than the one-page limit')
        self.current['steps'].append(dict(packet, protocol=writer, phase='reject-png',
                                          expectedRejection=True, error=error))
        self.check(path.read_bytes() == sentinel if existing else not path.exists(),
                   'A failed PNG export changed its destination')
        self.render_attempts += 1

    def render(self, writer, value, format_name, *, graph=False):
        path = self.path('actual-render.' + format_name)
        extras = {}
        included = [entry['id'] for entry in value['blocks']]
        if graph:
            extras = {'expression': 'x^2-1', 'blockID': value['blocks'][0]['id'],
                      'bounds': {'xMin': -2, 'xMax': 2, 'yMin': -2, 'yMax': 4}}
        self.render_attempts += 1
        data = self.export(writer, 'render', value, format_name, path,
                           complete=False, editable=False, scope='graph' if graph else 'document',
                           included=included, **extras)
        return path, data

    def rendered_readback(self, path, original, writer, reader):
        format_name = path.suffix[1:]
        imported = self.request(reader, 'rendered-import', 'import',
                                {'format': format_name, 'path': str(path), 'title': 'Rendered native output'})
        require(isinstance(imported, dict) and len(imported.get('blocks', [])) == 1, 'Rendered file import returned no image')
        entry = imported['blocks'][0]
        self.check(entry.get('kind') == 'image' and entry.get('source') == '',
                   'Rendered output was misrepresented as editable formula source')
        self.check(entry.get('asset', {}).get('mimeType') == ('image/png' if format_name == 'png' else 'application/pdf'),
                   'Rendered attachment MIME type differs')
        self.check(base64.b64decode(entry.get('asset', {}).get('data', ''), validate=True) == original,
                   'Rendered bytes changed during import')
        self.save_reopen(imported, writer, reader, 'rendered')

    def asset_render(self, source_kind, format_name, assets, fixture, writer, reader):
        original = assets[source_kind]
        source = self.path('input.' + source_kind)
        source.write_bytes(original)
        source_report = self.inspect(source, 'source')
        if source_kind == 'png':
            direction = source_y_direction(source_report)
            reference = {'input': str(source), 'inputSHA256': digest(source),
                         'pixelYDirection': direction, 'inspection': source_report}
            prior = self.png_orientation_references.get(writer)
            require(prior is None or prior['pixelYDirection'] == direction,
                    'Actual original PNG inspections disagree about vertical orientation')
            self.png_orientation_references[writer] = reference
        imported = self.request(reader, 'source-import', 'import',
                                {'format': source_kind, 'path': str(source), 'title': 'Native source asset'})
        require(isinstance(imported, dict) and len(imported.get('blocks', [])) == 1, 'Source asset import failed')
        source_entry = imported['blocks'][0]
        self.check(source_entry.get('kind') == 'image' and source_entry.get('source') == '',
                   'Original asset was misrepresented as editable mathematical source')
        self.check(source_entry.get('asset', {}).get('mimeType') == ('image/png' if source_kind == 'png' else 'application/pdf'),
                   'Original asset MIME type changed')
        self.check(base64.b64decode(source_entry.get('asset', {}).get('data', ''), validate=True) == original,
                   'Original source bytes changed')
        restored = self.save_reopen(imported, writer, reader, 'source')
        if source_kind == 'pdf':
            self.reject_png(writer, restored, 'multipage-input', existing=False)
        path, data = self.render(writer, restored, format_name)
        rendered = self.inspect(path, 'rendered')
        if source_kind == 'png':
            validate_quadrants(source_report, rendered)
            if format_name == 'pdf':
                self.check(rendered.get('pageCount') == 1, 'Single PNG asset unexpectedly changed the PDF page count')
        else:
            markers = fixture['assets']['pdf']['pages']
            validate_pdf(source_report, markers, len(markers))
            validate_pdf(rendered, markers, len(markers))
        self.rendered_readback(path, data, writer, reader)

    def graph_render(self, format_name, writer, reader):
        entry = block('native-parabola', 'plot2D', 'x^2-1')
        entry['style']['opacity'] = 1
        value = document('native-parabola', [entry])
        value['title'] = 'Native graph'
        path, data = self.render(writer, value, format_name, graph=True)
        report = self.inspect(path, 'graph')
        if format_name == 'pdf':
            self.check(report.get('pageCount') == 1, 'One graph unexpectedly needs multiple PDF pages')
        reference = self.png_orientation_references.get(writer)
        require(reference is not None, 'The original PNG orientation inspection did not complete for this protocol direction')
        self.current['pixelOrientationReference'] = reference
        self.current['pixelShapeReference'] = validate_graph(report, reference['pixelYDirection'])
        self.rendered_readback(path, data, writer, reader)

    def pagination(self, writer, reader):
        lines = ['AXIOM_NATIVE_ROW_' + str(index).zfill(3) for index in range(120)]
        value = document('native-pagination', [block('notes', 'note', '\n'.join(lines))])
        value['title'] = 'Native pagination'
        self.reject_png(writer, value, 'preserved', existing=True)
        path, data = self.render(writer, value, 'pdf')
        report = self.inspect(path, 'pages')
        validate_pdf(report, [lines[0], lines[-1]], 2)
        self.rendered_readback(path, data, writer, reader)


def verifier_self_test():
    def png(image):
        return {'schemaVersion': 1, 'kind': 'png', 'frameCount': 1, 'image': image}
    def image(width=1200, height=900):
        return {'width': width, 'height': height, 'nonWhitePixelCount': 2000,
                'colors': {}, 'graphColumns': []}
    source, target = image(8, 6), image()
    for name, x, y in [('red', 1.5, 1), ('green', 5.5, 1), ('blue', 1.5, 4), ('yellow', 5.5, 4)]:
        source['colors'][name] = {'count': 12, 'centroidX': x, 'centroidY': y}
        target['colors'][name] = {'count': 120000, 'centroidX': 40 + 100*x, 'centroidY': 40 + 100*y}
    graph = image()
    graph['colors']['graph'] = {'count': 4000, 'minX': 100, 'maxX': 1100, 'minY': 100, 'maxY': 500}
    graph['graphColumns'] = [{'count': 100, 'centroidX': 100 + 1000*(index + 0.5)/32,
                              'centroidY': 500 - 400*(2*(index + 0.5)/32 - 1)**2} for index in range(32)]
    pdf = {'schemaVersion': 1, 'kind': 'pdf', 'pageCount': 2, 'text': 'FIRST LAST',
           'pages': [{'index': 0, 'text': 'FIRST', 'image': image()},
                     {'index': 1, 'text': 'LAST', 'image': image()}]}
    count = 0
    validate_quadrants(png(source), png(target)); count += 1
    orientation = source_y_direction(png(source))
    validate_graph(png(graph), orientation); count += 1
    validate_pdf(pdf, ['FIRST', 'LAST'], 2); count += 1
    # A different native bitmap origin is valid when both the source and graph
    # use it. Calibrate from actual input pixels instead of assuming an origin.
    opposite_source, opposite_graph = copy.deepcopy(source), copy.deepcopy(graph)
    for cell in opposite_source['colors'].values():
        cell['centroidY'] = 5 - cell['centroidY']
    for cell in opposite_graph['graphColumns']:
        cell['centroidY'] = 600 - cell['centroidY']
    validate_graph(png(opposite_graph), source_y_direction(png(opposite_source))); count += 1
    def rejected(operation):
        nonlocal count
        try:
            operation()
        except (ValueError, KeyError, TypeError):
            count += 1
            return
        raise ValueError('Verifier accepted an intentionally incomplete or wrong observation')
    missing = copy.deepcopy(target); missing['colors']['red']['count'] = 0
    rejected(lambda: validate_quadrants(png(source), png(missing)))
    flipped = copy.deepcopy(target)
    for item in flipped['colors'].values():
        item['centroidY'] = 800 - item['centroidY']
    rejected(lambda: validate_quadrants(png(source), png(flipped)))
    wrong_size = copy.deepcopy(target); wrong_size['width'] = 1
    rejected(lambda: validate_quadrants(png(source), png(wrong_size)))
    blank = copy.deepcopy(graph); blank['colors']['graph']['count'] = 0
    rejected(lambda: validate_graph(png(blank), orientation))
    flat = copy.deepcopy(graph)
    for cell in flat['graphColumns']:
        cell['centroidY'] = 200
    rejected(lambda: validate_graph(png(flat), orientation))
    line = copy.deepcopy(graph)
    for index, cell in enumerate(line['graphColumns']):
        cell['centroidY'] = 100 + index*12
    rejected(lambda: validate_graph(png(line), orientation))
    nan = copy.deepcopy(graph); nan['graphColumns'][4]['centroidY'] = float('nan')
    rejected(lambda: validate_graph(png(nan), orientation))
    # This was a real verifier false positive before the orientation check:
    # abs(coefficient) alone accepted the upside-down parabola.
    rejected(lambda: validate_graph(png(opposite_graph), orientation))
    fewer = copy.deepcopy(pdf); fewer['pages'] = fewer['pages'][:1]; fewer['pageCount'] = 1
    rejected(lambda: validate_pdf(fewer, ['FIRST', 'LAST'], 2))
    textless = copy.deepcopy(pdf); textless['text'] = ''
    rejected(lambda: validate_pdf(textless, ['FIRST', 'LAST'], 2))
    blank_page = copy.deepcopy(pdf); blank_page['pages'][1]['image']['nonWhitePixelCount'] = 0
    rejected(lambda: validate_pdf(blank_page, ['FIRST', 'LAST'], 2))
    return {'selfTestCases': count, 'passed': True, 'nativeRenderingExecuted': False,
            'scope': 'Synthetic verifier rejection controls only; no product rendering or native API was executed.'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--app', type=Path, help='Use both actual helpers in APP/Contents/Helpers')
    group.add_argument('--binary-dir', type=Path, help='Default: .build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    if args.self_test:
        print(json.dumps(verifier_self_test()))
        return 0
    output = args.output.resolve()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(),
               'sourceCommit': None, 'verificationIssues': [], 'results': [], 'passed': False,
               'nativeRenderingExecuted': False,
               'scope': 'Actual PNG/PDF helpers, native decoded pixels/pages and explicit document saves. Native UI autosave, accessibility and full product acceptance are not established.'}
    harness = None
    try:
        head = git_metadata('rev-parse', 'HEAD')
        require(re.fullmatch('[0-9a-f]{40}', head) is not None, 'Actual source SHA is missing')
        receipt.update(sourceCommit=head, sourceFingerprint=source_fingerprint(),
                       worktreeChanges=git_metadata('status', '--porcelain').splitlines())
        require(platform.system() == 'Darwin', 'This gate requires actual macOS ImageIO, Core Graphics and PDFKit; a portable run cannot pass it')
        require(platform.machine() == 'arm64', 'Target native evidence requires Apple Silicon arm64, not an Intel or translated verifier process')
        environment = {'platformMacVersion': platform.mac_ver()[0], 'architecture': platform.machine(),
                       'pythonVersion': platform.python_version(), 'commands': []}
        receipt['nativeEnvironment'] = environment
        probes = [('system', ['sw_vers', '-productVersion']),
                  ('xcode', ['xcodebuild', '-version']),
                  ('sdk', ['xcrun', '--sdk', 'macosx', '--show-sdk-version']),
                  ('swift', ['xcrun', '--sdk', 'macosx', 'swift', '--version'])]
        for name, command in probes:
            probe = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=30)
            environment['commands'].append({'name': name, 'command': command, 'exitCode': probe.returncode,
                                             'stdout': probe.stdout, 'stderr': probe.stderr})
            require(probe.returncode == 0, 'Cannot record the actual native ' + name + ' environment')
            environment[name] = probe.stdout.strip()
        require(re.fullmatch(r'27(?:\.\d+){0,2}', environment['system']) is not None
                and environment['platformMacVersion'] == environment['system'],
                'This acceptance gate requires actual macOS 27; another system cannot supply target evidence')
        require(re.search(r'^Xcode 27(?:\.\d+)*(?:\s|$)', environment['xcode']) is not None,
                'This acceptance gate requires the selected Xcode 27')
        require(re.fullmatch(r'27(?:\.\d+){0,2}', environment['sdk']) is not None,
                'This acceptance gate requires the actual selected macOS 27 SDK')
        binary = ((args.app.resolve() / 'Contents/Helpers') if args.app else
                  (args.binary_dir or ROOT / '.build/debug').resolve())
        receipt['binaryDirectory'] = str(binary)
        if args.app:
            receipt['app'] = str(args.app.resolve())
        receipt['binarySHA256'] = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
        # Installed helpers live beside Contents/Resources, whereas a
        # SwiftPM debug program keeps its resource bundles in the binary directory.
        resources = binary.parent / 'Resources' if args.app else binary
        receipt['resourceDirectory'] = str(resources)
        receipt['adjacentResourceSHA256'] = adjacent_resources(resources)
        for stem in ['Axiom_AxiomVersion.', 'Axiom_AxiomDocument.']:
            require(any(name.startswith(stem) for name in receipt['adjacentResourceSHA256']),
                    'Missing installed resource bundle ' + stem)
        receipt['scriptSHA256'] = {str(path.relative_to(ROOT)): digest(path) for path in
                                  [Path(__file__), INSPECTOR, FIXTURE, ROOT / 'script/test_format_roundtrip_reference.py',
                                   ROOT / 'script/test_formula_context_reference.py', ROOT / 'script/test_list_control_reference.py',
                                   ROOT / 'script/release_gate.py', ROOT / 'script/version.py']}
        actual = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT,
                                capture_output=True, text=True, timeout=30)
        receipt['versionTranscript'] = {'exitCode': actual.returncode, 'stdout': actual.stdout, 'stderr': actual.stderr}
        require(actual.returncode == 0 and not actual.stderr.strip(), 'Actual helper version failed')
        actual_version = json.loads(actual.stdout)
        receipt['version'] = actual_version
        require(actual_version.get('version') == version()['semver']
                and actual_version.get('build') == str(version()['build']), 'Actual executable version differs from source')
        directory = output.parent / 'runs' / uuid.uuid4().hex
        directory.mkdir(parents=True, exist_ok=True)
        inspector = directory / 'NativeFormatInspector'
        command = ['xcrun', '--sdk', 'macosx', 'swiftc', '-parse-as-library', '-swift-version', '6',
                   '-target', 'arm64-apple-macosx27.0', '-O',
                   str(INSPECTOR), '-framework', 'CoreGraphics', '-framework', 'ImageIO',
                   '-framework', 'PDFKit', '-framework', 'UniformTypeIdentifiers', '-o', str(inspector)]
        compilation = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=180)
        receipt['inspectorCompilation'] = {'command': command, 'exitCode': compilation.returncode,
                                          'stdout': compilation.stdout, 'stderr': compilation.stderr}
        require(compilation.returncode == 0 and inspector.is_file(), 'Actual native inspector did not compile')
        receipt['inspectorSHA256'] = digest(inspector)
        fixture = json.loads(FIXTURE.read_text())
        assets = fixture_assets(fixture)
        harness = NativeInterchange(binary, actual_version, directory, inspector)
        tail = ['rendered-import', 'rendered-save', 'rendered-open']
        for writer, reader in [('CLI', 'MCP'), ('MCP', 'CLI')]:
            direction = writer.lower() + '-to-' + reader.lower()
            for source_kind, format_name in [('png', 'png'), ('png', 'pdf'), ('pdf', 'pdf')]:
                phases = ['source-import', 'source-save', 'source-open']
                if source_kind == 'pdf':
                    phases += ['reject-png']
                phases += ['render'] + tail
                harness.native_case(direction + '-asset-' + source_kind + '-to-' + format_name,
                                    'original-asset-native-render', writer, reader, phases, 2,
                                    lambda: harness.asset_render(source_kind, format_name, assets, fixture, writer, reader))
            for format_name in ('png', 'pdf'):
                harness.native_case(direction + '-graph-' + format_name, 'native-graph-render',
                                    writer, reader, ['render'] + tail, 1,
                                    lambda: harness.graph_render(format_name, writer, reader))
            harness.native_case(direction + '-pagination', 'native-pagination-and-preserved-destination',
                                writer, reader, ['reject-png', 'render'] + tail, 1,
                                lambda: harness.pagination(writer, reader))
        receipt['results'] = harness.results
        receipt['nativeRenderingExecuted'] = harness.render_attempts > 0
        receipt['nativeRenderAttempts'] = harness.render_attempts
        receipt['rawTranscripts'] = {name: runner.transcripts for name, runner in harness.runners.items()}
        require(len(harness.results) == EXPECTED_CASES and len({row['id'] for row in harness.results}) == EXPECTED_CASES,
                'Required native case identities are missing')
        require(git_metadata('rev-parse', 'HEAD') == head and source_fingerprint() == receipt['sourceFingerprint'],
                'Source changed during native verification')
        require(all(digest(binary / name) == value for name, value in receipt['binarySHA256'].items())
                and adjacent_resources(resources) == receipt['adjacentResourceSHA256'], 'Actual helpers/resources changed during verification')
        require(all(digest(ROOT / path) == value for path, value in receipt['scriptSHA256'].items()),
                'Native verifier or fixed inputs changed during verification')
        receipt['files'] = [{'path': str(path.relative_to(output.parent)), 'bytes': path.stat().st_size, 'sha256': digest(path)}
                            for path in sorted(directory.rglob('*')) if path.is_file()]
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
        if harness:
            receipt['results'] = harness.results
            receipt['nativeRenderingExecuted'] = harness.render_attempts > 0
            receipt['rawTranscripts'] = {name: runner.transcripts for name, runner in harness.runners.items()}
    receipt['caseCount'] = len(receipt['results'])
    receipt['passedCases'] = sum(row['passed'] for row in receipt['results'])
    receipt['failedCases'] = [row['id'] for row in receipt['results'] if not row['passed']]
    receipt['passed'] = not receipt['verificationIssues'] and receipt['caseCount'] == receipt['passedCases'] == EXPECTED_CASES and receipt['nativeRenderingExecuted']
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('sourceCommit', 'caseCount', 'passedCases', 'failedCases',
                                                  'verificationIssues', 'nativeRenderingExecuted', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
