#!/usr/bin/env python3
"""Exercise the student input/analysis/plot/save/reopen workflow through real helpers.

Inputs are typed Unicode expressions, not OCR results. Each request starts a
new process. Native editor interaction and visual acceptance remain separate.
"""
import argparse
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import json
import math
from pathlib import Path
import platform
import subprocess
import sys
import time
import traceback
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
EXPRESSIONS = ['y=(x²−4)/2', 'y=x+2']
EXPECTED_INTERSECTIONS = {('-2', '0'), ('4', '6')}
BOUNDS = {'xMin': -3, 'xMax': 5, 'yMin': -3, 'yMax': 12}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def canonical_hash(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode()).hexdigest()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def reference_y(index, x):
    # Independent rational arithmetic over each actual returned binary64 x.
    exact = Fraction.from_float(float(x))
    return (exact * exact - 4) / 2 if index == 0 else exact + 2


def check_intersections(result):
    comparisons = result.get('comparisons', [])
    require(len(comparisons) == 1, 'Automatic analysis omitted the comparison')
    comparison = comparisons[0]
    require(comparison.get('expression') == EXPRESSIONS[1], 'The comparison expression changed')
    solution, points = comparison.get('solution', {}), comparison.get('points', [])
    require(solution.get('status') == 'finite' and solution.get('isComplete') is True,
            'The analytic intersection solution is not complete in the requested interval')
    require(set(solution.get('exactRoots', [])) == {'-2', '4'} and len(points) == 2,
            'The shared analysis did not discover exactly the two expected intersections')
    require({(point.get('exactX'), point.get('exactY')) for point in points} == EXPECTED_INTERSECTIONS,
            'Automatically discovered exact coordinates differ')
    for point in points:
        x, y = Fraction(point['exactX']), Fraction(point['exactY'])
        require((x*x-4)/2 == y == x+2, 'An intersection fails independent exact substitution')
        require(point.get('isProven') is True and point.get('locationIsApproximate') is False and
                point.get('kind') == 'intersection' and point.get('x') == float(x) and point.get('y') == float(y),
                'Intersection proof or display coordinates were not retained')
    return {'points': points, 'solution': solution, 'independentEquation': 'x²−2x−8=(x+2)(x−4)=0',
            'independentSubstitutionPassed': True}


def check_plot(result, index):
    require(result.get('kind') == 'curve', 'Expected the actual scalar 2D curve')
    curve = result.get('curve', {})
    segments = curve.get('segments', [])
    points = [point for segment in segments for point in segment]
    require(len(points) >= 17 and curve.get('evaluationCount', 0) > 0, 'Missing actual graph samples')
    require(result.get('bounds') == BOUNDS, 'Graph viewport changed')
    for point in points:
        x, y = point.get('x'), point.get('y')
        require(type(x) in (int, float) and type(y) in (int, float) and math.isfinite(x) and math.isfinite(y),
                'A graph sample is not finite')
        require(BOUNDS['xMin'] <= x <= BOUNDS['xMax'], 'Sample lies outside its x interval')
        require(Fraction.from_float(float(y)) == reference_y(index, x),
                'A returned curve sample differs from the independent exact equation')
    require(min(point['x'] for point in points) == BOUNDS['xMin'] and
            max(point['x'] for point in points) == BOUNDS['xMax'], 'The graph omitted an interval endpoint')
    return {'pointCount': len(points), 'segmentCount': len(segments),
            'allSamplesMatchIndependentEquationExactly': True, 'geometrySHA256': canonical_hash(curve),
            'evaluationCount': curve['evaluationCount'], 'warnings': curve.get('warnings', [])}


