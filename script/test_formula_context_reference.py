#!/usr/bin/env python3
"""Verify function binding and editable formula interchange through real CLI/MCP."""
import argparse
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import json
import math
from pathlib import Path
import platform
import re
import subprocess
import sys
import uuid
import xml.etree.ElementTree as ET
from release_gate import source_fingerprint

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/FormulaFunctionContext.json'
OUTPUT = ROOT / 'artifacts/formula-context/FunctionContextReferenceResults.json'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git_metadata(*arguments):
    return subprocess.check_output(['git', '-c', 'safe.directory='+str(ROOT), *arguments], cwd=ROOT, text=True).strip()


def rational_text(value):
    return str(Fraction(int(value['numerator']), int(value['denominator'])))


def call_identity(name, arguments):
    if name == 'builtin':
        if not arguments or set(arguments[0]) != {'symbol'}:
            raise ValueError('A builtin AST needs an explicit function selector')
        return {'builtin': arguments[0]['symbol'], 'args': arguments[1:]}
    return {'call': name, 'args': arguments}


def ast_identity(value):
    """Decode the public parse-operation AST, without evaluating source."""
    if not isinstance(value, dict) or not isinstance(value.get('kind'), str):
        raise ValueError('Expected the public kind-tagged expression AST')
    kind = value['kind']
    if kind == 'number':
        return {'number': rational_text(value['value'])}
    if kind == 'symbol':
        return {'symbol': value['name']}
    if kind == 'call':
        return call_identity(value['name'], [ast_identity(child) for child in value['arguments']])
    if kind == 'list':
        return {'list': [ast_identity(child) for child in value['arguments']]}
    raise ValueError('Unexpected AST node in this bounded reference: '+kind)


def check_ast(output, expected):
    try:
        actual = ast_identity(output)
        return [] if actual == expected else ['Function-binding AST differs: '+json.dumps(actual, ensure_ascii=False)]
    except (ValueError, TypeError, KeyError) as error:
        return ['Invalid AST response: '+str(error)]


def check_value(actual, expected):
    """Check independent values, preserving typed matrices and exact rationals."""
    if not isinstance(actual, dict) or len(actual) != 1:
        return ['Missing or malformed typed mathematical value']
    try:
        if 'exact' in expected:
            valid = 'exact' in actual and rational_text(actual['exact']['_0']) == expected['exact']
            return [] if valid else ['Expected the exact rational '+expected['exact']]
        if 'numeric' in expected:
            if 'real' in actual:
                value = actual['real']['_0']
            elif 'exact' in actual:
                value = float(Fraction(rational_text(actual['exact']['_0'])))
            else:
                return ['Expected a finite real scalar']
            reference = float(expected['numeric'])
            if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
                return ['Expected a finite real scalar']
            return [] if abs(value-reference) <= expected['maxULPs']*math.ulp(reference) else ['Independent real-value reference differs']
        if 'list' in expected:
            values, references = actual['list']['_0'], expected['list']
            if len(values) != len(references):
                return ['List length changed']
            return [f'list[{index}]: {issue}' for index, (value, reference) in enumerate(zip(values, references))
                    for issue in check_value(value, reference)]
        if 'matrix' in expected:
            rows, references = actual['matrix']['_0']['values'], expected['matrix']
            if len(rows) != len(references) or any(len(row) != len(reference) for row, reference in zip(rows, references)):
                return ['Typed matrix dimensions changed']
            return [f'matrix[{i},{j}]: {issue}' for i, (row, reference) in enumerate(zip(rows, references))
                    for j, (value, target) in enumerate(zip(row, reference)) for issue in check_value(value, target)]
    except (ValueError, TypeError, KeyError) as error:
        return ['Malformed typed value: '+str(error)]
    return ['Unknown independent value reference']


def value_is_exact(value):
    if 'exact' in value:
        return True
    if 'list' in value:
        return all(value_is_exact(child) for child in value['list']['_0'])
    if 'matrix' in value:
        return all(value_is_exact(child) for row in value['matrix']['_0']['values'] for child in row)
    return False


def check_evaluation(output, expected):
    if not isinstance(output, dict) or 'value' not in output:
        return ['Missing structured evaluation result']
    issues = check_value(output['value'], expected)
    if not isinstance(output.get('text'), str):
        issues.append('Missing display text')
    if not issues and output.get('exact') is not value_is_exact(output['value']):
        issues.append('The exact flag disagrees with the typed arithmetic')
    return issues


