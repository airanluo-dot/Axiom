#!/usr/bin/env python3
"""Verify real relocated CLI/MCP formula recognition; no probe or model-path fallback."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
import time
import traceback
import zipfile

from bundle_formula_model import verify_bundle
from release_gate import source_fingerprint
from test_formula_context_reference import check_evaluation
from test_native_bundle import require, sha256
from test_precision_reference import git_metadata
from version import ROOT, version

LOCK = ROOT/'ThirdParty/formula-model-probe.lock.json'
REFERENCES = ROOT/'Docs/ValidationCases/RecognizedLaTeX.json'


def decoded_tokens(ids, vocabulary, special):
    """Check the declared byte-level format using the pinned vocabulary.

    This checks token/text preservation, not recognition accuracy. Mathematical
    expectations come separately from the original printed expressions.
    """
    visible = set(range(33, 127)) | set(range(161, 173)) | set(range(174, 256))
    byte_for_character = {chr(value): value for value in visible}
    extra = 256
    for value in range(256):
        if value not in visible:
            byte_for_character[chr(extra)] = value
            extra += 1
    data = bytes(byte_for_character[character] for identifier in ids if identifier >= special
                 for character in vocabulary[identifier])
    try:
        return data.decode('utf-8'), True, hashlib.sha256(data).hexdigest()
    except UnicodeDecodeError:
        return data.decode('utf-8', errors='replace'), False, hashlib.sha256(data).hexdigest()


def validate_recognition(output, case, lock, lock_hash, vocabulary, configuration, *, incomplete=False):
    require(isinstance(output, dict), 'Recognition response must be an object')
    formula = output.get('formula')
    require(isinstance(formula, dict), 'Explicit formula recognition omitted its formula metadata')
    require(output.get('source') == 'coreml-formula-image' and output.get('recognitionLevel') == 'formula',
            'Formula mode did not call the actual shared Core ML backend')
    require(output.get('requiresCorrection') is True and output.get('languageHints') == [],
            'The candidate lost its mandatory review state')
    require(formula.get('modelName') == lock['model']['name'] and
            formula.get('modelRevision') == lock['model']['convertedRevision'] and
            formula.get('modelLockSHA256') == lock_hash and formula.get('computeUnits') == 'cpuOnly',
            'The running model identity or locked CPU configuration differs')
    require(formula.get('imageSHA256') == case['sha256'] and output.get('imageByteCount') == case['bytes'],
            'The recognizer did not receive the unchanged locked image')
    ids = formula.get('tokenIDs')
    require(isinstance(ids, list) and ids and all(type(value) is int and 0 <= value < len(vocabulary) for value in ids),
            'Missing or invalid actual token IDs')
    require(formula.get('rawTokenStrings') == [vocabulary[value] for value in ids],
            'Returned token strings differ from the pinned vocabulary')
    raw, valid_utf8, raw_hash = decoded_tokens(ids, vocabulary, configuration['tokens']['special'])
    require(formula.get('rawLaTeX') == raw and output.get('text') == raw and formula.get('rawUTF8Valid') is valid_utf8,
            'Raw text or its UTF-8 state differs from the actual returned token stream')
    require(formula.get('nativeFailure') is None and not output.get('nativeFailures'),
            'The native model retained a failure; this is not a successful recognition check')
    require(formula.get('encoderCallAttempted') is True and formula.get('encoderCallCompleted') is True,
            'The model encoder was not actually executed')
    require(formula.get('decoderCallsAttempted') == len(ids) and len(ids) <= (1 if incomplete else 1024),
            'The recorded decoder calls do not match the actual output token budget')
    times = formula.get('decoderStepMilliseconds')
    require(isinstance(times, list) and len(times) == len(ids) and
            all(type(value) in (int, float) and math.isfinite(value) and value >= 0 for value in times),
            'Missing actual decoder timings')
    for key in ('elapsedMilliseconds', 'modelLoadMilliseconds', 'preprocessingMilliseconds', 'encoderMilliseconds'):
        value = formula.get(key)
        require(type(value) in (int, float) and math.isfinite(value) and value >= 0, 'Invalid native timing: '+key)
    require(formula['elapsedMilliseconds'] >= formula['modelLoadMilliseconds'] and formula.get('withinTimeBudget') is True,
            'The native operation exceeded or misreported its requested time budget')
    require(isinstance(formula.get('preprocessing'), dict), 'No real image-preparation record was returned')
    require(all(line.get('confidence') is None for line in output.get('lines', [])),
            'Formula decoding must not invent per-character confidence')
    if incomplete:
        require(len(ids) == 1 and formula.get('termination') == 'maximum-steps' and formula.get('isComplete') is False,
                'maxSteps=1 must preserve a real incomplete token stream')
    else:
        require(raw and valid_utf8 and formula.get('isComplete') is True and formula.get('termination') == 'end-token',
                'The normal fixed-image recognition did not complete')
        require(ids[-1] == configuration['decoder']['end'] and formula.get('unexpectedSpecialTokenIDs') == [],
                'The completed output lacks its real terminal token or contains unexpected special tokens')
        kind = case['reference']['kind']
        if kind == 'multiple-unconnected-formulas':
            reasons = formula.get('regionSelectionReasons')
            require(formula.get('requiresRegionSelection') is True and isinstance(reasons, list) and reasons,
                    'The multi-formula fixture must require region selection')
            if re.search(r'\\(?:quad|qquad)\b', raw):
                require('top-level-spacing-or-region-separator' in reasons,
                        'The explicit quad separator was not flagged for region selection')
        elif kind == 'single-formula':
            require(formula.get('requiresRegionSelection') is False,
                    'A single-formula reference was flagged as an unresolved multi-region candidate')
    return {'rawLaTeX': raw, 'rawUTF8SHA256': raw_hash, 'tokenCount': len(ids),
            'termination': formula['termination'], 'isComplete': formula['isComplete'],
            'requiresRegionSelection': formula.get('requiresRegionSelection'),
            'elapsedMilliseconds': formula['elapsedMilliseconds'], 'passed': True}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', type=Path, default=ROOT/'dist/Axiom.app')
    parser.add_argument('--output', type=Path,
                        default=ROOT/'artifacts/formula-recognition-bundle/Results.json')
    args = parser.parse_args()
    receipt = {'schemaVersion': 1, 'status': 'not-run', 'startedAt': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'osVersion': platform.mac_ver()[0], 'architecture': platform.machine(),
               'commands': [], 'recognitionChecks': [], 'mathematicalChecks': [],
               'incompleteChecks': [], 'sourceBundle': str(args.app.resolve()),
               'physicalAcceptance': 'not-established', 'handwritingAcceptance': 'not-established',
               'generalRecognitionAccuracy': 'not-established',
               'scope': 'Actual relocated packaged CLI/MCP, six original images and one bounded incomplete request per protocol. '
                        'Four single-formula candidates receive independent AST/value checks; plain text and separated '
                        'formulas are never sent to parse/evaluate. No installation artifact is published.'}
    clean = {key: os.environ[key] for key in ('HOME', 'USER', 'LOGNAME') if key in os.environ}
    clean.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin', LANG='en_US.UTF-8', LC_ALL='en_US.UTF-8')
    receipt['environment'] = {'inheritedKeys': sorted(clean), 'homePreserved': clean.get('HOME') == os.environ.get('HOME'),
                              'loaderOverridesRemoved': sorted(key for key in os.environ if key.startswith(('DYLD_', 'LD_'))),
                              'runtimeModelEnvironmentSet': False, 'modelDirectoryArgumentSupplied': False}

    def run(command, cwd, *, stdin=None, timeout=60):
        record = {'argv': [str(value) for value in command], 'cwd': str(cwd), 'stdin': stdin,
                  'startedAt': datetime.now(timezone.utc).isoformat(), 'timeoutSeconds': timeout}
        receipt['commands'].append(record)
        began = time.monotonic()
        try:
            process = subprocess.run(record['argv'], cwd=cwd, env=clean, input=stdin,
                                     text=True, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired as error:
            def text(value):
                return value.decode(errors='replace') if isinstance(value, bytes) else value
            record.update(timedOut=True, stdout=text(error.stdout), stderr=text(error.stderr),
                          elapsedSeconds=time.monotonic()-began, finishedAt=datetime.now(timezone.utc).isoformat())
            raise
        record.update(exitCode=process.returncode, stdout=process.stdout, stderr=process.stderr,
                      elapsedSeconds=time.monotonic()-began, finishedAt=datetime.now(timezone.utc).isoformat())
        require(process.returncode == 0, 'Packaged command failed: '+str(record['argv']))
        return process

    def exchange(executable, protocol, requests, work, semver):
        if protocol == 'CLI':
            messages = [request for _, request in requests]
            command = [executable, '--root', work, 'serve']
        else:
            messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                         'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                                    'clientInfo': {'name': 'axiom-formula-bundle-verifier', 'version': '1'}}},
                        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
            messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                          'params': {'name': request['operation'], 'arguments': request['arguments']}}
                         for key, request in requests]
            command = [executable, '--root', work]
        native_requests = sum(request['operation'] == 'recognize' for _, request in requests)
        process = run(command, work, stdin=''.join(json.dumps(message)+'\n' for message in messages),
                      timeout=max(60, native_requests*130+30))
        replies = [json.loads(line) for line in process.stdout.splitlines()]
        if protocol == 'CLI':
            require(len(replies) == len(requests), 'CLI omitted a packaged recognition response')
            mapped = dict(zip((key for key, _ in requests), replies))
        else:
            mapped = {reply['id']: reply for reply in replies}
            require(len(replies) == len(requests)+1 and set(mapped) == {key for key, _ in requests}|{'initialize'},
                    'MCP omitted or duplicated a packaged response')
            initialized = mapped['initialize']['result']
            require(initialized['protocolVersion'] == '2025-11-25' and initialized['serverInfo']['version'] == semver,
                    'Relocated MCP handshake/version differs')
        values = {}
        for key, _ in requests:
            reply = mapped[key]
            if protocol == 'CLI':
                require(reply.get('ok') is True, 'CLI recognition/math operation failed: '+json.dumps(reply))
                values[key] = reply['result']
            else:
                tool = reply.get('result', {})
                require(tool.get('isError') is False, 'MCP recognition/math operation failed: '+json.dumps(reply))
                structured = tool['structuredContent']
                texts = [block['text'] for block in tool.get('content', []) if block.get('type') == 'text']
                require(len(texts) == 1 and json.loads(texts[0]) == structured, 'MCP text/structured result differs')
                values[key] = structured
        return values

    temporary_copy = None
    try:
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'Actual Apple Silicon macOS is required; no recognition execution was performed')
        source = args.app.resolve(strict=True)
        require(source.is_dir() and source.suffix == '.app', 'Supply the actual packaged Axiom.app')
        fingerprint = source_fingerprint()
        receipt.update(sourceCommit=git_metadata('rev-parse', 'HEAD').strip(), sourceFingerprint=fingerprint,
                       worktreeChanges=git_metadata('status', '--porcelain').splitlines())
        expected_version = version()
        lock = json.loads(LOCK.read_text()); lock_hash = sha256(LOCK)
        references = json.loads(REFERENCES.read_text())
        expected = {case['caseID']: case for case in references['cases']}
        cases = lock['cases']
        require(len(cases) == 6 and len({case['id'] for case in cases}) == 6, 'Preserve all six original image fixtures')
        require(set(expected) == {case['id'] for case in cases if case['reference']['kind'] == 'single-formula'},
                'Single-formula mathematical references differ from the locked images')
        for case in cases:
            if case['id'] in expected:
                require(expected[case['id']]['reference'] == case['reference'], 'An original mathematical reference changed')
        fixture_archive = ROOT/lock['fixtureArchive']['path']
        require(fixture_archive.stat().st_size == lock['fixtureArchive']['bytes'] and
                sha256(fixture_archive) == lock['fixtureArchive']['sha256'], 'Original image archive changed')
        receipt.update(modelLockSHA256=lock_hash, model=lock['model'], fixtureArchive=lock['fixtureArchive'],
                       mathematicalReferenceSHA256=sha256(REFERENCES), expectedVersion=expected_version)
        with tempfile.TemporaryDirectory(prefix='axiom-formula-relocation-', dir='/private/tmp') as folder:
            work = Path(folder).resolve(); copied = work/'Axiom.app'; temporary_copy = copied
            require(not work.is_relative_to(ROOT), 'The bundle must actually move outside the checkout')
            receipt.update(relocatedBundle=str(copied), workingDirectory=str(work))
            run(['/usr/bin/ditto', source, copied], work)
            for path in copied.rglob('*'):
                if path.is_symlink():
                    require(path.resolve(strict=True).is_relative_to(copied), 'A relocated resource link escapes the bundle')
            cli, mcp = copied/'Contents/Helpers/axiom', copied/'Contents/Helpers/axiom-mcp'
            require(cli.is_file() and mcp.is_file(), 'The packaged CLI/MCP entry points are missing')
            for binary in (cli, mcp):
                require(sha256(binary) == sha256(source/binary.relative_to(copied)), 'Relocated helper bytes changed')
            receipt['binarySHA256'] = {'axiom': sha256(cli), 'axiom-mcp': sha256(mcp)}
            run(['/usr/bin/codesign', '--verify', '--deep', '--strict', copied], work)
            resource = copied/'Contents/Resources/FormulaRecognition'
            require(sha256(resource/'Model.lock.json') == lock_hash, 'The relocated model lock is not the current product lock')
            manifest = verify_bundle(resource, lock)
            receipt['modelResources'] = {'relativePath': 'Contents/Resources/FormulaRecognition',
                'manifestSHA256': sha256(resource/'Manifest.json'), 'compiledFileCount': len(manifest['bundledFiles']),
                'verifiedAllManifestFiles': True}
            configuration = json.loads((resource/'config.json').read_text())
            vocabulary = (resource/'tokens.txt').read_text().splitlines()
            require(len(vocabulary) == 50_000, 'The packaged vocabulary differs from the pinned model')
            observed_version = json.loads(run([cli, '--version'], work).stdout)
            require(observed_version['version'] == expected_version['semver'] and observed_version['build'] == str(expected_version['build']),
                    'The relocated executable version differs from the source')
            receipt['actualVersion'] = observed_version
            images = work/'images'; images.mkdir()
            image_paths = {}
            with zipfile.ZipFile(fixture_archive) as archive:
                for case in cases:
                    data = archive.read(case['archiveMember'])
                    require(len(data) == case['bytes'] and hashlib.sha256(data).hexdigest() == case['sha256'],
                            'Original image member differs: '+case['id'])
                    image_paths[case['id']] = images/(case['id']+'.png')
                    image_paths[case['id']].write_bytes(data)
            recognition_requests = [(case['id'], {'operation': 'recognize', 'arguments': {
                'path': str(image_paths[case['id']]), 'imageMode': 'formula', 'maxSteps': 1024, 'timeoutSeconds': 120}}) for case in cases]
            budget_case = next(case for case in cases if case['id'] == 'swiftmath-fraction')
            recognition_requests.append(('maximum-one-step', {'operation': 'recognize', 'arguments': {
                'path': str(image_paths[budget_case['id']]), 'imageMode': 'formula', 'maxSteps': 1, 'timeoutSeconds': 120}}))
            all_outputs = {}
            for protocol, executable in [('CLI', cli), ('MCP', mcp)]:
                all_outputs[protocol] = exchange(executable, protocol, recognition_requests, work, expected_version['semver'])
            for protocol, executable in [('CLI', cli), ('MCP', mcp)]:
                outputs = all_outputs[protocol]
                mathematical_requests, mathematical_expected = [], {}
                for case in cases:
                    output = outputs[case['id']]
                    check = validate_recognition(output, case, lock, lock_hash, vocabulary, configuration)
                    receipt['recognitionChecks'].append(dict(check, protocol=protocol, caseID=case['id'], result=output))
                    if case['reference']['kind'] != 'single-formula':
                        continue
                    raw = output['formula']['rawLaTeX']
                    target = expected[case['id']]['independentExpected']
                    key = case['id']+'::parse'
                    mathematical_requests.append((key, {'operation': 'parse', 'arguments': {'expression': raw}}))
                    mathematical_expected[key] = ('parse', target['ast'])
                    for index, (variables, value) in enumerate(target['evaluations']):
                        key = case['id']+'::evaluate'+str(index)
                        mathematical_requests.append((key, {'operation': 'evaluate', 'arguments': {'expression': raw, 'variables': variables}}))
                        mathematical_expected[key] = ('evaluate', value)
                partial = outputs['maximum-one-step']
                partial_check = validate_recognition(partial, budget_case, lock, lock_hash, vocabulary, configuration, incomplete=True)
                receipt['incompleteChecks'].append(dict(partial_check, protocol=protocol, result=partial,
                                                       mathematicalEvaluationAttempted=False))
                results = exchange(executable, protocol, mathematical_requests, work, expected_version['semver'])
                for key, request in mathematical_requests:
                    operation, target = mathematical_expected[key]
                    issues = ([] if results[key] == target else ['Independent printed structure differs']) if operation == 'parse' else check_evaluation(results[key], target)
                    receipt['mathematicalChecks'].append({'protocol': protocol, 'id': key, 'request': request,
                        'expected': target, 'result': results[key], 'issues': issues, 'passed': not issues})
                require(all(item['passed'] for item in receipt['mathematicalChecks']), 'A printed single-formula AST/value check failed')
            receipt['rawOutputComparison'] = {case['id']: {
                'rawTextEqualBetweenProtocols': all_outputs['CLI'][case['id']]['formula']['rawLaTeX'] == all_outputs['MCP'][case['id']]['formula']['rawLaTeX'],
                'tokenIDsEqualBetweenProtocols': all_outputs['CLI'][case['id']]['formula']['tokenIDs'] == all_outputs['MCP'][case['id']]['formula']['tokenIDs']
            } for case in cases}
            require(len(receipt['recognitionChecks']) == 12 and len(receipt['incompleteChecks']) == 2 and
                    len(receipt['mathematicalChecks']) == 20, 'A required packaged recognition or mathematical check was omitted')
            receipt.update(normalRecognitionCasesPerProtocol=6, incompleteRequestsPerProtocol=1,
                           mathematicalRequestsPerProtocol=10, nonSingleMathematicalRequests=0)
            require(source_fingerprint() == fingerprint, 'Source changed during actual packaged validation')
            receipt['status'] = 'passed'
    except Exception as error:
        receipt['status'] = 'failed' if receipt['commands'] else 'not-run'
        receipt['error'] = {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}
        print('Packaged formula recognition verification failed: '+str(error), file=sys.stderr)
    finally:
        receipt['temporaryCopyRemoved'] = temporary_copy is not None and not temporary_copy.exists()
        receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False)+'\n')
    print(f'Packaged formula recognition: {receipt["status"]}; receipt: {args.output}')
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
