#!/usr/bin/env python3
"""Verify relocated CLI/MCP image and drawing formula recognition; no fallback probe."""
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
HANDWRITING_FIXTURE = ROOT/'Docs/ValidationCases/HandwritingFraction.strokes.json'
HANDWRITING_ARCHIVE = ROOT/'Docs/Evidence/Build48-Native-CI.zip'
HANDWRITING_ARCHIVE_SHA256 = 'ed5afc73a95947657319a66cfc7a15056b314a6250c3179fa8f93d55b782ff63'
HANDWRITING_MEMBER = 'artifacts/recognition/handwriting-fraction.strokes.json'
HANDWRITING_SHA256 = '1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf'
HANDWRITING_ID = 'handwriting-fraction'


def load_handwriting_fixture():
    """Read original pen samples, without rendering or generating any transcript."""
    raw = HANDWRITING_FIXTURE.read_bytes()
    require(len(raw) == 2885 and hashlib.sha256(raw).hexdigest() == HANDWRITING_SHA256,
            'The original handwriting fixture bytes changed')
    require(sha256(HANDWRITING_ARCHIVE) == HANDWRITING_ARCHIVE_SHA256,
            'The original native handwriting evidence archive changed')
    with zipfile.ZipFile(HANDWRITING_ARCHIVE) as archive:
        require(archive.read(HANDWRITING_MEMBER) == raw,
                'The tracked handwriting fixture differs from the original archived input')
    drawing = json.loads(raw)
    identifiers = [f'00000000-0000-4000-8000-{index:012d}' for index in range(1, 4)]
    require([stroke['id'] for stroke in drawing['strokes']] == identifiers and
            sum(len(stroke['points']) for stroke in drawing['strokes']) == 27,
            'Original stroke identifiers or point samples changed')
    # The locked native fixture was written by JSONEncoder with sortedKeys and
    # prettyPrinted. Remove only insignificant JSON whitespace, preserving its
    # exact numeric/string spelling, to obtain the same sortedKeys byte format.
    # This is not a general replacement for Foundation's number serialization.
    compact, quoted, escaped = bytearray(), False, False
    for byte in raw:
        if quoted or byte not in b' \t\r\n':
            compact.append(byte)
        if quoted:
            if escaped:
                escaped = False
            elif byte == 92:
                escaped = True
            elif byte == 34:
                quoted = False
        elif byte == 34:
            quoted = True
    require(not quoted and json.loads(compact) == drawing, 'Original JSON compaction changed the input')
    evidence = {'caseID': HANDWRITING_ID, 'path': str(HANDWRITING_FIXTURE.relative_to(ROOT)),
                'archive': str(HANDWRITING_ARCHIVE.relative_to(ROOT)), 'archiveSHA256': HANDWRITING_ARCHIVE_SHA256,
                'archiveMember': HANDWRITING_MEMBER, 'sourceBytes': len(raw), 'sourceSHA256': HANDWRITING_SHA256,
                'canonicalBytes': len(compact), 'canonicalSHA256': hashlib.sha256(compact).hexdigest(),
                'canonicalReference': 'Only whitespace removed from the original sortedKeys Foundation JSON; numeric spellings unchanged',
                'strokeIDs': identifiers, 'strokeCount': 3, 'pointCount': 27,
                'nativeRasterizationPerformedByVerifier': False}
    return drawing, evidence