def check_svg(path, index):
    raw = Path(path).read_bytes()
    root = ET.fromstring(raw)
    namespace = {'svg': 'http://www.w3.org/2000/svg'}
    require(root.tag == '{http://www.w3.org/2000/svg}svg', 'Export is not an SVG document')
    require(root.findtext('svg:title', namespaces=namespace) == EXPRESSIONS[index], 'SVG lost the Unicode source title')
    width, height = float(root.attrib['width']), float(root.attrib['height'])
    polylines = root.findall('.//svg:polyline', namespace)
    vertices = [tuple(map(float, pair.split(','))) for line in polylines for pair in line.attrib['points'].split()]
    require(len(vertices) >= 17, 'SVG contains no usable sampled mathematical graph')
    maximum_residual = 0.0
    for pixel_x, pixel_y in vertices:
        x = BOUNDS['xMin'] + pixel_x/width*(BOUNDS['xMax']-BOUNDS['xMin'])
        y = BOUNDS['yMax'] - pixel_y/height*(BOUNDS['yMax']-BOUNDS['yMin'])
        expected = float(reference_y(index, x))
        residual = abs(y-expected)
        # SVG is a rendered pixel projection, so inversion adds binary64
        # roundoff. Engine samples above are required to match exactly.
        require(residual <= max(1e-12, 64*math.ulp(expected)), 'Rendered SVG vertex fails the independent equation')
        maximum_residual = max(maximum_residual, residual)
    return {'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest(), 'polylineCount': len(polylines),
            'vertexCount': len(vertices), 'maximumInverseProjectionResidual': maximum_residual,
            'editableMathematicalSource': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/student-workflow')
    parser.add_argument('--source-root', type=Path, default=ROOT,
                        help='Source checkout associated with these binaries; record its actual metadata separately from the harness')
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    require(not (output/'Results.json').exists(), 'Use a fresh output directory to retain earlier evidence')
    binary = args.binary_dir.resolve()
    source_root = args.source_root.resolve()
    receipt = {'schemaVersion': 1, 'status': 'running', 'startedAtUTC': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(), 'inputMethod': 'typed-unicode',
               'sourceExpressions': EXPRESSIONS, 'correction': 'not-required; original Unicode source retained',
               'recognitionExecuted': False, 'nativeUIAcceptance': 'not-run', 'physicalMacAcceptance': 'not-run',
               'commands': [], 'workflows': [], 'harnessSHA256': sha256(__file__),
               'scope': 'Actual CLI/MCP input, shared automatic intersection analysis, exact sample checks, '
                        'editable document persistence, fresh-process reopening and independent SVG geometry/hash checks. '
                        'Each protocol creates a separate synthetic document and the other protocol reads that same file. '
                        'Two individual graph SVG exports are checked; this does not establish the native combined graph UI.'}

    def execute(argv, *, stdin=None, cwd=source_root):
        command = {'argv': list(map(str, argv)), 'cwd': str(cwd), 'stdin': stdin,
                   'startedAtUTC': datetime.now(timezone.utc).isoformat()}
        receipt['commands'].append(command)
        start = time.monotonic()
        process = subprocess.Popen(command['argv'], cwd=cwd, stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        command['processID'] = process.pid
        try:
            stdout, stderr = process.communicate(stdin, timeout=90)
        except subprocess.TimeoutExpired:
            process.kill()
            stdout, stderr = process.communicate()
            command.update(timedOut=True, stdout=stdout, stderr=stderr, exitCode=process.returncode)
            raise
        command.update(stdout=stdout, stderr=stderr, exitCode=process.returncode,
                       elapsedSeconds=time.monotonic()-start)
        require(process.returncode == 0, 'Actual helper command failed; inspect preserved stdout/stderr')
        return stdout

    def call(protocol, operation, arguments, folder):
        if protocol == 'CLI':
            raw = execute([binary/'axiom', '--root', folder, 'request', '-'], cwd=folder,
                          stdin=json.dumps({'operation': operation, 'arguments': arguments}, ensure_ascii=False))
            return json.loads(raw)
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                     'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                                'clientInfo': {'name': 'axiom-student-workflow', 'version': '1'}}},
                    {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
                    {'jsonrpc': '2.0', 'id': 'student', 'method': 'tools/call',
                     'params': {'name': operation, 'arguments': arguments}}]
        raw = execute([binary/'axiom-mcp', '--root', folder], cwd=folder,
                      stdin=''.join(json.dumps(message, ensure_ascii=False)+'\n' for message in messages))
        replies = [json.loads(line) for line in raw.splitlines()]
        require(len(replies) == 2 and {reply.get('id') for reply in replies} == {'initialize', 'student'},
                'MCP omitted or duplicated a response')
        mapped = {reply['id']: reply['result'] for reply in replies}
        require(mapped['initialize']['serverInfo']['version'] == receipt['actualVersion']['version'], 'MCP version differs')
        tool = mapped['student']
        require(tool.get('isError') is False, 'MCP returned an operation error')
        result = tool['structuredContent']
        texts = [block['text'] for block in tool.get('content', []) if block.get('type') == 'text']
        require(len(texts) == 1 and json.loads(texts[0]) == result, 'MCP structured/text content differs')
        return result

    def inspect(protocol, document, path, folder, label):
        result = {'protocol': protocol, 'label': label, 'graphs': []}
        result['analysis'] = call(protocol, 'analyze', {'expression': document['blocks'][0]['source'],
            'compareExpressions': [document['blocks'][1]['source']], 'document': document,
            'lower': BOUNDS['xMin'], 'upper': BOUNDS['xMax']}, folder)
        result['intersectionCheck'] = check_intersections(result['analysis'])
        # Automatic comparison uses only a stable block ID and the saved
        # workspace. Neither the other expression nor its answers are input.
        result['automatic'] = {}
        for how, source in [('inline', {'document': document}), ('file', {'path': str(path)})]:
            auto = call(protocol, 'analyze', dict(source, blockID=document['blocks'][0]['id']), folder)
            check_intersections(auto)
            selection = auto.get('selection', {})
            require(selection.get('revision') == document['revision'] and
                    selection.get('blockID') == document['blocks'][0]['id'] and
                    selection.get('comparisonIDs') == [document['blocks'][1]['id']] and
                    selection.get('omittedComparisonCount') == 0, 'Workspace selection or revision differs')
            require({k: v for k, v in auto.items() if k != 'selection'} == result['analysis'],
                    'Automatic analysis differs from independent explicit comparison')
            result['automatic'][how] = auto
        require(sha256(path) == before_hash, 'A read-only analysis changed the document')
        for index, block in enumerate(document['blocks']):
            graph = {'blockID': block['id'], 'source': block['source']}
            graph['plotResult'] = call(protocol, 'plot2d', {'expression': block['source'], 'document': document,
                                                          'bounds': BOUNDS, 'samples': 64}, folder)
            graph['sampleCheck'] = check_plot(graph['plotResult'], index)
            svg_path = folder/(label+'-graph-'+str(index+1)+'.svg')
            graph['exportResult'] = call(protocol, 'export', {'path': str(path), 'blockID': block['id'],
                                                            'format': 'svg', 'destination': str(svg_path)}, folder)
            require(graph['exportResult']['completeDocument'] is False and
                    graph['exportResult']['editableMathematicalSource'] is False,
                    'A rendered SVG was incorrectly advertised as editable mathematics')
            graph['svgCheck'] = check_svg(svg_path, index)
            graph['relativeSVGPath'] = str(svg_path.relative_to(output))
            result['graphs'].append(graph)
        return result

    try:
        hashes = {name: sha256(binary/name) for name in ['axiom', 'axiom-mcp']}
        receipt.update(binaryDirectory=str(binary), binarySHA256=hashes, sourceRoot=str(source_root))
        receipt['sourceCommit'] = execute(['git', '-c', 'safe.directory='+str(source_root), 'rev-parse', 'HEAD']).strip()
        receipt['sourceWorktreeChanges'] = execute(['git', '-c', 'safe.directory='+str(source_root), 'status', '--porcelain']).splitlines()
        receipt['sourceFingerprint'] = execute([sys.executable, source_root/'script/release_gate.py', '--fingerprint']).strip()
        receipt['actualVersion'] = json.loads(execute([binary/'axiom', '--version']))
        receipt['binaryIdentityLimit'] = 'Hashes and observed version identify the executed bytes; checkout metadata alone is not a build-provenance attestation.'
        for writer, reader in [('CLI', 'MCP'), ('MCP', 'CLI')]:
            workflow = {'writer': writer, 'crossProtocolReader': reader, 'status': 'running'}
            receipt['workflows'].append(workflow)
            folder = output/('created-by-'+writer.lower())
            folder.mkdir()
            path = folder/'student-intersections.axiom'
            try:
                blocks = [{'id': 'E0010000-0000-4000-8000-'+str(index+1).zfill(12), 'kind': 'plot2D',
                           'title': title, 'source': source, 'enabled': True,
                           'style': {'color': color, 'lineWidth': 2, 'opacity': 1}}
                          for index, (source, title, color) in enumerate(zip(EXPRESSIONS,
                              ['抛物线：原始 Unicode 输入', '直线：原始输入'], ['#0A84FF', '#FF9500']))]
                document = call(writer, 'document.create', {'path': str(path), 'title': '学生贯通：抛物线与直线交点',
                                                            'blocks': blocks}, folder)
                settings = dict(document['settings'], **BOUNDS)
                document = call(writer, 'document.edit', {'path': str(path), 'action': 'settings',
                    'settings': settings, 'expectedRevision': document['revision']}, folder)
                workflow['savedDocument'] = document
                workflow['documentPath'] = str(path.relative_to(output))
                require([block['source'] for block in document['blocks']] == EXPRESSIONS,
                        'Saving changed the original Unicode source')
                require(document['mode'] == 'learning', 'The student workspace did not retain learning mode')
                before_hash = sha256(path)
                first = inspect(writer, document, path, folder, 'before-reopen')
                workflow['beforeReopen'] = first
                for protocol, label in [(writer, 'fresh-writer-reopen'), (reader, 'cross-protocol-reopen')]:
                    reopened = call(protocol, 'document.open', {'path': str(path)}, folder)
                    require(reopened == document, 'Fresh-process reopening changed document source, graph styles, settings or revision')
                    require(sha256(path) == before_hash, 'Read-only reopening modified the document file')
                    current = inspect(protocol, reopened, path, folder, label)
                    require(current['analysis'] == first['analysis'], 'Automatic analysis changed after reopening')
                    for previous, graph in zip(first['graphs'], current['graphs']):
                        require(graph['plotResult'] == previous['plotResult'], 'Graph samples changed after reopening')
                        require(graph['svgCheck']['sha256'] == previous['svgCheck']['sha256'], 'SVG bytes changed after reopening')
                    workflow[label] = current
                workflow.update(status='passed', documentSHA256=before_hash,
                    sourceAndGraphSettingsPreserved=True, freshProcessesUsed=True,
                    graphSamplesIdenticalAfterReopen=True, svgBytesIdenticalAfterReopen=True)
            except Exception as error:
                workflow.update(status='failed', error={'type': type(error).__name__, 'message': str(error),
                                                       'traceback': traceback.format_exc()})
        require({name: sha256(binary/name) for name in hashes} == hashes, 'Executed binaries changed during verification')
        require(execute([sys.executable, source_root/'script/release_gate.py', '--fingerprint']).strip() == receipt['sourceFingerprint'],
                'Associated source changed during verification')
        require(all(workflow['status'] == 'passed' for workflow in receipt['workflows']), 'A student workflow failed')
        receipt['status'] = 'passed'
    except Exception as error:
        receipt['status'] = 'failed'
        receipt['error'] = {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}
    receipt['finishedAtUTC'] = datetime.now(timezone.utc).isoformat()
    (output/'Results.json').write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'status': receipt['status'], 'workflows': [{key: workflow.get(key) for key in ['writer', 'crossProtocolReader', 'status']}
        for workflow in receipt['workflows']], 'nativeUIAcceptance': 'not-run', 'output': str(output/'Results.json')}, ensure_ascii=False))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    raise SystemExit(main())
