#!/usr/bin/env python3
"""Isolate real packaged handwriting calls and retain a debugger trace after a trap.

This development-only harness never supplies a transcription to recognition.
A completed process is not handwriting accuracy or native UI acceptance.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import subprocess
import tempfile
import time

from bundle_formula_model import LOCK_SHA256, verify_bundle
from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, unpack_cli, unpack_mcp
from test_formula_context_reference import check_evaluation, git_metadata
from test_formula_recognition_bundle import LOCK, decoded_tokens, load_handwriting_fixture, validate_drawing_metadata
from test_native_bundle import require, sha256
from version import ROOT, version


def trace_events(stderr):
    events = []
    for line in stderr.splitlines():
        if line.startswith('AXIOM_RECOGNITION_TRACE '):
            try:
                events.append(json.loads(line.removeprefix('AXIOM_RECOGNITION_TRACE ')))
            except json.JSONDecodeError:
                pass  # The unchanged stderr still preserves incomplete writes.
    return events


def wire_input(protocol, requests):
    if protocol == 'CLI':
        messages = list(requests.values())
    else:
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                     'params': {'protocolVersion': PROTOCOL, 'capabilities': {},
                                'clientInfo': {'name': 'axiom-handwriting-diagnostic', 'version': '1'}}},
                    {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                      'params': {'name': value['operation'], 'arguments': value['arguments']}}
                     for key, value in requests.items()]
    return ''.join(json.dumps(message)+'\n' for message in messages)


def read_replies(record, protocol, keys, *, expected_semver=None):
    require(record.get('exitCode') == 0, protocol+' process failed, timed out or did not start')
    replies = [json.loads(line) for line in record['stdout'].splitlines() if line.strip()]
    if protocol == 'CLI':
        require(len(replies) == len(keys), 'Unexpected number of CLI responses')
        mapped = dict(zip(keys, replies))
    else:
        mapped = {reply['id']: reply for reply in replies}
        require(len(replies) == len(keys)+1 and set(mapped) == set(keys) | {'initialize'},
                'Missing, extra or duplicate MCP replies')
        initialized = mapped['initialize']['result']
        require(initialized['protocolVersion'] == PROTOCOL and
                initialized['serverInfo']['version'] == (expected_semver or version()['semver']), 'MCP handshake/version differs')
    result = {}
    for key in keys:
        value, error, issues = (unpack_cli if protocol == 'CLI' else unpack_mcp)(mapped[key])
        require(not issues and error is None and isinstance(value, dict),
                f'{protocol} {key} failed: {issues or error}')
        result[key] = value
    return result


def inspect_result(record, protocol, *, expected_semver=None):
    result = read_replies(record, protocol, ['diagnostic'], expected_semver=expected_semver)['diagnostic']
    candidates = result.get('layoutCandidates') or []
    record['recognitionObservation'] = {
        'source': result.get('source'), 'textReturned': bool(result.get('text')),
        'candidateCount': len(candidates),
        'fractionCandidateCount': sum(c.get('kind') == 'fraction' for c in candidates),
        'formulaComplete': (result.get('formula') or {}).get('isComplete'),
        'formulaTermination': (result.get('formula') or {}).get('termination'),
        'candidateSources': [c.get('source') for c in candidates],
        'pencilKitWholeTextReturned': (result.get('strokeLayout') or {}).get('wholeTextReturned'),
        'pencilKitGroupTexts': [g.get('text') for g in (result.get('strokeLayout') or {}).get('groups', [])],
        'supplementSource': (result.get('handwritingFormula') or {}).get('source'),
        'supplementStatus': (result.get('handwritingFormula') or {}).get('status'),
        'supplementFormulaComplete': ((result.get('handwritingFormula') or {}).get('formula') or {}).get('isComplete'),
        'supplementFormulaTermination': ((result.get('handwritingFormula') or {}).get('formula') or {}).get('termination'),
        'supplementFailure': (result.get('handwritingFormula') or {}).get('failure')}
    return result


def completed(events, stage):
    return [item['details'] for item in events if item['stage'] == stage and item['state'] == 'end']


def validate_model_evidence(result, formula, raster, drawing, provenance, events):
    # Compare the returned raster with independently observed native trace data.
    # Do not relabel the PencilKit response as an explicit formula response.
    png = completed(events, 'drawing.png')
    require(len(png) == 1 and len(completed(events, 'formula.encoder')) == 1 and
            len(completed(events, 'formula.decode')) == 1, 'Missing actual raster or model calls')
    validate_drawing_metadata({'sourceDrawing': result['sourceDrawing'], 'formula': formula, 'formulaDrawing': raster,
                               'imageByteCount': int(png[0]['bytes'])}, drawing, provenance)
    model = json.loads(LOCK.read_text())['model']
    require(formula['modelLockSHA256'] == sha256(LOCK) == LOCK_SHA256 and
            formula['modelName'] == model['name'] and formula['modelRevision'] == model['convertedRevision']
            and formula['computeUnits'] == 'cpuOnly', 'Formula candidate model identity differs')
    require(formula['isComplete'] is True and formula['rawUTF8Valid'] is True and
            formula['termination'] == 'end-token' and formula['requiresRegionSelection'] is False and
            formula['regionSelectionReasons'] == [] and formula.get('nativeFailure') is None and
            formula['unexpectedSpecialTokenIDs'] == [] and formula['withinTimeBudget'] is True,
            'Incomplete, multi-region or failed formula candidate')
    ids = formula['tokenIDs']
    require(formula['encoderCallAttempted'] is True and formula['encoderCallCompleted'] is True and
            1 <= len(ids) <= 1024 and len(ids) == formula['decoderCallsAttempted'] == len(formula['rawTokenStrings'])
            and [item['index'] for item in completed(events, 'formula.decoder-step')] == [str(i) for i in range(len(ids))],
            'Missing native model execution or inconsistent candidate token counts')


def verify_tokens(formula, resources):
    lock = json.loads(LOCK.read_text())
    verify_bundle(resources, lock)
    vocabulary = (resources/'tokens.txt').read_text().splitlines()
    config = json.loads((resources/'config.json').read_text())
    ids = formula['tokenIDs']
    require(all(type(i) is int and 0 <= i < len(vocabulary) for i in ids)
            and ids[-1] == config['decoder']['end']
            and all(i >= config['tokens']['special'] for i in ids[:-1])
            and [vocabulary[i] for i in ids] == formula['rawTokenStrings'],
            'Formula candidate tokens differ from the relocated locked vocabulary')
    raw, valid, _ = decoded_tokens(ids, vocabulary, config['tokens']['special'])
    require(valid and raw == formula['rawLaTeX'], 'Raw candidate differs from decoded native tokens')


def pencilkit_tokens(result, drawing, ids, events, protocol):
    """Require genuine whole and subset queries even if every query returned nil."""
    require(result['source'] == 'pencilkit-strokes' and result['sourceDrawing'] == drawing and
            result['languageHints'] == ['en-US'] and result['requiresCorrection'] is True and
            result.get('formula') is None and result.get('formulaDrawing') is None and
            result.get('recognitionLevel') is None, 'PencilKit source, original input or review state changed')
    hosts = [e for e in events if e['stage'] == 'pencilkit.host' and e['state'] == 'observed']
    require(hosts and all(e['mainBundleIdentifier'] == 'io.github.airanluo-dot.Axiom.'+protocol.lower()
                          for e in hosts), 'Missing or incorrect helper identity at PencilKit entry')
    layout, source = result['strokeLayout'], result['layoutSource']
    groups = layout['groups']
    require([g['strokeIDs'] for g in groups] == [[i] for i in ids] and
            all(g['recognitionAttempted'] is True for g in groups) and
            source['recognitionLevel'] == 'stroke-subsets' and source['sourceStrokeIDs'] == ids and
            source['engineVersion'] == result['engineVersion'] and
            source['coordinateFrame'] == layout['coordinateFrame'], 'Missing measured stroke groups or source')
    whole = [item['returnedText'] for item in completed(events, 'strokes.whole')]
    subsets = [(item['index'], item['returnedText']) for item in completed(events, 'strokes.subset')]
    require(whole == [str(layout['wholeTextReturned']).lower()] and
            subsets == [(str(i), str(g.get('text') is not None).lower()) for i, g in enumerate(groups)],
            'Recorded PencilKit whole or group text availability differs from the actual calls')
    require(type(layout['wholeTextReturned']) is bool and (layout['wholeTextReturned'] or result['text'] == '')
            and [line['text'] for line in result['lines']] == ([result['text']] if result['text'] else [])
            and all(line.get('confidence') is None for line in result['lines']), 'PencilKit primary text was replaced')
    tokens = source['tokens']
    observed = [g for g in groups if (g.get('text') or '').strip() and
                len(g['text'].strip().splitlines()) == 1]
    require(len(tokens) == len(observed) == len(source['observations']), 'PencilKit subset count differs')
    for index, (token, group, line) in enumerate(zip(tokens, observed, source['observations'])):
        raw = group['text']
        start, length = token['rangeLocation'], token['rangeLength']
        encoded = raw.encode('utf-16-le')
        text = encoded[2*start:2*(start+length)].decode('utf-16-le')
        require(token['id'] == group['id'] and token['sourceStrokeIDs'] == group['strokeIDs'] and
                token['observationIndex'] == index and line['text'] == raw and line['bounds'] == group['bounds']
                and line.get('confidence') is None and text == token['text'] == raw.strip()
                and 0 <= start < start+length <= len(encoded)//2,
                'A PencilKit token does not match its real stroke group and text range')
    return tokens


def validate_stroke_candidate(result, drawing, provenance, events, protocol, resources):
    ids = provenance['strokeIDs']
    tokens = pencilkit_tokens(result, drawing, ids, events, protocol)
    # Select in product order, before any mathematical reference is used.
    candidate = next((c for c in result['layoutCandidates'] if c['kind'] == 'fraction'), None)
    require(candidate is not None, 'Missing handwritten fraction candidate')
    require(candidate['requiresCorrection'] is True and candidate['sourceStrokeIDs'] == ids and
            candidate['id'] and candidate['expression'].strip() and candidate['evidence'] and candidate['limitations'],
            'Missing candidate stroke provenance or mandatory review')
    evidence = candidate.get('formulaEvidence')
    if evidence is not None:
        formula, raster = evidence['formula'], evidence['raster']
        supplement = result.get('handwritingFormula') or {}
        require(supplement.get('candidateIDs') == [candidate['id']] and supplement.get('status') == 'candidate'
                and candidate.get('source') == supplement.get('source') == 'coreml-formula-drawing'
                and candidate.get('engineVersion') == supplement.get('engineVersion')
                and supplement.get('formula') == formula and supplement.get('rasterization') == raster,
                'The candidate and whole-drawing provenance do not describe the same observation')
        require(candidate['sourceTokenIDs'] == [] and candidate['sourceObservationIndices'] == []
                and candidate['expression'] == candidate['latex'] == formula['rawLaTeX'],
                'Model proposal rewrote raw LaTeX or claimed PencilKit tokens')
        validate_model_evidence(result, formula, raster, drawing, provenance, events)
        verify_tokens(formula, resources)
    else:
        require(len(tokens) == 3 and candidate['sourceTokenIDs'] == [t['id'] for t in tokens] and
                candidate['sourceObservationIndices'] == [0, 1, 2], 'Missing actual PencilKit fraction tokens')
        top, rule, bottom = [t['text'] for t in tokens]
        require(rule and all(c in '−-—–_¯―' for c in rule) and
                candidate['expression'] == f'({top})/({bottom})' and
                candidate['latex'] == r'\frac{'+top+'}{'+bottom+'}', 'Fraction differs from PencilKit observations')
    return candidate


def verify_correction(expression, exchange, check):
    """Test the actual candidate first. Never send a reference to recognition."""
    check['recognizedExpression'] = expression
    check['mathematicalChecks'] = []
    for stage, denominator, exact in [('recognized', '3', '2/3'), ('edited', '4', '1/2')]:
        if stage == 'edited':
            prefix, digit, suffix = expression.rpartition('3')
            require(digit and not any(c.isdigit() for c in suffix), 'Cannot edit the actual denominator')
            expression = prefix+'4'+suffix
            check['simulatedUserEdit'] = expression
        requests = {op: {'operation': op, 'arguments': {'expression': expression}} for op in ('parse', 'evaluate')}
        results = exchange(stage, requests)
        expected = {'kind': 'binary', 'operation': '/',
                    'left': {'kind': 'number', 'value': {'numerator': '2', 'denominator': '1'}},
                    'right': {'kind': 'number', 'value': {'numerator': denominator, 'denominator': '1'}}}
        issues = check_evaluation(results['evaluate'], {'exact': exact})
        if results['parse'] != expected:
            issues.append('Wrong handwritten numerator, fraction structure or denominator')
        if results['evaluate'].get('text') != exact:
            issues.append('Displayed result differs from the exact value')
        check['mathematicalChecks'].append({'stage': stage, 'requests': requests, 'results': results,
            'expectedAST': expected, 'expectedValue': exact, 'issues': issues, 'passed': not issues})
        require(not issues, stage+' fraction: '+'; '.join(issues))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', type=Path, default=ROOT/'dist/Axiom.app')
    parser.add_argument('--derived-image', type=Path,
                        default=ROOT/'artifacts/formula-recognition/handwriting-raster-isolated.png')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/handwriting-diagnostics')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    output = args.output.resolve()
    receipt = {'schemaVersion': 2, 'strokeTextChecks': [], 'startedAtUTC': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(), 'commands': [],
               'status': 'not-run', 'fullRecognitionAcceptance': 'not-established',
               'scope': 'Separate real PencilKit text, original-stroke formula, and derived-PNG formula requests. '
                        'Both packaged text endpoints must retain a usable, sourced fraction and pass independent '
                        'structure and exact-value checks before and after a simulated manual edit. '
                        'Crash reruns under LLDB preserve the first stopped stack; no substituted transcript or inference.'}
    failures = []
    environment = {key: os.environ[key] for key in ('HOME', 'USER', 'LOGNAME') if key in os.environ}
    environment.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin', LANG='en_US.UTF-8', LC_ALL='en_US.UTF-8',
                       AXIOM_RECOGNITION_DIAGNOSTICS='1')

    def execute(command, *, name, work, stdin=None, timeout=170):
        record = {'name': name, 'argv': [str(value) for value in command], 'stdin': stdin,
                  'timeoutSeconds': timeout, 'startedAtUTC': datetime.now(timezone.utc).isoformat()}
        receipt['commands'].append(record)
        start = time.monotonic()
        try:
            result = subprocess.run(record['argv'], cwd=work, env=environment, input=stdin,
                                    text=True, capture_output=True, timeout=timeout)
            record.update(exitCode=result.returncode, stdout=result.stdout, stderr=result.stderr)
        except subprocess.TimeoutExpired as error:
            def decoded(value):
                return value.decode(errors='replace') if isinstance(value, bytes) else value or ''
            record.update(timedOut=True, stdout=decoded(error.stdout), stderr=decoded(error.stderr))
        except OSError as error:
            record.update(executionError=str(error), stdout='', stderr='')
        record['elapsedSeconds'] = time.monotonic()-start
        record['stageEvents'] = trace_events(record['stderr'])
        record['lastStageEvent'] = record['stageEvents'][-1] if record['stageEvents'] else None
        (output/(name+'.stdout.txt')).write_text(record['stdout'])
        (output/(name+'.stderr.txt')).write_text(record['stderr'])
        return record

    def debug_crash(command, stdin, name, work):
        input_file = output/(name+'.input.jsonl')
        input_file.write_text(stdin)
        stdout_file, stderr_file = output/(name+'.lldb-process.stdout.txt'), output/(name+'.lldb-process.stderr.txt')
        launch = 'process launch -i '+shlex.quote(str(input_file))+' -o '+shlex.quote(str(stdout_file))+' -e '+shlex.quote(str(stderr_file))
        debugger = ['/usr/bin/xcrun', 'lldb', '--batch', '--no-lldbinit',
                    '-o', 'settings set target.disable-aslr false', '-o', launch,
                    '-k', 'thread backtrace all', '-k', 'image list -o -f', '--', *map(str, command)]
        record = execute(debugger, name=name+'-lldb', work=work, timeout=190)
        record['debuggerOnly'] = True
        record['countsAsPassingRecognition'] = False
        record['processStdout'] = stdout_file.read_text(errors='replace') if stdout_file.exists() else None
        record['processStderr'] = stderr_file.read_text(errors='replace') if stderr_file.exists() else None
        record['processStageEvents'] = trace_events(record['processStderr'] or '')
        record['backtraceObserved'] = 'stop reason =' in record['stdout'] and 'frame #0' in record['stdout']

    try:
        if platform.system() != 'Darwin' or platform.machine() != 'arm64':
            raise RuntimeError('Actual Apple Silicon macOS is required; no native diagnostic command executed')
        source = args.app.resolve(strict=True)
        receipt.update(sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                       worktreeChanges=git_metadata('status', '--porcelain').splitlines())
        drawing, provenance = load_handwriting_fixture()
        receipt['drawingSource'] = provenance
        with tempfile.TemporaryDirectory(prefix='axiom-handwriting-diagnostic-', dir='/private/tmp') as temporary:
            work = Path(temporary).resolve()
            copied = work/'Axiom.app'
            copy_result = execute(['/usr/bin/ditto', source, copied], name='relocate-app', work=work)
            if copy_result.get('exitCode') != 0:
                raise RuntimeError('Could not relocate the real application')
            receipt['relocatedBundle'] = str(copied)
            receipt['binarySHA256'] = {}
            resources = copied/'Contents/Resources/FormulaRecognition'
            cases = [('stroke-text', {'drawing': drawing, 'imageMode': 'text', 'languages': ['en-US']}),
                     ('stroke-formula', {'drawing': drawing, 'imageMode': 'formula', 'maxSteps': 1024, 'timeoutSeconds': 120})]
            if args.derived_image.is_file():
                original = args.derived_image.read_bytes()
                image = work/'derived-handwriting.png'
                image.write_bytes(original)
                receipt['derivedImage'] = {'path': str(args.derived_image), 'bytes': len(original),
                                           'sha256': hashlib.sha256(original).hexdigest(),
                                           'copiedUnchanged': True}
                cases.append(('derived-image-formula', {'path': str(image), 'imageMode': 'formula', 'maxSteps': 1024, 'timeoutSeconds': 120}))
            else:
                receipt['derivedImage'] = {'path': str(args.derived_image), 'status': 'not-produced',
                                           'reason': 'The isolated native raster test must produce this PNG; no replacement image generated'}
                failures.append('The isolated native raster PNG is unavailable')
            for case, arguments in cases:
                for protocol, filename in [('CLI', 'axiom'), ('MCP', 'axiom-mcp')]:
                    executable = copied/'Contents/Helpers'/filename
                    name = case+'-'+protocol.lower()
                    command = [executable, '--root', work] + (['serve'] if protocol == 'CLI' else [])

                    def invoke(label, requests):
                        stdin = wire_input(protocol, requests)
                        record = execute(command, name=label, work=work, stdin=stdin)
                        if record.get('exitCode', 0) < 0:
                            debug_crash(command, stdin, label, work)
                        return record

                    def exchange(stage, requests):
                        return read_replies(invoke(name+'-'+stage, requests), protocol, requests)

                    check = {'protocol': protocol, 'name': name, 'passed': False}
                    if case == 'stroke-text':
                        receipt['strokeTextChecks'].append(check)
                    try:
                        receipt['binarySHA256'][filename] = sha256(executable)
                        record = invoke(name, {'diagnostic': {'operation': 'recognize', 'arguments': arguments}})
                        result = inspect_result(record, protocol)
                        if case == 'stroke-text':
                            check['observation'] = record['recognitionObservation']
                            candidate = validate_stroke_candidate(result, drawing, provenance,
                                                                  record['stageEvents'], protocol, resources)
                            check['candidateID'] = candidate['id']
                            check['candidateSource'] = ('coreml-formula-drawing' if candidate.get('formulaEvidence')
                                                        else 'pencilkit-stroke-subsets')
                            verify_correction(candidate['expression'], exchange, check)
                            check['passed'] = True
                    except Exception as error:
                        # One bad response must not suppress another protocol, raster or inference probe.
                        check['error'] = {'type': type(error).__name__, 'message': str(error)}
                        failures.append(name)
                        receipt.setdefault('caseErrors', {})[name] = check['error']
            require({item['protocol'] for item in receipt['strokeTextChecks'] if item['passed']} == {'CLI', 'MCP'},
                    'Not all packaged stroke-text fraction checks passed')
            require(receipt['sourceFingerprint'] == source_fingerprint(), 'Source changed during diagnostics')
        receipt['status'] = 'diagnostic-failures' if failures else 'processes-completed'
    except Exception as error:
        failures.append(str(error))
        receipt['status'] = 'diagnostic-failures'
    receipt['failures'] = failures
    receipt['finishedAtUTC'] = datetime.now(timezone.utc).isoformat()
    (output/'Results.json').write_text(json.dumps(receipt, indent=2)+'\n')
    print(json.dumps({'status': receipt['status'], 'commands': len(receipt['commands']), 'failures': failures,
                      'fullRecognitionAcceptance': 'not-established'}))
    return 1 if failures else 0


if __name__ == '__main__':
    raise SystemExit(main())
