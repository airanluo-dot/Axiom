#!/usr/bin/env python3
"""Read actual editor-generated sources through real CLI/MCP, without a UI claim."""
import argparse
import copy
from datetime import datetime, timezone
import json
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
import platform
import re
import subprocess
import uuid

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, check_evaluation, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/FormulaInsertionBoundary.json'
GENERATED = ROOT/'artifacts/formula-insertion-boundary/GeneratedCases.json'
OUTPUT = ROOT/'artifacts/formula-insertion-boundary/ReferenceResults.json'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def document_for(case, expression):
    def identifier(role):
        return str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-formula-insertion/'+case['id']+'/'+role)).upper()
    definitions = [name+'='+value for name, value in sorted(case['bindings'].items())]
    definitions += [item['name']+'('+','.join(item['parameters'])+')='+item['expression'] for item in case['functions']]
    definitions.append(expression)
    return {'schemaVersion': 1, 'id': identifier('document'), 'revision': identifier('revision'),
        'title': 'Shared editor boundary: '+case['id'], 'mode': 'professional', 'variables': {},
        'settings': {'angleMode': 'radians', 'precision': 15, 'xMin': -10, 'xMax': 10, 'yMin': -10, 'yMax': 10,
                     'zMin': -10, 'zMax': 10, 'showGrid': True},
        'blocks': [{'id': identifier('block-'+str(index)), 'kind': 'expression', 'title': '',
                    'source': source, 'enabled': True, 'style': {'color': '#0A84FF', 'lineWidth': 2, 'opacity': 1}}
                   for index, source in enumerate(definitions)]}


def exercise_editor(source, fingerprint, directory, receipt):
    # A fresh directory rules out replaying a previous successful editor run.
    run = directory / 'runs' / uuid.uuid4().hex
    run.mkdir(parents=True, exist_ok=False)
    generated = run / 'GeneratedCases.json'
    result = run / 'tests.xml'
    log = run / 'editor.log'
    command = ([sys.executable, str(ROOT / 'script/native_swift_test.py')] if platform.system() == 'Darwin'
               else ['swift', 'test'])
    command += ['--parallel', '--filter', 'FormulaInsertionBoundaryTests|FormulaNormalizedBoundaryTests', '--xunit-output', str(result)]
    env = dict(os.environ, AXIOM_FORMULA_BOUNDARY_COMMIT=source,
               AXIOM_FORMULA_BOUNDARY_FINGERPRINT=fingerprint, AXIOM_FORMULA_BOUNDARY_OUTPUT=str(generated))
    with log.open('w') as stream:
        process = subprocess.run(command, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=600)
    receipt['editorRun'] = dict(command=command, exitCode=process.returncode, log=str(log),
                                logSHA256=digest(log), generated=str(generated), tests=str(result))
    if process.returncode != 0:
        receipt['verificationIssues'].append('The original structural editor test failed')
    if result.is_file():
        receipt['editorRun']['testsSHA256'] = digest(result)
        report = ET.parse(result)
        names = [(t.get('classname'), t.get('name')) for t in report.findall('.//testcase')]
        expected = {
            ('AxiomAppTests.FormulaInsertionBoundaryTests',
             'testActualStructuralEditsPreserveTheIndependentExpressionAndBindings'),
            ('AxiomAppTests.FormulaNormalizedBoundaryTests',
             'testSubscriptAndUnicodePrimeSuffixesKeepTheNewRootSeparate'),
            ('AxiomAppTests.FormulaNormalizedBoundaryTests',
             'testStandaloneSubscriptsAndFollowingGroupedOperandsRetainTheirMeaning'),
        }
        if len(names) != len(expected) or set(names) != expected or any(report.findall('.//'+tag) for tag in ('skipped', 'failure', 'error')):
            receipt['verificationIssues'].append('Missing, failed or skipped structural editor test')
    else:
        receipt['verificationIssues'].append('No editor xUnit output')
    return generated


