#!/usr/bin/env python3
"""Read the staged local guide examples and all schemas using actual executable interfaces."""
import json
from pathlib import Path
import subprocess
import tempfile

from installed_docs import ROOT, install, verify
from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from version import version

OUTPUT = ROOT / 'artifacts/offline-library/ReferenceResults.json'


def main():
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    report = dict(sourceFingerprint=source_fingerprint(), sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  nativeBundleExecuted=False, physicalAcceptance='pending', protocols={}, passed=False,
                  verificationIssues=[])
    try:
        binary = ROOT / '.build/debug'
        report['helperSHA256'] = {name: digest(binary / name) for name in ['axiom', 'axiom-mcp']}
        actual = json.loads(subprocess.check_output([str(binary / 'axiom'), '--version']))
        if actual['version'] != version()['semver'] or actual['build'] != str(version()['build']):
            raise ValueError('Version resource differs from checked source')
        report['version'] = actual
        with tempfile.TemporaryDirectory(dir=OUTPUT.parent, prefix='迁移 后 ') as folder:
            source = Path(folder) / 'Resources'
            source.mkdir()
            install(source)
            resources = source.with_name('Moved Resources')
            source.rename(resources)
            report['guides'] = verify(resources)
            requests, expected = {}, {}
            for example in sorted((resources / 'Examples').glob('*.axiom')):
                requests[example.name] = dict(operation='document.open', arguments={'path': str(example)})
                expected[example.name] = json.loads((ROOT / 'Examples' / example.name).read_bytes())
            for name in report['guides']['schemaNames']:
                requests[name] = dict(operation='schema', arguments={'name': name.removesuffix('.schema.json')})
                expected[name] = json.loads((ROOT / 'Schema' / name).read_bytes())
            plugin = json.loads((resources / 'Examples/functions.axiomplugin.json').read_bytes())
            requests['smoothstep'] = dict(operation='evaluate', arguments={'expression': 'smoothstep(1/4)', 'plugins': [plugin]})
            requests['sum'] = dict(operation='evaluate', arguments={'expression': '1/3 + 1/6'})
            requests['glossary'] = dict(operation='learning.terms', arguments={'query': '驻点'})
            requests['licenses'] = dict(operation='licenses', arguments={})
            report['caseCount'] = len(requests)
            for protocol in ['CLI', 'MCP']:
                runner = ProtocolRunner(binary, protocol, actual)
                result = report['protocols'][protocol] = {}
                try:
                    records = runner.exchange(requests)
                    for key, record in records.items():
                        value = record['value']
                        if key in expected:
                            match = value == expected[key]
                        elif key == 'licenses':
                            match = value['text'].strip() == (resources / 'Docs/ThirdPartyNotices.txt').read_text().strip()
                        elif key == 'glossary':
                            match = any(item['id'] == 'stationary-point' and item['chinese'] == '驻点'
                                        for item in value['concepts'])
                        else:
                            match = value.get('exact') is True and value.get('text') == {'smoothstep': '5/32', 'sum': '1/2'}[key]
                        if not match:
                            record['issues'].append('Unexpected output for ' + key)
                    result['records'] = records
                    result['passedCases'] = sum(not record['issues'] for record in records.values())
                    if set(records) != set(requests) or result['passedCases'] != len(requests):
                        raise ValueError('Incomplete or incorrect output')
                except Exception as error:
                    report['verificationIssues'].append(protocol + ' ' + str(error))
                finally:
                    result['rawTranscripts'] = runner.transcripts
            if report['guides'] != verify(resources):
                raise ValueError('Helper changed an installed example')
        report['passed'] = not report['verificationIssues']
    except Exception as error:
        report['verificationIssues'].append(str(error))
    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'passed': report['passed'], 'cases': report.get('caseCount'),
                      'checks': {k: v.get('passedCases') for k, v in report['protocols'].items()},
                      'verificationIssues': report['verificationIssues']}))
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
