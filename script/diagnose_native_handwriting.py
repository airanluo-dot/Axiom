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

from test_formula_recognition_bundle import load_handwriting_fixture
from version import ROOT


def trace_events(stderr):
    events = []
    for line in stderr.splitlines():
        if line.startswith('AXIOM_RECOGNITION_TRACE '):
            try:
                events.append(json.loads(line.removeprefix('AXIOM_RECOGNITION_TRACE ')))
            except json.JSONDecodeError:
                pass  # The unchanged stderr still preserves incomplete writes.
    return events


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', type=Path, default=ROOT/'dist/Axiom.app')
    parser.add_argument('--derived-image', type=Path,
                        default=ROOT/'artifacts/formula-recognition/handwriting-raster-isolated.png')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/handwriting-diagnostics')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    output = args.output.resolve()
    receipt = {'schemaVersion': 1, 'startedAtUTC': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(), 'commands': [],
               'status': 'not-run', 'fullRecognitionAcceptance': 'not-established',
               'scope': 'Separate default stroke requests with preserved PencilKit text and any separately sourced formula supplement, '
                        'explicit original-stroke formula, and derived-PNG formula requests. '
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
        record['elapsedSeconds'] = time.monotonic()-start
        record['stageEvents'] = trace_events(record['stderr'])
        record['lastStageEvent'] = record['stageEvents'][-1] if record['stageEvents'] else None
        (output/(name+'.stdout.txt')).write_text(record['stdout'])
        (output/(name+'.stderr.txt')).write_text(record['stderr'])
        return record

    def inspect_result(record, protocol):
        try:
            replies = [json.loads(line) for line in record['stdout'].splitlines() if line.strip()]
            if protocol == 'CLI':
                reply = replies[-1]
                if reply.get('ok') is not True:
                    raise ValueError('CLI reported an operation error')
                result = reply['result']
            else:
                reply = next(reply for reply in replies if reply.get('id') == 'diagnostic')
                tool = reply.get('result', {})
                if tool.get('isError') is not False:
                    raise ValueError('MCP reported an operation error')
                result = tool['structuredContent']
            record['recognitionObservation'] = {
                'source': result.get('source'), 'textReturned': bool(result.get('text')),
                'candidateCount': len(result.get('layoutCandidates') or []),
                'fractionCandidateCount': sum(candidate.get('kind') == 'fraction' for candidate in result.get('layoutCandidates') or []),
                'formulaComplete': (result.get('formula') or {}).get('isComplete'),
                'formulaTermination': (result.get('formula') or {}).get('termination'),
                'candidateSources': [candidate.get('source') for candidate in result.get('layoutCandidates') or []],
                'pencilKitWholeTextReturned': (result.get('strokeLayout') or {}).get('wholeTextReturned'),
                'pencilKitGroupTexts': [group.get('text') for group in (result.get('strokeLayout') or {}).get('groups', [])],
                'supplementSource': (result.get('handwritingFormula') or {}).get('source'),
                'supplementStatus': (result.get('handwritingFormula') or {}).get('status'),
                'supplementFormulaComplete': ((result.get('handwritingFormula') or {}).get('formula') or {}).get('isComplete'),
                'supplementFormulaTermination': ((result.get('handwritingFormula') or {}).get('formula') or {}).get('termination'),
                'supplementFailure': (result.get('handwritingFormula') or {}).get('failure')}
            return True
        except (ValueError, KeyError, IndexError, StopIteration) as error:
            record['responseError'] = str(error)
            return False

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
        drawing, provenance = load_handwriting_fixture()
        receipt['drawingSource'] = provenance
        with tempfile.TemporaryDirectory(prefix='axiom-handwriting-diagnostic-', dir='/private/tmp') as temporary:
            work = Path(temporary).resolve()
            copied = work/'Axiom.app'
            copy_result = execute(['/usr/bin/ditto', source, copied], name='relocate-app', work=work)
            if copy_result.get('exitCode') != 0:
                raise RuntimeError('Could not relocate the real application')
            receipt['relocatedBundle'] = str(copied)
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
                    if protocol == 'CLI':
                        command = [executable, '--root', work, 'serve']
                        messages = [{'operation': 'recognize', 'arguments': arguments}]
                    else:
                        command = [executable, '--root', work]
                        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                                     'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                                                'clientInfo': {'name': 'axiom-handwriting-diagnostic', 'version': '1'}}},
                                    {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
                                    {'jsonrpc': '2.0', 'id': 'diagnostic', 'method': 'tools/call',
                                     'params': {'name': 'recognize', 'arguments': arguments}}]
                    stdin = ''.join(json.dumps(message)+'\n' for message in messages)
                    name = case+'-'+protocol.lower()
                    result = execute(command, name=name, work=work, stdin=stdin)
                    if result.get('exitCode') != 0 or not inspect_result(result, protocol):
                        failures.append(name)
                    if result.get('exitCode', 0) < 0:
                        debug_crash(command, stdin, name, work)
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