def validate_drawing_metadata(output, drawing, source, *, supplement=None):
    require(output.get('sourceDrawing') == drawing, 'The formula result lost or changed original pen samples')
    raster = output.get('formulaDrawing') if supplement is None else supplement.get('rasterization')
    formula = output.get('formula') if supplement is None else supplement.get('formula')
    require(isinstance(raster, dict), 'Drawing recognition omitted native rasterization provenance')
    require(raster.get('strokeIDs') == source['strokeIDs'] and raster.get('strokeCount') == 3 and
            raster.get('pointCount') == 27, 'The rasterization used different stroke identities or samples')
    require(raster.get('sourceDrawingCanonicalSHA256') == source['canonicalSHA256'] and
            raster.get('sourceDrawingCanonicalByteCount') == source['canonicalBytes'] and
            raster.get('sourceDrawingEncoding') == 'Foundation JSONEncoder sortedKeys; not a hash of original imported file bytes',
            'The native canonical drawing evidence differs from the unchanged archived structure')
    for key in ('nativeDrawingSHA256', 'pngSHA256', 'rgbaBytesSHA256'):
        require(isinstance(raster.get(key), str) and re.fullmatch(r'[0-9a-f]{64}', raster[key]) is not None,
                'Missing actual native drawing/image hash: '+key)
    for key in ('nativeDrawingByteCount', 'pngByteCount', 'pixelWidth', 'pixelHeight'):
        require(type(raster.get(key)) is int and raster[key] > 0, 'Invalid native drawing/image size: '+key)
    require(raster.get('maximumPixelSide') == 2048 and max(raster['pixelWidth'], raster['pixelHeight']) <= 2048,
            'The native drawing exceeded its image allocation bound')
    require(raster.get('nativeAPI') == 'PKDrawing.draw(in:frame:from:darkUserInterfaceStyle:)' and
            raster.get('colorSpace') == 'sRGB' and raster.get('background') == 'opaque white RGBA(255,255,255,255)' and
            raster.get('darkUserInterfaceStyle') is False and raster.get('paddingPoints') == 12,
            'The explicit native renderer or appearance configuration differs')
    require(type(raster.get('requestedScale')) in (int, float) and
            math.isfinite(raster['requestedScale']) and 0 < raster['requestedScale'] <= 4 and
            raster.get('contextTransform') == [1, 0, 0, 1, 0, 0],
            'The original top-left pen coordinate system was not explicitly retained')
    for key in ('drawingBounds', 'renderBounds'):
        bounds = raster.get(key)
        require(isinstance(bounds, dict) and bounds.get('unit') == 'points' and bounds.get('origin') == 'topLeft' and
                all(type(bounds.get(axis)) in (int, float) and math.isfinite(bounds[axis])
                    for axis in ('x', 'y', 'width', 'height')) and bounds['width'] > 0 and bounds['height'] > 0,
                'Missing finite native drawing geometry: '+key)
    bounds, rendered = raster['drawingBounds'], raster['renderBounds']
    points = [point for stroke in drawing['strokes'] for point in stroke['points']]
    require(all(bounds['x'] <= point['x'] <= bounds['x']+bounds['width'] and
                bounds['y'] <= point['y'] <= bounds['y']+bounds['height'] for point in points),
            'The reported native bounds do not contain the original pen samples')
    require(rendered['x'] <= bounds['x']-12 and rendered['y'] <= bounds['y']-12 and
            rendered['x']+rendered['width'] >= bounds['x']+bounds['width']+12 and
            rendered['y']+rendered['height'] >= bounds['y']+bounds['height']+12,
            'The rendered image omitted the original drawing or its declared padding')
    elapsed = raster.get('elapsedMilliseconds')
    require(type(elapsed) in (int, float) and math.isfinite(elapsed) and elapsed >= 0,
            'Missing actual native rasterization time')
    require(formula.get('imageSHA256') == raster['pngSHA256'],
            'Formula inference did not identify the same PNG as native rasterization')
    if supplement is None:
        require(output.get('imageByteCount') == raster['pngByteCount'],
                'Explicit formula inference reported a different PNG byte count')
    return {'originalDrawingPreserved': True, 'canonicalDrawingVerified': True,
            'rasterization': raster, 'imageHashMatchesInference': True,
            'pngAndArchiveBytesReturnedByProtocol': False,
            'byteVerificationScope': 'Original source and canonical JSON verified here; native tests separately retain PNG/PKDrawing bytes'}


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