def content_identity(node):
    """Read standard Content MathML identities; this is not a math evaluator."""
    name = node.tag.rsplit('}', 1)[-1]
    children = list(node)
    if name == 'cn':
        return {'number': str(Fraction((node.text or '').strip()))}
    if name == 'ci':
        return {'symbol': (node.text or '').strip()}
    if name == 'list':
        return {'list': [content_identity(child) for child in children]}
    if name == 'matrix':
        rows = []
        for row in children:
            if row.tag.rsplit('}', 1)[-1] != 'matrixrow':
                raise ValueError('Unexpected matrix row element')
            rows.append({'list': [content_identity(child) for child in row]})
        return {'builtin': 'matrix', 'args': [{'list': rows}]}
    if name == 'apply' and children:
        operator, operands = children[0], children[1:]
        operator_name = operator.tag.rsplit('}', 1)[-1]
        if operator_name == 'ci':
            return call_identity((operator.text or '').strip(), [content_identity(child) for child in operands])
        if operator_name == 'root':
            degrees = [child for child in operands if child.tag.rsplit('}', 1)[-1] == 'degree']
            values = [child for child in operands if child.tag.rsplit('}', 1)[-1] != 'degree']
            if len(values) != 1 or len(degrees) > 1 or (degrees and len(degrees[0]) != 1):
                raise ValueError('Malformed standard radical')
            if degrees:
                return {'builtin': 'root', 'args': [content_identity(values[0]), content_identity(degrees[0][0])]}
            return {'builtin': 'sqrt', 'args': [content_identity(values[0])]}
        if operator_name == 'abs':
            return {'builtin': 'abs', 'args': [content_identity(child) for child in operands]}
    raise ValueError('Unexpected Content MathML element: '+name)


def presentation_target(text, format_name, block_count):
    if format_name == 'latex':
        body = text.split('% AXIOM-DOCUMENT-BEGIN\n', 1)[0]
        formulas = re.findall(r'\\\[(.*?)\\\]', body, re.S)
        if len(formulas) != block_count:
            raise ValueError('LaTeX did not preserve every expression block')
        return formulas[-1]
    root = ET.fromstring(text)
    primary = root[0]
    if primary.tag.rsplit('}', 1)[-1] == 'semantics':
        primary = primary[0]
    if primary.tag.rsplit('}', 1)[-1] != 'list' or len(primary) != block_count:
        raise ValueError('Content MathML did not preserve every expression block')
    return content_identity(primary[-1])


def document_for(case, functions):
    def identifier(role):
        return str(uuid.uuid5(uuid.NAMESPACE_URL, 'axiom-formula-context/'+case['id']+'/'+role)).upper()
    sources = [item['name']+'('+','.join(item['parameters'])+')='+item['expression'] for item in functions]
    sources.append(case['expression'])
    return {'schemaVersion': 1, 'id': identifier('document'), 'revision': identifier('revision'),
            'title': 'Formula function context: '+case['id'], 'mode': 'professional', 'variables': {},
            'settings': {'angleMode': 'radians', 'precision': 15, 'xMin': -10, 'xMax': 10,
                         'yMin': -10, 'yMax': 10, 'zMin': -10, 'zMax': 10, 'showGrid': True},
            'blocks': [{'id': identifier('block-'+str(index)), 'kind': 'expression', 'title': '',
                        'source': source, 'enabled': True, 'style': {'color': '#0A84FF', 'lineWidth': 2, 'opacity': 1}}
                       for index, source in enumerate(sources)]}


class ProtocolRunner:
    def __init__(self, binary, protocol, version, *, root=None):
        self.root = root
        self.binary, self.protocol, self.version = binary, protocol, version
        self.transcripts = []

    def exchange(self, requests):
        if not requests:
            return {}
        identifiers = list(requests)
        if self.protocol == 'CLI':
            messages, command = list(requests.values()), [str(self.binary/'axiom'), 'serve']
        else:
            messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                         'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                                    'clientInfo': {'name': 'axiom-formula-context-reference', 'version': '1'}}},
                        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
            messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                          'params': {'name': value['operation'], 'arguments': value['arguments']}}
                         for key, value in requests.items()]
            command = [str(self.binary/'axiom-mcp')]
        if self.root is not None:
            command[1:1] = ['--root', str(self.root)]
        process = subprocess.run(command, cwd=ROOT, input=''.join(json.dumps(message)+'\n' for message in messages),
                                 text=True, capture_output=True, timeout=120)
        self.transcripts.append({'requests': messages, 'exitCode': process.returncode,
                                 'stdout': process.stdout, 'stderr': process.stderr})
        if process.returncode != 0 or process.stderr.strip():
            raise RuntimeError(self.protocol+' returned a failed or noisy process transcript')
        replies = [json.loads(line) for line in process.stdout.splitlines()]
        if self.protocol == 'CLI':
            if len(replies) != len(requests):
                raise RuntimeError('CLI returned an incomplete transcript')
            mapped = dict(zip(identifiers, replies))
        else:
            mapped = {reply['id']: reply for reply in replies}
            if len(replies) != len(requests)+1 or set(mapped) != set(identifiers)|{'initialize'}:
                raise RuntimeError('MCP returned duplicate, missing, or unexpected response IDs')
            initialized = mapped['initialize']['result']
            if initialized.get('protocolVersion') != '2025-11-25' or initialized.get('serverInfo', {}).get('version') != self.version['version']:
                raise RuntimeError('MCP handshake or executable version mismatch')
        result = {}
        for identifier, request in requests.items():
            raw = mapped[identifier]
            issues = []
            if self.protocol == 'CLI':
                value = raw.get('result')
                if raw.get('ok') is not True:
                    issues.append('CLI operation failed: '+json.dumps(raw.get('error')))
            else:
                tool = raw.get('result', {})
                value = tool.get('structuredContent')
                if tool.get('isError') is not False:
                    issues.append('MCP operation failed: '+json.dumps(raw))
                texts = [part['text'] for part in tool.get('content', []) if part.get('type') == 'text']
                try:
                    if len(texts) != 1 or json.loads(texts[0]) != value:
                        issues.append('MCP text and structured content disagree')
                except (ValueError, TypeError):
                    issues.append('MCP text is not the declared structured JSON')
            result[identifier] = {'request': request, 'rawResponse': raw, 'value': value, 'issues': issues}
        return result