def replay_normalized(generated, runners):
    """Two actual model serializations per identifier, separate from the original 18 cases."""
    bindings = {"a_1": "a_1", "a′": "a'", "a″": "a''", "a‴": "a" + "'"*3}
    rows = generated['cases']
    require(generated['schemaVersion'] == 1 and generated.get('nativeUIExecuted') is False
            and len(rows) == generated['caseCount'] == len(bindings)
            and [r['id'] for r in rows] == list(bindings), 'Normalized identifier inventory changed')
    requests = {}
    for row in rows:
        name = bindings[row['id']]
        require(row['binding'] == name and row['original'] == row['id'], 'Normalized identifier changed')
        for field in ['generatedSource', 'reopenedSource']:
            expression = row[field]
            require(isinstance(expression, str) and expression, 'Missing actual generated expression')
            key = row['id'] + '::' + field
            case = dict(id=key, bindings={name: '2'}, functions=[
                dict(name=name+'sqrt', parameters=['t'], expression='100')])
            requests[key] = dict(operation='evaluate', arguments=dict(
                expression=expression, document=document_for(case, expression)))
    replay = {'caseCount': len(requests), 'protocols': {}, 'issues': []}
    for name, runner in runners.items():
        result = replay['protocols'][name] = {'passedCases': 0}
        try:
            packets = result['packets'] = runner.exchange(requests)
            for key in requests:
                packet = packets[key]
                packet['issues'].extend(check_evaluation(packet['value'], {'exact': '6'}))
                if not packet['issues']:
                    result['passedCases'] += 1
        except Exception as error:
            replay['issues'].append(name + ': ' + str(error))
    replay['passed'] = (set(replay['protocols']) == {'CLI','MCP'} and not replay['issues']
                        and all(p['passedCases'] == len(requests) for p in replay['protocols'].values())
                        and generated.get('failedCases') == []
                        and all(row.get(k) is True for row in rows
                                for k in ('reopenedASTEqual', 'reopenedRootPresent', 'astEqual', 'valueEqual')))
    return replay


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--generated', type=Path, default=GENERATED)
    mode.add_argument('--exercise-editor', action='store_true', help='Run the real edit test for this checkout before reading its generated source')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, generated_path, output = args.binary_dir.resolve(), args.generated.resolve(), args.output.resolve()
    receipt = {'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
        'system': platform.system(), 'architecture': platform.machine(), 'nativeUIExecuted': False,
        'releaseAcceptance': 'pending', 'verificationIssues': [], 'results': [], 'passed': False}
    runners = {}
    expected_count = 0
    try:
        source = git_metadata('rev-parse', 'HEAD')
        require(re.fullmatch('[0-9a-f]{40}', source) is not None, 'Missing actual source commit')
        fingerprint = source_fingerprint()
        if args.exercise_editor:
            generated_path = exercise_editor(source, fingerprint, output.parent, receipt)
        fixture, generated = json.loads(FIXTURE.read_text()), json.loads(generated_path.read_text())
        if args.exercise_editor:
            require(generated.get('sourceFingerprint') == fingerprint == source_fingerprint(),
                    'The editor output belongs to another working source')
        if generated.get('failedCases') != []:
            receipt['verificationIssues'].append('Editor reported a structural change or evaluation failure')
        cases, rows = fixture['cases'], generated['cases']
        expected_count = fixture['expectedCaseCount']
        require(fixture['schemaVersion'] == generated['schemaVersion'] == 1 and
                len(cases) == len(rows) == generated['caseCount'] == expected_count and
                len({case['id'] for case in cases}) == expected_count and
                [case['id'] for case in cases] == [row['id'] for row in rows],
                'Fixed input/generated source inventory differs')
        require(generated.get('sourceCommit') == source and generated.get('nativeUIExecuted') is False and
                generated.get('fixture') == str(FIXTURE.relative_to(ROOT)),
                'Actual editor generation is missing or belongs to another source')
        receipt.update(sourceCommit=source, sourceFingerprint=source_fingerprint(),
            worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
            fixtureSHA256=digest(FIXTURE), scriptSHA256=digest(Path(__file__)),
            generatedSourceSHA256=digest(generated_path), generatedEditorEvidence=generated,
            binarySHA256={name: digest(binary/name) for name in ('axiom', 'axiom-mcp')},
            adjacentResourceSHA256=adjacent_resources(binary), reference=fixture['reference'])
        actual = subprocess.run([str(binary/'axiom'), '--version'], cwd=ROOT, capture_output=True, text=True, timeout=30)
        receipt['versionTranscript'] = {'exitCode': actual.returncode, 'stdout': actual.stdout, 'stderr': actual.stderr}
        require(actual.returncode == 0 and not actual.stderr.strip(), 'Actual helper version command failed')
        actual_version = json.loads(actual.stdout)
        receipt['version'] = actual_version
        require(actual_version.get('version') == version()['semver'] and actual_version.get('build') == str(version()['build'])
                and not actual_version.get('verificationIssues'), 'Actual helper version differs from identified source')
        requests = {}
        for case, row in zip(cases, rows):
            require(row.get('original') == case['original'] and row.get('expectedSource') == case['expectedSource']
                    and row.get('mode') == case['mode'] and isinstance(row.get('generatedSource'), str)
                    and row['generatedSource'], 'Actual generated source differs from the fixed input')
            if row.get('astEqual') is not True or row.get('valueEqual') is not True or 'error' in row:
                receipt['verificationIssues'].append('Editor result mismatch: ' + case['id'])
            expression = row['generatedSource']
            requests[case['id']] = {'operation': 'evaluate', 'arguments': {
                'expression': expression, 'document': document_for(case, expression)}}
        protocols = {}
        for name in ('CLI', 'MCP'):
            runner = ProtocolRunner(binary, name, actual_version)
            runners[name] = runner
            try:
                packets = runner.exchange(requests)
                protocols[name] = {}
                for case in cases:
                    packet = packets[case['id']]
                    issues = list(packet['issues']) + check_evaluation(packet['value'], case['expected'])
                    protocols[name][case['id']] = dict(packet, issues=issues)
            except Exception as error:
                receipt['verificationIssues'].append(name+': '+type(error).__name__+': '+str(error))
                protocols[name] = {}
        for case, generated_row in zip(cases, rows):
            cli, mcp = protocols['CLI'].get(case['id']), protocols['MCP'].get(case['id'])
            agreement = []
            if cli and mcp and not cli['issues'] and not mcp['issues'] and cli['value'] != mcp['value']:
                agreement.append('Successful CLI/MCP values differ')
            receipt['results'].append(dict(case, generatedSource=generated_row['generatedSource'],
                CLI=cli, MCP=mcp, agreementIssues=agreement,
                cliPassed=bool(cli and not cli['issues']), mcpPassed=bool(mcp and not mcp['issues'] and not agreement)))
        if args.exercise_editor:
            normalized_path = generated_path.with_name('NormalizedIdentifierCases.json')
            normalized = json.loads(normalized_path.read_bytes())
            require(normalized.get('sourceCommit') == source and normalized.get('sourceFingerprint') == fingerprint,
                    'Normalized identifier checks belong to another source')
            receipt['normalizedEditorSHA256'] = digest(normalized_path)
            receipt['normalizedEditor'] = normalized
            extra = receipt['normalizedReplay'] = replay_normalized(normalized, runners)
            require(extra['passed'] and digest(normalized_path) == receipt['normalizedEditorSHA256'],
                    'Normalized source or reopened expression differs from the exact product')
        require(git_metadata('rev-parse', 'HEAD') == source and source_fingerprint() == receipt['sourceFingerprint'],
                'Source changed during verification')
        require(digest(FIXTURE) == receipt['fixtureSHA256'] and digest(Path(__file__)) == receipt['scriptSHA256']
                and digest(generated_path) == receipt['generatedSourceSHA256'], 'Fixed input or generated source changed')
        require(all(digest(binary/name) == checksum for name, checksum in receipt['binarySHA256'].items())
                and adjacent_resources(binary) == receipt['adjacentResourceSHA256'], 'Helpers or resources changed')
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__+': '+str(error))
    receipt['rawTranscripts'] = {name: runner.transcripts for name, runner in runners.items()}
    receipt['caseCount'] = len(receipt['results'])
    receipt['cliPassed'] = sum(row['cliPassed'] for row in receipt['results'])
    receipt['mcpPassed'] = sum(row['mcpPassed'] for row in receipt['results'])
    receipt['failedCases'] = [row['id'] for row in receipt['results'] if not row['cliPassed'] or not row['mcpPassed']]
    receipt['passed'] = (expected_count > 0 and not receipt['verificationIssues'] and not receipt['failedCases']
        and receipt['caseCount'] == receipt['cliPassed'] == receipt['mcpPassed'] == expected_count)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({key: receipt[key] for key in
        ('caseCount','cliPassed','mcpPassed','failedCases','verificationIssues','passed')}, ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
