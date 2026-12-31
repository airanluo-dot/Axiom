"""Read-only verification of actual statistical settings UI evidence.

Native execution is established by the runner's two real XCTest results and
the original xcresult attachment. This module never launches the app, mutates
a workspace, or treats its portable synthetic controls as native execution.
"""
import base64
from copy import deepcopy
import hashlib
import math
from pathlib import Path

from extract_native_student_evidence import parse_json
from statistical_attachments import TEST_NAME
from test_statistical_plot_expressions_reference import descriptor, subset
from test_statistical_plot_persistence_reference import reference as chart_reference
from verify_native_student_document import require

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/NativeStatisticalSettingsWorkflow.json'
RECEIPT = 'StatisticalSettingsUIResults.json'
MAX_SNAPSHOT_BYTES = 1_048_576
OPTION_KEYS = frozenset(('alignment', 'scale', 'position', 'excludeOutliers', 'verticalOffset', 'boxHeight'))
CANVAS_KEYS = ('appliedCanvas', 'undoCanvas', 'redoCanvas', 'reopenedCanvas')
CAPTURES = (
    'settings07-save-as-menu', 'settings07-location', 'settings07-system-save-panel',
    'settings08-histogram', 'settings09-dotplot', 'settings10-box-drafts',
    'settings11-applied', 'settings12-undo', 'settings13-redo',
    'settings14-location', 'settings14-system-open-panel',
    'settings15-reopened-1', 'settings15-reopened-2', 'settings15-reopened-3',
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def reference(default):
    value = parse_json(FIXTURE.read_bytes())
    require(isinstance(value, dict) and value.get('schemaVersion') == 1
            and value.get('test') == TEST_NAME and value.get('receiptName') == RECEIPT,
            'Missing fixed statistical settings reference')
    require(value.get('viewport') == default['viewport']
            and value.get('snapshotStages') == ['save-as-default', 'applied', 'undo', 'redo', 'reopened']
            and len(value.get('graphs', [])) == 3 and len(value.get('actions', [])) == 8
            and len(value.get('canvasStages', [])) == 4,
            'The complete statistical settings reference changed')
    for original, configured in zip(default['graphs'], value['graphs']):
        require(all(original[key] == configured[key] for key in
                    ('kind', 'title', 'source', 'color', 'colorName', 'data', 'width')),
                'Settings reference changed the original statistical input or color')
    require(set(value.get('states', {})) == {'configured', 'undo'}
            and all(len(state.get('settings', [])) == 3 and len(state.get('probes', [])) == 41
                    for state in value['states'].values()),
            'Missing a configured or Undo reference state')
    return value


def check_options(actual, expected):
    require(isinstance(actual, dict) and set(actual) == OPTION_KEYS,
            'A persisted statistical configuration is incomplete')
    require(actual.get('alignment') in ('center', 'left')
            and actual.get('scale') in ('count', 'relative', 'density')
            and actual.get('position') in ('exact', 'binned')
            and type(actual.get('excludeOutliers')) is bool
            and finite(actual.get('verticalOffset')) and finite(actual.get('boxHeight'))
            and actual['boxHeight'] > 0, 'A saved statistical setting has an invalid type or domain')
    require(actual == expected, 'The saved statistical settings differ from the visible actions')


def check_document(actual, original, options):
    require(isinstance(actual, dict) and isinstance(original, dict)
            and isinstance(actual.get('id'), str) and actual['id']
            and isinstance(actual.get('revision'), str) and actual['revision'],
            'Configured workspace identity or revision is absent')
    require(isinstance(actual.get('blocks'), list) and len(actual['blocks']) == len(options) == 3
            and isinstance(original.get('blocks'), list) and len(original['blocks']) == 3,
            'Statistical settings changed the document block count')
    normalized, before = deepcopy(actual), deepcopy(original)
    for block, initial, expected in zip(normalized['blocks'], before['blocks'], options):
        require(isinstance(block, dict) and isinstance(initial, dict), 'Malformed statistical block')
        check_options(block.get('statisticalPlot'), expected)
        block.pop('statisticalPlot')
        initial.pop('statisticalPlot', None)
    normalized.pop('revision', None)
    before.pop('revision', None)
    require(normalized == before, 'Statistical settings changed source, identity, style, viewport or another field')


def complete_geometry(spec, options):
    chart = chart_reference(spec, options)
    if spec['kind'] == 'histogram':
        polygons = [[{'x': b['lower'], 'y': 0}, {'x': b['upper'], 'y': 0},
                     {'x': b['upper'], 'y': b['height']}, {'x': b['lower'], 'y': b['height']}]
                    for b in chart['bins'] if b['height'] > 0]
        segments = [polygon + [polygon[0]] for polygon in polygons]
    elif spec['kind'] == 'dotplot':
        polygons = []
        segments = [[{'x': p['x'], 'y': p['stack']}] for p in chart['points']]
    else:
        q1, q3, y, height = chart['firstQuartile'], chart['thirdQuartile'], chart['verticalOffset'], chart['boxHeight']
        half, cap = height / 2, height / 4
        polygons = [[{'x': q1, 'y': y - half}, {'x': q3, 'y': y - half},
                     {'x': q3, 'y': y + half}, {'x': q1, 'y': y + half}]]
        pairs = [((chart['lowerWhisker'], y), (q1, y)), ((q3, y), (chart['upperWhisker'], y)),
                 ((chart['lowerWhisker'], y - cap), (chart['lowerWhisker'], y + cap)),
                 ((chart['upperWhisker'], y - cap), (chart['upperWhisker'], y + cap)),
                 ((chart['median'], y - half), (chart['median'], y + half))]
        segments = [polygons[0] + [polygons[0][0]]]
        segments += [[{'x': x, 'y': ordinate} for x, ordinate in pair] for pair in pairs]
        segments += [[{'x': x, 'y': y}] for x in chart['outliers']]
    return chart, polygons, segments


def check_graph(result, expected, fixed):
    require(isinstance(result, dict) and result.get('kind') == 'statistical'
            and result.get('bounds') == fixed['viewport'] and 'series' not in result,
            'Configured block did not use the shared statistical graph route')
    value = result.get('statistical')
    require(isinstance(value, dict), 'The actual configured graph is absent')
    descriptor(expected, value['source'])
    chart, polygons, segments = complete_geometry(expected, expected['settings'])
    subset(chart, value['chart'][expected['kind']], 'configured ' + expected['kind'])
    require(value['chart']['configuration']['kind'] == expected['kind'],
            'Configured chart kind differs from its original descriptor')
    region = value['region']
    require(region.get('polygons') == polygons and region.get('boundary', {}).get('segments') == segments,
            'Complete configured polygons, lines or marks differ from the independent reference')
    require(region.get('evaluationCount') == 0 and region['boundary'].get('parameters') is None,
            'Configured statistical marks were replaced by sampled function points')
    return {'kind': expected['kind'], 'sourceCount': len(expected['data']),
            'polygonCount': len(polygons), 'segmentCount': len(segments),
            'comparison': 'exact Fraction settings reference and complete world geometry'}


def check_snapshot(record, stage, path):
    require(isinstance(record, dict) and record.get('stage') == stage and record.get('path') == str(path),
            'Missing, reordered or misdirected statistical byte observation')
    encoded = record.get('base64')
    require(isinstance(encoded, str) and len(encoded) <= ((MAX_SNAPSHOT_BYTES + 2) // 3) * 4,
            'Oversized or missing statistical snapshot bytes')
    try:
        raw = base64.b64decode(encoded, validate=True)
    except (ValueError, TypeError) as error:
        raise RuntimeError('Invalid statistical snapshot encoding') from error
    require(0 < len(raw) <= MAX_SNAPSHOT_BYTES and type(record.get('byteCount')) is int
            and record['byteCount'] == len(raw) and record.get('sha256') == sha(raw),
            'Statistical byte observation size or digest differs')
    for key in ('observedUnixTime', 'observedUptime', 'fileModificationUnixTime'):
        require(finite(record.get(key)) and record[key] >= 0, 'Missing finite actual snapshot timestamp ' + key)
    value = parse_json(raw)
    require(isinstance(value, dict) and isinstance(value.get('id'), str) and value['id']
            and isinstance(value.get('revision'), str) and value['revision']
            and isinstance(value.get('blocks'), list) and len(value['blocks']) == 3
            and all(isinstance(block, dict) for block in value['blocks']),
            'Malformed actual statistical snapshot')
    require(record.get('documentID') == value['id'] and record.get('revision') == value['revision']
            and record.get('configurations') == [b.get('statisticalPlot') for b in value['blocks']],
            'Snapshot metadata does not describe its original bytes')
    if stage in ('applied', 'undo', 'redo'):
        require(record.get('saveCommand') == 'command-s' and finite(record.get('saveIssuedUptime'))
                and 0 <= record['saveIssuedUptime'] <= record['observedUptime'],
                'A saved configuration has no actual native save command')
    return raw, value


def check_controls(observation, expected):
    require(isinstance(observation, dict) and observation.get('status') == 'passed',
            'The visible statistical controls did not pass')
    fields = observation.get('fields')
    require(isinstance(fields, dict) and set(fields) == set(expected), 'A visible statistical control was omitted')
    for key, expected_value in expected.items():
        field = fields[key]
        require(isinstance(field, dict) and field.get('identifier') == 'workspace.statistics.' + key
                and field.get('hittable') is True and isinstance(field.get('label'), str)
                and isinstance(field.get('value'), str), 'A statistical control was not actually visible: ' + key)
        raw = field['value']
        if type(expected_value) is bool:
            require(raw == ('1' if expected_value else '0'), 'The outlier Toggle value differs')
        elif finite(expected_value):
            try:
                observed = float(raw)
            except (ValueError, TypeError) as error:
                raise RuntimeError('The numeric statistical field is unreadable') from error
            require(math.isfinite(observed) and observed == expected_value, 'The visible statistical dimension differs')
        else:
            require(raw == expected_value, 'The actual statistical Picker selection differs')


SUMMARY_TITLES = {
    'kind': '类型', 'count': '观测值', 'binCount': '分组数', 'binWidth': '组距',
    'scale': '纵轴', 'position': '横坐标', 'q1': '第一四分位数', 'median': '中位数',
    'q3': '第三四分位数', 'lowerWhisker': '下须', 'upperWhisker': '上须', 'outlierCount': '离群值',
}


def check_summary_field(field, key, expected):
    require(key in SUMMARY_TITLES and isinstance(field, dict)
            and field.get('identifier') == 'workspace.analysis.statistical.' + key
            and field.get('label') == SUMMARY_TITLES[key] and field.get('value') == expected
            and field.get('enabled') is True and field.get('hittable') is True,
            'The named statistical value is missing, wrong or inaccessible at ' + key)


def check_summaries(observations, fixed):
    require(isinstance(observations, list) and len(observations) == 3, 'Missing a configured inspector summary')
    for summary, graph in zip(observations, fixed['graphs']):
        require(isinstance(summary, dict) and summary.get('status') == 'passed'
                and isinstance(summary.get('fields'), dict)
                and set(summary['fields']) == set(graph['inspector']), 'Incomplete configured inspector fields')
        for key, expected in graph['inspector'].items():
            check_summary_field(summary['fields'][key], key, expected)


def check_ui(ui, raw_receipt, parent, directory, original_path, original_raw, configured_path, configured_raw,
             fixed, canvas_check):
    require(isinstance(ui, dict) and type(ui.get('schemaVersion')) is int and ui['schemaVersion'] == 1
            and ui.get('kind') == 'axiom-native-statistical-settings' and ui.get('test') == TEST_NAME
            and ui.get('nativeUIExecuted') is True and ui.get('status') == 'passed'
            and ui.get('currentStep') == 'complete', 'No complete actual statistical settings UI receipt')
    require(isinstance(parent, dict) and ui.get('appPath') == parent.get('appPath')
            and isinstance(ui.get('appPath'), str) and ui['appPath'], 'Settings belong to another app')
    require(ui.get('originalDocumentPath') == str(original_path)
            and ui.get('configuredDocumentPath') == str(configured_path)
            and original_path != configured_path and configured_path.parent == original_path.parent,
            'Statistical Save As did not use the two distinct actual document paths')
    for path, raw in ((original_path, original_raw), (configured_path, configured_raw)):
        require(path.is_file() and not path.is_symlink() and path.read_bytes() == raw,
                'A UI-saved statistical file is missing or changed during verification')
    require(ui.get('originalDocumentSHA256') == ui.get('originalDocumentSHA256After') == sha(original_raw)
            and ui.get('configuredSavedSHA256') == ui.get('configuredReopenedSHA256') == sha(configured_raw),
            'Settings save/reopen hashes differ from the original files')
    binding = parent.get('configurationWorkflow')
    require(isinstance(binding, dict) and binding.get('status') == 'passed'
            and binding.get('evidence') == RECEIPT and binding.get('evidenceSHA256') == sha(raw_receipt)
            and binding.get('configuredDocumentPath') == str(configured_path)
            and binding.get('configuredDocumentSHA256') == sha(configured_raw)
            and binding.get('originalDocumentSHA256') == sha(original_raw),
            'The settings receipt is not bound to the same actual XCTest and files')
    require(ui.get('saveAsCommand') in ('File.saveDocumentAs:', 'command-shift-option-s'),
            'The configured copy has no actual native Save As action')
    observations = ui.get('snapshots')
    require(isinstance(observations, list) and len(observations) == 5, 'A complete settings byte observation was removed')
    decoded = [check_snapshot(value, stage, configured_path)
               for value, stage in zip(observations, fixed['snapshotStages'])]
    require(decoded[0][0] == original_raw, 'System Save As changed the original default document')
    initial = parse_json(original_raw)
    for index, state in ((1, 'configured'), (2, 'undo'), (3, 'configured'), (4, 'configured')):
        check_document(decoded[index][1], initial, fixed['states'][state]['settings'])
    require(decoded[3][0] == decoded[4][0] == configured_raw, 'Reopening changed the final saved settings bytes')
    require(decoded[1][0] != decoded[2][0] and decoded[2][0] != decoded[3][0],
            'Undo or Redo did not change the actual saved configuration')
    for first, second in zip(observations, observations[1:]):
        require(first['observedUptime'] <= second['observedUptime']
                and first['observedUnixTime'] <= second['observedUnixTime'],
                'Statistical byte observations are not in execution order')
    actions = ui.get('actions')
    require(isinstance(actions, list) and len(actions) == len(fixed['actions']),
            'A required Picker, Toggle, TextField or Apply action is missing')
    previous = observations[0]['observedUptime']
    for action, expected in zip(actions, fixed['actions']):
        require(isinstance(action, dict) and all(action.get(key) == value for key, value in expected.items()),
                'The actual visible statistical action differs from the fixed sequence')
        require(type(action.get('block')) is int, 'The control action lost its original block index')
        if expected['kind'] == 'toggle':
            require(type(action.get('before')) is bool and type(action.get('after')) is bool
                    and action.get('beforeRaw') == '1' and action.get('afterRaw') == '0',
                    'The native outlier Toggle did not change from on to off')
        elif expected['kind'] == 'text':
            require(finite(action.get('before')) and finite(action.get('after'))
                    and isinstance(action.get('beforeRaw'), str) and isinstance(action.get('afterRaw'), str)
                    and float(action['beforeRaw']) == expected['before']
                    and float(action['afterRaw']) == expected['after'], 'Statistical dimensions were not actually typed')
        elif expected['kind'] == 'apply':
            require(action.get('label') == '应用位置与高度', 'The actual Apply button was not operated')
        require(finite(action.get('issuedUptime')) and finite(action.get('observedUptime'))
                and previous <= action['issuedUptime'] <= action['observedUptime'] <= observations[1]['observedUptime'],
                'Visible statistical actions lack ordered actual timestamps')
        previous = action['observedUptime']
    for command, keys, before, after in (('undoCommand', 'command-z', 1, 2),
                                        ('redoCommand', 'command-shift-z', 2, 3)):
        value = ui.get(command)
        require(isinstance(value, dict) and value.get('keys') == keys and finite(value.get('issuedUptime'))
                and observations[before]['observedUptime'] <= value['issuedUptime'] <= observations[after]['saveIssuedUptime'],
                'The recorded state was not saved after the real document Undo/Redo command')
    for name in ('controlsApplied', 'controlsAfterReopen'):
        controls = ui.get(name)
        require(isinstance(controls, list) and len(controls) == 3, 'Missing a configured graph control stage')
        for actual, spec in zip(controls, fixed['graphs']):
            check_controls(actual, spec['controls'])
    check_controls(ui.get('undoControls'), {'outliers': False, 'offset': 1, 'height': 1})
    check_controls(ui.get('redoControls'), fixed['graphs'][2]['controls'])
    check_summaries(ui.get('summariesApplied'), fixed)
    check_summaries(ui.get('summariesAfterReopen'), fixed)
    canvases = []
    for key, stage in zip(CANVAS_KEYS, fixed['canvasStages']):
        canvas = ui.get(key)
        require(isinstance(canvas, dict) and canvas.get('state') == stage['state'],
                'The configured Canvas belongs to another Undo/Redo state')
        check = canvas_check(canvas, stage['name'] + '.png', directory, fixed['states'][stage['state']])
        require(canvas['canvasFrame'][2] >= fixed['minimumCanvasSize'][0]
                and canvas['canvasFrame'][3] >= fixed['minimumCanvasSize'][1],
                'The Canvas cannot resolve the independent quarter-unit dot displacement')
        canvases.append(check)
    for stem in CAPTURES:
        for suffix in ('.png', '-accessibility.txt'):
            path = directory / (stem + suffix)
            require(path.is_file() and not path.is_symlink() and path.stat().st_size > 0,
                    'Missing actual settings UI capture ' + stem + suffix)
    return {'documentSHA256': sha(configured_raw), 'originalDocumentSHA256': sha(original_raw),
            'snapshotStages': fixed['snapshotStages'], 'actualVisibleControlActions': len(actions),
            'nativeSaveAs': ui['saveAsCommand'], 'actualNativePixelProbes': 164,
            'canvases': canvases, 'finderSelectionVerification': 'not-run',
            'pngPixelsReexecutedByThisPythonVerifier': False}