def validate_recognition(output, case, lock, lock_hash, vocabulary, configuration, *, incomplete=False,
                         drawing_input=None):
    require(isinstance(output, dict), 'Recognition response must be an object')
    formula = output.get('formula')
    require(isinstance(formula, dict), 'Explicit formula recognition omitted its formula metadata')
    source = 'coreml-formula-image' if drawing_input is None else 'coreml-formula-drawing'
    require(output.get('source') == source and output.get('recognitionLevel') == 'formula',
            'Formula mode did not call the actual shared Core ML backend')
    require(output.get('requiresCorrection') is True and output.get('languageHints') == [],
            'The candidate lost its mandatory review state')
    require(formula.get('modelName') == lock['model']['name'] and
            formula.get('modelRevision') == lock['model']['convertedRevision'] and
            formula.get('modelLockSHA256') == lock_hash and formula.get('computeUnits') == 'cpuOnly',
            'The running model identity or locked CPU configuration differs')
    drawing_evidence = None
    if drawing_input is None:
        require(formula.get('imageSHA256') == case['sha256'] and output.get('imageByteCount') == case['bytes'],
                'The recognizer did not receive the unchanged locked image')
    else:
        drawing_evidence = validate_drawing_metadata(output, *drawing_input)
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
    check = {'rawLaTeX': raw, 'rawUTF8SHA256': raw_hash, 'tokenCount': len(ids),
            'termination': formula['termination'], 'isComplete': formula['isComplete'],
            'requiresRegionSelection': formula.get('requiresRegionSelection'),
            'elapsedMilliseconds': formula['elapsedMilliseconds'], 'passed': True}
    if drawing_evidence is not None:
        check['drawingEvidence'] = drawing_evidence
    return check