def run_protocol(runner, cases, functions, artifact_directory):
    records = {case['id']: {'issues': [], 'steps': [], 'presentations': {}} for case in cases}
    documents = {case['id']: document_for(case, functions) for case in cases}

    def record(case, phase, packet, issues=()):
        entry = dict(packet, phase=phase, issues=packet['issues']+list(issues))
        records[case['id']]['steps'].append(entry)
        records[case['id']]['issues'] += [phase+': '+issue for issue in entry['issues']]

    requests = {}
    for case in cases:
        for operation in ('parse', 'evaluate'):
            requests[case['id']+'::'+operation] = {'operation': operation,
                'arguments': {'expression': case['expression'], 'functions': functions}}
    answers = runner.exchange(requests)
    for case in cases:
        for operation, checker, expected in [('parse', check_ast, case['expectedAST']), ('evaluate', check_evaluation, case['expectedValue'])]:
            packet = answers[case['id']+'::'+operation]
            record(case, operation, packet, checker(packet['value'], expected))

    requests, destinations = {}, {}
    for case in cases:
        for format_name in case['roundTripFormats']:
            key = case['id']+'::'+format_name
            path = artifact_directory/(case['id']+('.tex' if format_name == 'latex' else '.mathml'))
            destinations[key] = path
            requests[key] = {'operation': 'export', 'arguments': {'document': documents[case['id']],
                'format': format_name, 'destination': str(path), 'overwrite': True}}
    exports = runner.exchange(requests)
    imports, tex_requests = {}, {}
    for case in cases:
        for format_name in case['roundTripFormats']:
            key = case['id']+'::'+format_name
            packet, path = exports[key], destinations[key]
            problems = []
            try:
                value = packet['value']
                if packet['issues'] or not isinstance(value, dict):
                    raise ValueError('Export did not succeed')
                if value.get('path') != str(path) or value.get('completeDocument') is not True or value.get('editableMathematicalSource') is not True:
                    raise ValueError('Export did not declare a complete editable document at the requested path')
                text = path.read_text()
                if value.get('bytes') != len(path.read_bytes()):
                    raise ValueError('Export byte count differs from the actual file')
                target = presentation_target(text, format_name, len(documents[case['id']]['blocks']))
                records[case['id']]['presentations'][format_name] = {'path': str(path.relative_to(ROOT)),
                    'SHA256': digest(path), 'text': text, 'target': target}
                if format_name == 'mathml' and target != case['expectedAST']:
                    problems.append('Content MathML function-binding identity differs from the independent AST')
                if format_name == 'latex':
                    for operation in ('parse', 'evaluate'):
                        tex_requests[key+'::'+operation] = {'operation': operation,
                            'arguments': {'expression': target, 'functions': functions}}
                imports[key] = {'operation': 'import', 'arguments': {'format': format_name, 'text': text}}
            except (OSError, ValueError, TypeError, KeyError, ET.ParseError) as error:
                problems.append(str(error))
            record(case, format_name+'.export', packet, problems)

    imported, tex_answers = runner.exchange(imports), runner.exchange(tex_requests)
    restored_requests = {}
    for case in cases:
        for format_name in case['roundTripFormats']:
            key = case['id']+'::'+format_name
            if key in imported:
                packet = imported[key]
                restored = packet['value']
                problems = [] if restored == documents[case['id']] else ['Complete editable document changed during interchange']
                record(case, format_name+'.import', packet, problems)
                if not packet['issues'] and isinstance(restored, dict) and isinstance(restored.get('blocks'), list) and restored['blocks']:
                    source = restored['blocks'][-1].get('source')
                    for operation in ('parse', 'evaluate'):
                        restored_requests[key+'::'+operation] = {'operation': operation,
                            'arguments': {'expression': source, 'document': restored}}
            if format_name == 'latex':
                for operation, checker, expected in [('parse', check_ast, case['expectedAST']), ('evaluate', check_evaluation, case['expectedValue'])]:
                    if key+'::'+operation in tex_answers:
                        packet = tex_answers[key+'::'+operation]
                        record(case, 'latex.presentation.'+operation, packet, checker(packet['value'], expected))
    restored_answers = runner.exchange(restored_requests)
    for case in cases:
        for format_name in case['roundTripFormats']:
            for operation, checker, expected in [('parse', check_ast, case['expectedAST']), ('evaluate', check_evaluation, case['expectedValue'])]:
                key = case['id']+'::'+format_name+'::'+operation
                if key in restored_answers:
                    packet = restored_answers[key]
                    record(case, format_name+'.restored.'+operation, packet, checker(packet['value'], expected))
        expected_steps = 2+sum(6 if format_name == 'latex' else 4 for format_name in case['roundTripFormats'])
        if len(records[case['id']]['steps']) != expected_steps:
            records[case['id']]['issues'].append('Required interchange verification steps did not all execute')
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--skip-build', action='store_true', help='Execute existing binaries without invoking Swift')
    args = parser.parse_args()
    fingerprint, fixture_hash = source_fingerprint(), digest(FIXTURE)
    if not args.skip_build:
        for product in ('axiom', 'axiom-mcp'):
            subprocess.run(['swift', 'build', '--jobs', '2', '--product', product], cwd=ROOT, check=True)
    binary = ROOT/'.build/debug'
    hashes = {name: digest(binary/name) for name in ('axiom', 'axiom-mcp')}
    version = json.loads(subprocess.check_output([str(binary/'axiom'), '--version'], text=True))
    fixture = json.loads(FIXTURE.read_text())
    cases, functions = fixture['cases'], fixture['functions']
    assert fixture['schemaVersion'] == 1 and 6 <= len(cases) <= 10
    assert len({case['id'] for case in cases}) == len(cases)
    assert all(re.fullmatch('[a-z0-9-]+', case['id']) for case in cases)
    run_directory = OUTPUT.parent/'runs'/uuid.uuid4().hex
    runners = {name: ProtocolRunner(binary, name, version) for name in ('CLI', 'MCP')}
    results, failures = {}, []
    for name, runner in runners.items():
        try:
            results[name] = run_protocol(runner, cases, functions, run_directory/name.lower())
        except Exception as error:
            failures.append(name+': '+type(error).__name__+': '+str(error))
    if fingerprint != source_fingerprint() or fixture_hash != digest(FIXTURE):
        failures.append('Source or fixture changed during executable verification')
    if any(digest(binary/name) != value for name, value in hashes.items()):
        failures.append('A binary changed during executable verification')
    rows = []
    for case in cases:
        cli, mcp = results.get('CLI', {}).get(case['id']), results.get('MCP', {}).get(case['id'])
        agreement_issues = []
        if cli and mcp:
            left = {step['phase']: step['value'] for step in cli['steps'] if not step['phase'].endswith('.export')}
            right = {step['phase']: step['value'] for step in mcp['steps'] if not step['phase'].endswith('.export')}
            if left != right:
                agreement_issues.append('CLI and MCP mathematical/import responses disagree')
        rows.append({'id': case['id'], 'expression': case['expression'], 'basis': case['basis'],
                     'expectedAST': case['expectedAST'], 'expectedValue': case['expectedValue'],
                     'cliPassed': bool(cli is not None and not cli['issues'] and not failures),
                     'mcpPassed': bool(mcp is not None and not mcp['issues'] and not agreement_issues and not failures),
                     'agreementIssues': agreement_issues, 'CLI': cli, 'MCP': mcp})
    failed = [row['id'] for row in rows if not row['cliPassed'] or not row['mcpPassed']]
    receipt = {'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': fingerprint,
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': fixture_hash,
               'scriptSHA256': digest(Path(__file__)), 'system': platform.system(), 'architecture': platform.machine(),
               'binarySHA256': hashes, 'version': version, 'reference': fixture['reference'], 'caseCount': len(cases),
               'cliPassed': sum(row['cliPassed'] for row in rows), 'mcpPassed': sum(row['mcpPassed'] for row in rows),
               'failedCases': failed, 'verificationErrors': failures, 'results': rows,
               'rawTranscripts': {name: runner.transcripts for name, runner in runners.items()}}
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    if failed or failures:
        print('Formula context reference failures: '+', '.join(failed+failures), file=sys.stderr)
        return 1
    print(f'{len(cases)} formula-binding cases passed through actual CLI/MCP; independent values, ASTs and editable LaTeX/MathML round trips agree.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
