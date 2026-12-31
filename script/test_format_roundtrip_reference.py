#!/usr/bin/env python3
"""Exercise real cross-protocol file interchange and retain every original file."""
import argparse
import base64
import csv
from datetime import datetime, timezone
import io
import json
import math
from pathlib import Path
import platform
import re
import struct
import subprocess
import uuid
import xml.etree.ElementTree as ET
import zlib

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/FormatRoundtrip.json'
OUTPUT = ROOT / 'artifacts/format-roundtrip/ReferenceResults.json'
MIME = {'svg': 'image/svg+xml', 'png': 'image/png', 'pdf': 'application/pdf'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def identifier(role):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-format-roundtrip/' + role)).upper()


def fixture_assets(fixture):
    """Generate small original input assets, never replacement product output."""
    spec = fixture['assets']['png']
    width, height = spec['width'], spec['height']
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            quadrant = (2 if y >= height // 2 else 0) + (1 if x >= width // 2 else 0)
            raw.extend(spec['quadrants'][quadrant])
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(bytes(raw))) + chunk(b'IEND', b'')
    pages = fixture['assets']['pdf']['pages']
    box = ' '.join(str(value) for value in fixture['assets']['pdf']['mediaBox'])
    page_ids = [4 + 2 * index for index in range(len(pages))]
    objects = [b'<< /Type /Catalog /Pages 2 0 R >>',
               ('<< /Type /Pages /Count %d /Kids [%s] >>' %
                (len(pages), ' '.join(str(value) + ' 0 R' for value in page_ids))).encode(),
               b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>']
    for index, text in enumerate(pages):
        require(re.fullmatch('[A-Z_]+', text) is not None, 'The original PDF fixture text must be literal ASCII')
        objects.append(('<< /Type /Page /Parent 2 0 R /MediaBox [%s] '
                        '/Resources << /Font << /F1 3 0 R >> >> /Contents %d 0 R >>' %
                        (box, page_ids[index] + 1)).encode())
        stream = ('BT /F1 16 Tf 20 180 Td (' + text + ') Tj ET\n'
                  '0.1 0.4 0.8 rg 20 30 100 80 re f\n').encode()
        objects.append(('<< /Length %d >>\nstream\n' % len(stream)).encode() + stream + b'endstream')
    pdf = bytearray(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n')
    offsets = [0]
    for index, data in enumerate(objects, 1):
        offsets.append(len(pdf))
        pdf.extend(('%d 0 obj\n' % index).encode() + data + b'\nendobj\n')
    start = len(pdf)
    pdf.extend(('xref\n0 %d\n0000000000 65535 f \n' % (len(objects) + 1)).encode())
    for offset in offsets[1:]:
        pdf.extend(('%010d 00000 n \n' % offset).encode())
    pdf.extend(('trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n' %
                (len(objects) + 1, start)).encode())
    return {'svg': fixture['assets']['svg'].encode('utf-8'), 'png': png, 'pdf': bytes(pdf)}


def block(role, kind='expression', source='', **extra):
    value = {'id': identifier('block/' + role), 'kind': kind, 'title': role, 'source': source,
             'enabled': True, 'style': {'color': '#3264C8', 'lineWidth': 2.5, 'opacity': 0.75}}
    value.update(extra)
    return value


def document(role, blocks):
    return {'schemaVersion': 1, 'id': identifier('document/' + role),
            'revision': identifier('revision/' + role), 'title': '格式往返 ' + role + ' & \\ 😀',
            'mode': 'professional', 'blocks': blocks, 'variables': {'a': 1.5},
            'settings': {'angleMode': 'degrees', 'precision': 80, 'xMin': -2, 'xMax': 2,
                         'yMin': -2, 'yMax': 4, 'zMin': -3, 'zMax': 3, 'showGrid': True,
                         'notebookColumns': 2, 'randomSeed': '18446744073709551615'}}


def complete_document(variant, assets):
    fence = chr(96) * 3
    note = '原始笔记\n' + fence + 'text\n$$literal$$\n' + fence + '\ncafé / cafe\u0301; 末尾空白  \r\n'
    blocks = [block(variant + '/note', 'note', note, column=1),
              block(variant + '/table', 'table', table={'columns': ['name', 'unit', 'value'],
                    'rows': [['中文', 'm/s', '1/3'], ['comma, quote"', 'cm', 'line\r\nnext']]}),
              block(variant + '/action', 'action', 'a -> a+1', timerInterval=0.25)]
    for kind, data in assets.items():
        blocks.append(block(variant + '/' + kind, 'image',
                            asset={'name': '原始 附件.' + kind, 'mimeType': MIME[kind],
                                   'data': base64.b64encode(data).decode('ascii')}))
    if variant == 'mixed':
        blocks += [block(variant + '/function', source='f(t)=t^2+1'),
                   block(variant + '/value', source='f(3)'),
                   block(variant + '/graph', 'plot2D', 'x^2-1')]
    return document(variant, blocks)


def table_value(document_value):
    require(isinstance(document_value, dict), 'Import did not return a workspace')
    blocks = document_value.get('blocks')
    require(isinstance(blocks, list) and len(blocks) == 1 and blocks[0].get('kind') == 'table',
            'Table import must return exactly one editable table')
    table = blocks[0].get('table')
    require(isinstance(table, dict), 'Table data is missing')
    return {'columns': table.get('columns'), 'rows': table.get('rows')}


def independent_table(data, format_name):
    # A file-level BOM is distinct from a U+FEFF inside a quoted cell.
    text = data.decode('utf-8-sig')
    records = list(csv.reader(io.StringIO(text, newline=''),
                              delimiter=',' if format_name == 'csv' else '\t', strict=True))
    if not records:
        return {'columns': [], 'rows': []}
    require(all(len(row) == len(records[0]) for row in records), 'Independent CSV/TSV row widths differ')
    return {'columns': records[0], 'rows': records[1:]}


class Interchange:
    def __init__(self, binary, actual_version, directory):
        self.runners = {name: ProtocolRunner(binary, name, actual_version) for name in ('CLI', 'MCP')}
        self.directory = directory
        self.results = []
        self.current = None

    def case(self, name, category, writer, reader, expected_phases, operation):
        row = {'id': name, 'category': category, 'writer': writer, 'reader': reader,
               'issues': [], 'steps': [], 'expectedPhases': expected_phases}
        self.current = row
        try:
            operation()
        except Exception as error:
            row['issues'].append(type(error).__name__ + ': ' + str(error))
        phases = [step['phase'] for step in row['steps']]
        if phases != expected_phases:
            row['issues'].append('Required operation phases did not all execute: ' + repr(phases))
        row['passed'] = not row['issues']
        self.results.append(row)
        self.current = None

    def request(self, protocol, phase, operation, arguments):
        key = self.current['id'] + '::' + phase
        packet = self.runners[protocol].exchange({key: {'operation': operation, 'arguments': arguments}})[key]
        self.current['steps'].append(dict(packet, protocol=protocol, phase=phase))
        require(not packet['issues'], '; '.join(packet['issues']))
        return packet['value']

    def check(self, condition, message):
        if not condition:
            self.current['issues'].append(message)

    def path(self, filename):
        path = self.directory / self.current['id'] / filename
        path.parent.mkdir(parents=True, exist_ok=True)
        return path

    def export(self, protocol, phase, doc, format_name, path, *, complete, editable, scope, included, **extra):
        response = self.request(protocol, phase, 'export',
                                dict(document=doc, format=format_name, destination=str(path), **extra))
        require(isinstance(response, dict), 'Export response is not structured metadata')
        self.check(response.get('path') == str(path), 'Export path differs')
        self.check(response.get('completeDocument') is complete, 'Export completeness declaration differs')
        self.check(response.get('editableMathematicalSource') is editable, 'Export editability declaration differs')
        self.check(response.get('scope') == scope, 'Export scope differs')
        self.check(response.get('includedBlockIDs') == included, 'Export block identities differ')
        self.check(isinstance(response.get('representation'), str) and bool(response['representation']),
                   'Export representation is missing')
        data = path.read_bytes()
        self.check(type(response.get('bytes')) in (int, float) and response['bytes'] == len(data),
                   'Export byte count differs from the actual file')
        return data

    def editable(self, doc, format_name, writer, reader):
        path = self.path('complete.' + format_name)
        data = self.export(writer, 'export', doc, format_name, path, complete=True, editable=True,
                           scope='document', included=[b['id'] for b in doc['blocks']])
        if format_name == 'mathml':
            self.check(ET.fromstring(data).tag == '{http://www.w3.org/1998/Math/MathML}math',
                       'The actual MathML document is not a namespaced XML math element')
        restored = self.request(reader, 'import', 'import', {'format': format_name, 'path': str(path)})
        self.check(restored == doc, 'Complete workspace fields or original asset bytes changed')
        persisted = self.path('restored.axiom')
        self.export(reader, 'export-restored', restored, 'json', persisted, complete=True, editable=True,
                    scope='document', included=[b['id'] for b in doc['blocks']])
        reopened = self.request(writer, 'reopen', 'import', {'format': 'json', 'path': str(persisted)})
        self.check(reopened == doc, 'Cross-protocol file reopen changed the complete workspace')

    def table(self, spec, format_name, writer, reader):
        expected = {'columns': spec['columns'], 'rows': spec['rows']}
        entry = block('table/' + spec['id'], 'table', table=expected)
        doc = document('table/' + spec['id'], [entry])
        path = self.path('cells.' + format_name)
        data = self.export(writer, 'export', doc, format_name, path, complete=False, editable=True,
                           scope='block', included=[entry['id']], blockID=entry['id'])
        try:
            self.check(independent_table(data, format_name) == expected,
                       'Independent CSV/TSV parsing changed exact cell scalars')
        except (UnicodeError, csv.Error, ValueError) as error:
            self.current['issues'].append('Independent CSV/TSV parser: ' + str(error))
        restored = self.request(reader, 'import', 'import', {'format': format_name, 'path': str(path)})
        self.check(table_value(restored) == expected, 'Imported table lost or changed exact cells')

    def foreign_table(self, spec, writer, reader):
        expected = {'columns': spec['columns'], 'rows': spec['rows']}
        path = self.path('foreign.' + spec['format'])
        data = spec['text'].encode('utf-8')
        path.write_bytes(data)
        require(independent_table(data, spec['format']) == expected,
                'The fixed foreign fixture differs from its independent table reference')
        restored = self.request(reader, 'import', 'import', {'format': spec['format'], 'path': str(path)})
        self.check(table_value(restored) == expected, 'Foreign table syntax or cell scalars changed')
        output = self.path('foreign-restored.' + spec['format'])
        exported = self.export(writer, 'export', restored, spec['format'], output, complete=False, editable=True,
                               scope='block', included=[restored['blocks'][0]['id']])
        self.check(independent_table(exported, spec['format']) == expected,
                   'Re-exported foreign cells differ from the independent reader')

    def asset(self, format_name, original, writer, reader):
        path = self.path('原始 附件.' + format_name)
        path.write_bytes(original)
        restored = self.request(reader, 'import', 'import', {'format': format_name, 'path': str(path)})
        require(isinstance(restored, dict) and isinstance(restored.get('blocks'), list)
                and len(restored['blocks']) == 1, 'Asset import did not return one block')
        entry = restored['blocks'][0]
        self.check(entry.get('kind') == 'image' and entry.get('source') == '',
                   'Asset import claimed an editable mathematical expression')
        asset = entry.get('asset', {})
        self.check(asset.get('mimeType') == MIME[format_name], 'Asset MIME type changed')
        self.check(asset.get('name') == path.name, 'Original asset name changed')
        self.check(base64.b64decode(asset.get('data', ''), validate=True) == original,
                   'Original asset bytes changed during import')
        output = self.path('embedded.axiom')
        self.export(writer, 'export', restored, 'json', output, complete=True, editable=True,
                    scope='document', included=[entry['id']])
        reopened = self.request(reader, 'reopen', 'import', {'format': 'json', 'path': str(output)})
        self.check(reopened == restored, 'Persisted asset workspace changed')

    def graph(self, spec, writer, reader):
        entry = block('rendered-graph', 'plot2D', spec['expression'])
        entry['style']['color'] = spec['color']
        doc = document('rendered-graph', [entry])
        path = self.path('graph.svg')
        data = self.export(writer, 'export', doc, 'svg', path, complete=False, editable=False,
                           scope='graph', included=[entry['id']], blockID=entry['id'], bounds=spec['bounds'])
        root = ET.fromstring(data)
        require(root.tag == '{http://www.w3.org/2000/svg}svg', 'Exported graph is not SVG XML')
        width, height = float(root.get('width', 'nan')), float(root.get('height', 'nan'))
        require(math.isfinite(width) and math.isfinite(height) and width > 0 and height > 0,
                'SVG dimensions are invalid')
        points = []
        for node in root.iter('{http://www.w3.org/2000/svg}polyline'):
            if node.get('stroke') == spec['color']:
                points += [tuple(map(float, value.split(','))) for value in node.get('points', '').split()]
        require(len(points) > 16 and all(len(point) == 2 and all(map(math.isfinite, point)) for point in points),
                'SVG did not contain a real sampled colored graph')
        bounds = spec['bounds']
        coordinates = [(x / width * (bounds['xMax'] - bounds['xMin']) + bounds['xMin'],
                        (1 - y / height) * (bounds['yMax'] - bounds['yMin']) + bounds['yMin']) for x, y in points]
        self.check(all(abs(y - (x*x - 1)) <= 1e-11 for x, y in coordinates),
                   'Exported SVG coordinates do not satisfy the independent parabola reference')
        self.check(abs(min(x for x, _ in coordinates) + 2) <= 1e-12
                   and abs(max(x for x, _ in coordinates) - 2) <= 1e-12
                   and any(abs(x) < 0.01 for x, _ in coordinates), 'SVG omitted required viewport samples')
        self.current['svgReference'] = {'pointCount': len(points),
                                       'maximumResidual': max(abs(y - (x*x - 1)) for x, y in coordinates)}
        restored = self.request(reader, 'import', 'import', {'format': 'svg', 'path': str(path)})
        require(isinstance(restored, dict) and len(restored.get('blocks', [])) == 1,
                'Rendered SVG import did not return one block')
        entry = restored['blocks'][0]
        self.check(entry.get('kind') == 'image' and entry.get('source') == '',
                   'Rendered SVG was misrepresented as editable mathematical source')
        self.check(base64.b64decode(entry.get('asset', {}).get('data', ''), validate=True) == data,
                   'The original rendered SVG bytes changed during import')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, output = args.binary_dir.resolve(), args.output.resolve()
    fixture = json.loads(FIXTURE.read_text())
    require(fixture.get('schemaVersion') == 1, 'Unknown fixed reference schema')
    head = git_metadata('rev-parse', 'HEAD')
    require(re.fullmatch('[0-9a-f]{40}', head) is not None, 'Actual source SHA is missing or malformed')
    fingerprint, fixture_hash, script_hash = source_fingerprint(), digest(FIXTURE), digest(Path(__file__))
    hashes = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
    resources = adjacent_resources(binary)
    version_call = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT,
                                  capture_output=True, text=True, timeout=30)
    verification = []
    actual_version = {}
    run_directory = output.parent / 'runs' / uuid.uuid4().hex
    run_directory.mkdir(parents=True, exist_ok=True)
    harness = None
    try:
        require(version_call.returncode == 0 and not version_call.stderr.strip(), 'Actual helper version call failed')
        actual_version = json.loads(version_call.stdout)
        require(actual_version.get('version') == version()['semver']
                and actual_version.get('build') == str(version()['build']),
                'Executable version differs from the checked-out source version')
        harness = Interchange(binary, actual_version, run_directory)
        assets = fixture_assets(fixture)
        for writer, reader in [('CLI', 'MCP'), ('MCP', 'CLI')]:
            direction = writer.lower() + '-to-' + reader.lower()
            for variant in ['mixed', 'without-expressions']:
                doc = complete_document(variant, assets)
                for format_name in fixture['editableFormats']:
                    harness.case(direction + '-' + variant + '-' + format_name, 'complete-editable', writer, reader,
                                 ['export', 'import', 'export-restored', 'reopen'],
                                 lambda: harness.editable(doc, format_name, writer, reader))
            for spec in fixture['tables']:
                for format_name in ['csv', 'tsv']:
                    harness.case(direction + '-' + spec['id'] + '-' + format_name, 'table-roundtrip', writer, reader,
                                 ['export', 'import'], lambda: harness.table(spec, format_name, writer, reader))
            for spec in fixture['foreignTables']:
                harness.case(direction + '-foreign-' + spec['id'], 'foreign-table', writer, reader,
                             ['import', 'export'], lambda: harness.foreign_table(spec, writer, reader))
            for format_name, original in assets.items():
                harness.case(direction + '-original-' + format_name, 'opaque-original-asset', writer, reader,
                             ['import', 'export', 'reopen'], lambda: harness.asset(format_name, original, writer, reader))
            harness.case(direction + '-rendered-svg', 'rendered-svg', writer, reader,
                         ['export', 'import'], lambda: harness.graph(fixture['graph'], writer, reader))
    except Exception as error:
        verification.append(type(error).__name__ + ': ' + str(error))
    rows = harness.results if harness else []
    if len(rows) != fixture['expectedCaseCount'] or len({row['id'] for row in rows}) != len(rows):
        verification.append('The required fixed case count or identity differs')
    if fingerprint != source_fingerprint() or head != git_metadata('rev-parse', 'HEAD'):
        verification.append('Source changed during actual interface verification')
    if fixture_hash != digest(FIXTURE) or script_hash != digest(Path(__file__)):
        verification.append('Fixed fixture or verifier changed during execution')
    if any(digest(binary / name) != value for name, value in hashes.items()) or resources != adjacent_resources(binary):
        verification.append('Actual helpers or their adjacent resources changed during execution')
    files = [{'path': str(path.relative_to(output.parent)), 'bytes': path.stat().st_size, 'sha256': digest(path)}
             for path in sorted(run_directory.rglob('*')) if path.is_file()]
    passed = sum(row['passed'] for row in rows)
    receipt = {'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': head, 'sourceFingerprint': fingerprint,
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'system': platform.system(), 'architecture': platform.machine(),
               'version': actual_version, 'binarySHA256': hashes, 'adjacentResourceSHA256': resources,
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': fixture_hash,
               'scriptSHA256': script_hash, 'reference': fixture['reference'],
               'caseCount': len(rows), 'passedCases': passed, 'failedCases': [row['id'] for row in rows if not row['passed']],
               'verificationIssues': verification, 'passed': not verification and passed == fixture['expectedCaseCount'],
               'nativeRenderingExecuted': False, 'nativePending': fixture['nativeScope'],
               'files': files, 'results': rows, 'versionTranscript': {'exitCode': version_call.returncode,
                   'stdout': version_call.stdout, 'stderr': version_call.stderr},
               'rawTranscripts': {name: runner.transcripts for name, runner in harness.runners.items()} if harness else {}}
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('sourceCommit', 'caseCount', 'passedCases',
                                                  'failedCases', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
