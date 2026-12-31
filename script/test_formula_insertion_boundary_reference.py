#!/usr/bin/env python3
"""Read actual editor-generated sources through real CLI/MCP, without a UI claim."""
import argparse
import copy
from datetime import datetime, timezone
import json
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    parser.add_argument('--generated', type=Path, default=GENERATED)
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
        fixture, generated = json.loads(FIXTURE.read_text()), json.loads(generated_path.read_text())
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