def validate_stroke_candidate(output, drawing, source, lock, lock_hash, vocabulary, configuration):
    """Check actual default-stroke output; mathematics is checked afterwards.

    PencilKit text/group fields keep their own meaning. A Core ML candidate
    must carry separate real token/raster evidence and cannot claim PK glyphs.
    """
    require(output.get('source') == 'pencilkit-strokes' and output.get('sourceDrawing') == drawing,
            'Default stroke recognition changed its primary source or original pen samples')
    require(output.get('requiresCorrection') is True and output.get('recognitionLevel') is None and
            output.get('formula') is None and output.get('formulaDrawing') is None,
            'Default stroke recognition replaced its primary contract with an explicit formula result')
    require(all(line.get('confidence') is None for line in output.get('lines', [])),
            'PencilKit does not expose the claimed confidence')
    layout = output.get('strokeLayout') or {}
    groups = layout.get('groups') or []
    require(groups and all(group.get('recognitionAttempted') is True for group in groups) and
            {identity for group in groups for identity in group['strokeIDs']} == set(source['strokeIDs']),
            'Original native stroke-group recognition evidence was omitted')
    if layout.get('wholeTextReturned') is False:
        require(output.get('text') == '', 'A nil PencilKit transcript was silently replaced')
    layout_source = output.get('layoutSource') or {}
    require(layout_source.get('recognitionLevel') == 'stroke-subsets', 'Original PK subset layout source was replaced')
    candidates = [candidate for candidate in output.get('layoutCandidates') or [] if candidate.get('kind') == 'fraction']
    require(candidates, 'The original handwritten drawing produced no fraction candidate in the shared stroke interface')
    candidate = candidates[0]
    require(candidate.get('requiresCorrection') is True and candidate.get('sourceStrokeIDs') == source['strokeIDs'],
            'The fraction candidate lost correction or original stroke identities')
    require(isinstance(candidate.get('expression'), str) and candidate['expression'], 'Missing actual candidate expression')
    provider = candidate.get('source')
    check = {'passed': True, 'candidate': candidate, 'candidateSource': provider,
             'pencilKitWholeTextReturned': layout.get('wholeTextReturned'),
             'pencilKitGroupTexts': [group.get('text') for group in groups],
             'coreMLSupplementUsed': provider == 'coreml-formula-drawing'}
    if provider == 'coreml-formula-drawing':
        supplement = output.get('handwritingFormula') or {}
        require(supplement.get('source') == provider and supplement.get('status') == 'candidate' and
                candidate['id'] in supplement.get('candidateIDs', []) and
                supplement.get('trigger') == 'no-usable-pencilkit-math-candidate',
                'The mathematical candidate lacks a separately identified actual model request')
        require(candidate.get('engineVersion') == supplement.get('engineVersion') and
                candidate.get('heuristicVersion') == 'coreml-formula-ast-1' and
                candidate.get('sourceTokenIDs') == [] and candidate.get('sourceObservationIndices') == [],
                'A model candidate incorrectly claims PencilKit characters or geometry-only inference')
        formula = supplement.get('formula') or {}
        require(formula.get('modelName') == lock['model']['name'] and
                formula.get('modelRevision') == lock['model']['convertedRevision'] and
                formula.get('modelLockSHA256') == lock_hash and formula.get('computeUnits') == 'cpuOnly',
                'The supplementary model identity differs from the verified local pack')
        ids = formula.get('tokenIDs')
        require(isinstance(ids, list) and ids and all(type(value) is int and 0 <= value < len(vocabulary) for value in ids),
                'Missing actual supplementary token IDs')
        require(formula.get('rawTokenStrings') == [vocabulary[value] for value in ids],
                'Supplementary raw token strings differ from the locked vocabulary')
        raw, valid, raw_hash = decoded_tokens(ids, vocabulary, configuration['tokens']['special'])
        require(raw == formula.get('rawLaTeX') == candidate.get('latex') == candidate.get('expression') and valid and
                formula.get('rawUTF8Valid') is True and formula.get('unexpectedSpecialTokenIDs') == [],
                'The candidate did not preserve the actual model token stream')
        require(formula.get('isComplete') is True and formula.get('termination') == 'end-token' and
                ids[-1] == configuration['decoder']['end'] and formula.get('requiresRegionSelection') is False and
                formula.get('withinTimeBudget') is True and formula.get('nativeFailure') is None and
                supplement.get('failure') is None and supplement.get('parsingError') is None,
                'An incomplete, separated or failed model output became a selectable candidate')
        require(formula.get('encoderCallAttempted') is True and formula.get('encoderCallCompleted') is True and
                formula.get('decoderCallsAttempted') == len(ids) and 0 < len(ids) <= 1024,
                'No actual bounded encoder/decoder execution was recorded')
        times = formula.get('decoderStepMilliseconds')
        require(isinstance(times, list) and len(times) == len(ids) and
                all(type(value) in (int, float) and math.isfinite(value) and value >= 0 for value in times),
                'Missing actual supplementary decoder timings')
        check['rawUTF8SHA256'] = raw_hash
        check['drawingEvidence'] = validate_drawing_metadata(output, drawing, source, supplement=supplement)
    else:
        # A future native PK revision may return the correct glyphs. Preserve
        # its successful path instead of requiring an unnecessary model call.
        known = {token['id'] for token in layout_source.get('tokens', [])}
        require(candidate.get('heuristicVersion') == 'geometry-2' and candidate.get('sourceTokenIDs') and
                set(candidate['sourceTokenIDs']).issubset(known),
                'The geometric fraction lacks real observed PK tokens')
    return check


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', type=Path, default=ROOT/'dist/Axiom.app')
    parser.add_argument('--output', type=Path,
                        default=ROOT/'artifacts/formula-recognition-bundle/Results.json')
    args = parser.parse_args()
    receipt = {'schemaVersion': 3, 'status': 'not-run', 'startedAt': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'osVersion': platform.mac_ver()[0], 'architecture': platform.machine(),
               'commands': [], 'recognitionChecks': [], 'mathematicalChecks': [],
               'imageProtocolFailures': [],
               'incompleteChecks': [], 'drawingRecognitionChecks': [], 'drawingMathematicalChecks': [],
               'sharedStrokeRecognitionChecks': [], 'sharedStrokeMathematicalChecks': [], 'sharedStrokeCorrectionChecks': [],
               'sourceBundle': str(args.app.resolve()),
               'physicalAcceptance': 'not-established', 'handwritingAcceptance': 'not-established',
               'generalRecognitionAccuracy': 'not-established',
               'scope': 'Actual relocated packaged CLI/MCP, six unchanged original images, one original archived pen drawing, '
                        'one bounded incomplete image request, and the default shared stroke path per protocol. '
                        'Four single-formula candidates receive independent AST/value checks; plain text and separated '
                        'formulas are never sent to parse/evaluate. The drawing mathematical reference is used only after '
                        'real inference. No installation artifact is published.'}
    clean = {key: os.environ[key] for key in ('HOME', 'USER', 'LOGNAME') if key in os.environ}
    clean.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin', LANG='en_US.UTF-8', LC_ALL='en_US.UTF-8',
                 AXIOM_RECOGNITION_DIAGNOSTICS='1')
    receipt['environment'] = {'inheritedKeys': sorted(clean), 'homePreserved': clean.get('HOME') == os.environ.get('HOME'),
                              'loaderOverridesRemoved': sorted(key for key in os.environ if key.startswith(('DYLD_', 'LD_'))),
                              'runtimeModelEnvironmentSet': False, 'modelDirectoryArgumentSupplied': False,
                              'synchronousStageDiagnostics': True}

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
        drawing, drawing_source = load_handwriting_fixture()
        receipt['handwritingFixture'] = drawing_source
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
                try:
                    outputs = exchange(executable, protocol, recognition_requests, work, expected_version['semver'])
                    all_outputs[protocol] = outputs
                except Exception as error:
                    receipt['imageProtocolFailures'].append({'protocol': protocol, 'stage': 'image-recognition-exchange',
                        'error': {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}})
                    continue
                mathematical_requests, mathematical_expected = [], {}
                for case in cases:
                    output = outputs[case['id']]
                    record = {'protocol': protocol, 'caseID': case['id'], 'result': output, 'passed': False}
                    receipt['recognitionChecks'].append(record)
                    try:
                        check = validate_recognition(output, case, lock, lock_hash, vocabulary, configuration)
                        record.update(check)
                    except Exception as error:
                        record['error'] = {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}
                        continue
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
                partial_record = {'protocol': protocol, 'result': partial, 'passed': False, 'mathematicalEvaluationAttempted': False}
                receipt['incompleteChecks'].append(partial_record)
                try:
                    partial_check = validate_recognition(partial, budget_case, lock, lock_hash, vocabulary, configuration, incomplete=True)
                    partial_record.update(partial_check)
                except Exception as error:
                    partial_record['error'] = {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}
                if mathematical_requests:
                    try:
                        results = exchange(executable, protocol, mathematical_requests, work, expected_version['semver'])
                        for key, request in mathematical_requests:
                            operation, target = mathematical_expected[key]
                            issues = ([] if results[key] == target else ['Independent printed structure differs']) if operation == 'parse' else check_evaluation(results[key], target)
                            receipt['mathematicalChecks'].append({'protocol': protocol, 'id': key, 'request': request,
                                'expected': target, 'result': results[key], 'issues': issues, 'passed': not issues})
                    except Exception as error:
                        receipt['imageProtocolFailures'].append({'protocol': protocol, 'stage': 'image-mathematics-exchange',
                            'error': {'type': type(error).__name__, 'message': str(error), 'traceback': traceback.format_exc()}})
            if set(all_outputs) == {'CLI', 'MCP'}:
                receipt['rawOutputComparison'] = {case['id']: {
                    'rawTextEqualBetweenProtocols': all_outputs['CLI'][case['id']]['formula']['rawLaTeX'] == all_outputs['MCP'][case['id']]['formula']['rawLaTeX'],
                    'tokenIDsEqualBetweenProtocols': all_outputs['CLI'][case['id']]['formula']['tokenIDs'] == all_outputs['MCP'][case['id']]['formula']['tokenIDs']
                } for case in cases if all(isinstance(all_outputs[protocol][case['id']], dict) and
                        isinstance(all_outputs[protocol][case['id']].get('formula'), dict) and
                        isinstance(all_outputs[protocol][case['id']]['formula'].get('rawLaTeX'), str) and
                        isinstance(all_outputs[protocol][case['id']]['formula'].get('tokenIDs'), list) for protocol in ('CLI', 'MCP'))}
            # Preserve the six original image checks above. This is a separate
            # actual drawing operation, with only original pen samples and
            # inference budgets in its input. No expected formula enters it.
            drawing_request = {'operation': 'recognize', 'arguments': {
                'drawing': drawing, 'imageMode': 'formula', 'maxSteps': 1024, 'timeoutSeconds': 120}}
            drawing_outputs = {}
            for protocol, executable in [('CLI', cli), ('MCP', mcp)]:
                record = {'protocol': protocol, 'caseID': HANDWRITING_ID, 'request': drawing_request,
                          'passed': False, 'mathematicalEvaluationAttempted': False}
                receipt['drawingRecognitionChecks'].append(record)
                try:
                    output = exchange(executable, protocol, [(HANDWRITING_ID, drawing_request)], work,
                                      expected_version['semver'])[HANDWRITING_ID]
                    record['result'] = output
                    check = validate_recognition(output, {'reference': {'kind': 'single-formula'}},
                        lock, lock_hash, vocabulary, configuration, drawing_input=(drawing, drawing_source))
                    record.update(check)
                    drawing_outputs[protocol] = output
                    # Independent original pen-path meaning: numerator 2,
                    # fraction rule, denominator 3. Construct the expected AST
                    # only after actual recognition; never repair raw LaTeX.
                    target_ast = {'kind': 'binary', 'operation': '/',
                        'left': {'kind': 'number', 'value': {'numerator': '2', 'denominator': '1'}},
                        'right': {'kind': 'number', 'value': {'numerator': '3', 'denominator': '1'}}}
                    raw = output['formula']['rawLaTeX']
                    requests = [(HANDWRITING_ID+'::parse', {'operation': 'parse', 'arguments': {'expression': raw}}),
                                (HANDWRITING_ID+'::evaluate', {'operation': 'evaluate', 'arguments': {'expression': raw}})]
                    record['mathematicalEvaluationAttempted'] = True
                    results = exchange(executable, protocol, requests, work, expected_version['semver'])
                    for key, request in requests:
                        target = target_ast if request['operation'] == 'parse' else {'exact': '2/3'}
                        issues = ([] if results[key] == target else ['Independent handwritten fraction structure differs']) \
                            if request['operation'] == 'parse' else check_evaluation(results[key], target)
                        receipt['drawingMathematicalChecks'].append({'protocol': protocol, 'id': key,
                            'request': request, 'expected': target, 'result': results[key], 'issues': issues,
                            'passed': not issues})
                    require(all(item['passed'] for item in receipt['drawingMathematicalChecks'] if item['protocol'] == protocol),
                            'The original handwritten fraction AST/value differs from actual model output')
                except Exception as error:
                    # Preserve real command output/errors and still attempt the
                    # other public protocol. The combined gate below fails;
                    # there is no fallback transcript or successful downgrade.
                    record['passed'] = False
                    record['error'] = {'type': type(error).__name__, 'message': str(error),
                                       'traceback': traceback.format_exc()}
            if set(drawing_outputs) == {'CLI', 'MCP'}:
                left, right = drawing_outputs['CLI'], drawing_outputs['MCP']
                receipt['drawingOutputComparison'] = {
                    'rawTextEqualBetweenProtocols': left.get('text') == right.get('text'),
                    'tokenIDsEqualBetweenProtocols': left.get('formula', {}).get('tokenIDs') == right.get('formula', {}).get('tokenIDs'),
                    'pngHashesEqualBetweenProtocols': left.get('formulaDrawing', {}).get('pngSHA256') == right.get('formulaDrawing', {}).get('pngSHA256'),
                    'rgbaHashesEqualBetweenProtocols': left.get('formulaDrawing', {}).get('rgbaBytesSHA256') == right.get('formulaDrawing', {}).get('rgbaBytesSHA256')}
            # The unchanged default entry point must now offer usable
            # mathematics too. Keep its two requests, four mathematics checks
            # and two explicit edits separate from the original formula mode.
            stroke_request = {'operation': 'recognize', 'arguments': {'drawing': drawing, 'languages': ['en-US']}}
            for protocol, executable in [('CLI', cli), ('MCP', mcp)]:
                record = {'protocol': protocol, 'caseID': HANDWRITING_ID, 'request': stroke_request,
                          'passed': False, 'mathematicalEvaluationAttempted': False}
                receipt['sharedStrokeRecognitionChecks'].append(record)
                try:
                    output = exchange(executable, protocol, [('shared-stroke', stroke_request)], work,
                                      expected_version['semver'])['shared-stroke']
                    record['result'] = output
                    check = validate_stroke_candidate(output, drawing, drawing_source, lock, lock_hash, vocabulary, configuration)
                    record.update(check)
                    candidate = check['candidate']
                    # Reference mathematics is introduced only after the real
                    # native output, never into the recognition request.
                    target_ast = {'kind': 'binary', 'operation': '/',
                        'left': {'kind': 'number', 'value': {'numerator': '2', 'denominator': '1'}},
                        'right': {'kind': 'number', 'value': {'numerator': '3', 'denominator': '1'}}}
                    requests = [('shared-stroke::parse', {'operation': 'parse', 'arguments': {'expression': candidate['expression']}}),
                                ('shared-stroke::evaluate', {'operation': 'evaluate', 'arguments': {'expression': candidate['expression']}})]
                    record['mathematicalEvaluationAttempted'] = True
                    results = exchange(executable, protocol, requests, work, expected_version['semver'])
                    for key, request in requests:
                        target = target_ast if request['operation'] == 'parse' else {'exact': '2/3'}
                        issues = ([] if results[key] == target else ['Shared handwriting candidate/raw formula structure differs']) \
                            if request['operation'] == 'parse' else check_evaluation(results[key], target)
                        receipt['sharedStrokeMathematicalChecks'].append({'protocol': protocol, 'id': key,
                            'request': request, 'expected': target, 'result': results[key], 'issues': issues,
                            'passed': not issues})
                    require(all(item['passed'] for item in receipt['sharedStrokeMathematicalChecks'] if item['protocol'] == protocol),
                            'The shared stroke candidate differs from the independent handwritten fraction')
                    original = candidate['expression']
                    location = original.rfind('3')
                    require(location >= 0, 'The parsed fraction candidate has no denominator token available for explicit editing')
                    edited = original[:location]+'4'+original[location+1:]
                    request = {'operation': 'evaluate', 'arguments': {'expression': edited}}
                    corrected = exchange(executable, protocol, [('shared-stroke::user-correction', request)], work,
                                         expected_version['semver'])['shared-stroke::user-correction']
                    issues = check_evaluation(corrected, {'exact': '1/2'})
                    receipt['sharedStrokeCorrectionChecks'].append({'protocol': protocol, 'candidateID': candidate['id'],
                        'recognizedExpression': original, 'editedExpression': edited, 'edit': 'Explicit user-style denominator 3 to 4',
                        'request': request, 'expected': {'exact': '1/2'}, 'result': corrected, 'issues': issues,
                        'originalCandidateUnchanged': candidate['expression'] == original,
                        'referenceWasRecognitionInput': False, 'physicalUIAcceptance': 'not-established', 'passed': not issues})
                    require(not issues, 'The explicit user correction did not evaluate as an independent half')
                except Exception as error:
                    record['passed'] = False
                    record['error'] = {'type': type(error).__name__, 'message': str(error),
                                       'traceback': traceback.format_exc()}
            # All independent protocols and drawing modes have now run. An
            # earlier printed-image failure still fails this unchanged gate;
            # it no longer discards later native handwriting diagnostics.
            require(not receipt['imageProtocolFailures'] and len(receipt['recognitionChecks']) == 12 and
                    all(item['passed'] for item in receipt['recognitionChecks']) and
                    len(receipt['incompleteChecks']) == 2 and all(item['passed'] for item in receipt['incompleteChecks']) and
                    len(receipt['mathematicalChecks']) == 20 and all(item['passed'] for item in receipt['mathematicalChecks']),
                    'A required original packaged image recognition/incomplete/mathematical check failed or was omitted')
            require(len(receipt['drawingRecognitionChecks']) == 2 and
                    all(item['passed'] for item in receipt['drawingRecognitionChecks']) and
                    len(receipt['drawingMathematicalChecks']) == 4 and
                    all(item['passed'] for item in receipt['drawingMathematicalChecks']),
                    'A required actual packaged handwriting recognition/structure/value check failed')
            require(len(receipt['sharedStrokeRecognitionChecks']) == 2 and
                    all(item['passed'] for item in receipt['sharedStrokeRecognitionChecks']) and
                    len(receipt['sharedStrokeMathematicalChecks']) == 4 and
                    all(item['passed'] for item in receipt['sharedStrokeMathematicalChecks']) and
                    len(receipt['sharedStrokeCorrectionChecks']) == 2 and
                    all(item['passed'] for item in receipt['sharedStrokeCorrectionChecks']),
                    'A required default shared handwriting recognition/structure/value/correction check failed')
            receipt.update(normalRecognitionCasesPerProtocol=7, originalImageCasesPerProtocol=6,
                           drawingCasesPerProtocol=1, incompleteRequestsPerProtocol=1,
                           mathematicalRequestsPerProtocol=12, imageMathematicalRequestsPerProtocol=10,
                           drawingMathematicalRequestsPerProtocol=2, nonSingleMathematicalRequests=0,
                           sharedStrokeCasesPerProtocol=1, sharedStrokeMathematicalRequestsPerProtocol=2,
                           sharedStrokeCorrectionRequestsPerProtocol=1)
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
