#!/usr/bin/env python3
"""Replay the Build 58 failure without running or claiming new recognition.

Optionally run only the original/corrected mathematical calls through local
helpers, using the actual archived formula transcription as their input.
"""
import argparse
import json
from pathlib import Path
import platform
import subprocess
import tempfile
import zipfile

from diagnose_native_handwriting import (inspect_result, read_replies, trace_events,
    validate_model_evidence, validate_stroke_candidate, verify_correction, wire_input)
from test_formula_context_reference import git_metadata
from test_formula_recognition_bundle import load_handwriting_fixture
from test_native_bundle import require, sha256
from version import ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', type=Path, default=ROOT/'Docs/Evidence/Build58-Native-CI.zip')
    parser.add_argument('--binary-dir', type=Path, help='Also exercise parse/evaluate only, no recognition')
    args = parser.parse_args()
    archive_hash = sha256(args.archive)
    require(archive_hash == 'aca6fe4ff60b9f52b194ed0d9e6d32a445a32edf864492dddf5240cd7b787f39',
            'The archived Build 58 evidence has changed')
    with zipfile.ZipFile(args.archive) as archive:
        original = json.loads(archive.read('artifacts/handwriting-diagnostics/Results.json'))
        bundle = json.loads(archive.read('artifacts/formula-recognition-bundle/Results.json'))
        archived_semver = bundle['actualVersion']['version']
        for directory, filename in [('recognition', 'handwriting-fraction.result.json'),
                                    ('formula-recognition', 'handwriting-fraction.formula-result.json')]:
            actual = (ROOT/'Tests/Fixtures/StrokeFormula'/filename).read_bytes()
            require(actual == archive.read('artifacts/'+directory+'/'+filename),
                    'Portable replay fixture differs from the original native observation')
    drawing, source = load_handwriting_fixture()
    records = {item['name']: item for item in original['commands']}
    summary = {'archiveSHA256': archive_hash, 'archivedSourceCommit': bundle['sourceCommit'],
               'verifierCommit': git_metadata('rev-parse', 'HEAD'),
               'verifierSHA256': sha256(ROOT/'script/diagnose_native_handwriting.py'), 'newRecognitionExecuted': False,
               'scope': 'Archived transcripts and verifier rejection tests only. '
                        'Optional real helper calls verify mathematics, never native recognition or UI.',
               'localSystem': platform.system(), 'rejections': [], 'mathematicalChecks': []}

    def reject(protocol, message, action):
        try:
            action()
        except RuntimeError as error:
            require(message in str(error), 'Unexpected rejection: '+str(error))
            summary['rejections'].append({'protocol': protocol, 'reason': str(error)})
        else:
            raise RuntimeError('Verifier accepted a negative case: '+message)

    for protocol, filename in [('CLI', 'axiom'), ('MCP', 'axiom-mcp')]:
        record = records['stroke-text-'+protocol.lower()]
        require(original['status'] == 'processes-completed' and
                record['recognitionObservation']['fractionCandidateCount'] == 0,
                'Expected the original zero-candidate failure')
        # Replay the unchanged packaged input, including the MCP handshake.
        request = {'operation': 'recognize',
                   'arguments': {'drawing': drawing, 'imageMode': 'text', 'languages': ['en-US']}}
        require(wire_input(protocol, {'diagnostic': request}) == record['stdin'],
                'Recognition input changed or contains a supplied answer')
        result = inspect_result(record, protocol, expected_semver=archived_semver)
        events = trace_events(record['stderr'])

        def validate_text(output):
            return validate_stroke_candidate(output, drawing, source, events, protocol, None)

        reject(protocol, 'Missing handwritten fraction candidate', lambda: validate_text(result))
        reject(protocol, 'original input', lambda: validate_text(dict(result, sourceDrawing={})))
        reject(protocol, 'primary text was replaced', lambda: validate_text(dict(result, text='changed')))

        # Historical explicit formula calls were independent of the text calls.
        # No data from the former is spliced into a PencilKit response.
        control = records['stroke-formula-'+protocol.lower()]
        output = inspect_result(control, protocol, expected_semver=archived_semver)
        require(output['source'] == 'coreml-formula-drawing' and output['sourceDrawing'] == drawing,
                'Expected the separately recorded explicit drawing control')
        formula, raster = output['formula'], output['formulaDrawing']
        stages = trace_events(control['stderr'])

        def validate_model(value, trace):
            validate_model_evidence(output, value, raster, drawing, source, trace)

        validate_model(formula, stages)
        reject(protocol, 'Incomplete', lambda: validate_model(dict(formula, isComplete=False), stages))
        reject(protocol, 'multi-region', lambda: validate_model(dict(formula, requiresRegionSelection=True), stages))
        reject(protocol, 'same PNG', lambda: validate_model(dict(formula, imageSHA256='0'*64), stages))
        reject(protocol, 'Missing actual raster', lambda: validate_model(
            formula, [event for event in stages if event['stage'] != 'drawing.png']))

        reject(protocol, 'inconsistent candidate token counts', lambda: validate_model(
            formula, [event for event in stages if event['stage'] != 'formula.decoder-step']))

        if args.binary_dir:
            binary = args.binary_dir.resolve()/filename
            with tempfile.TemporaryDirectory(prefix='axiom-archived-stroke-math-') as directory:
                command = [binary, '--root', directory] + (['serve'] if protocol == 'CLI' else [])

                def exchange(stage, requests):
                    require(set(requests) == {'parse', 'evaluate'} and
                            all(key == item['operation'] for key, item in requests.items()),
                            'Replay can only parse and evaluate an archived candidate')
                    process = subprocess.run(command, cwd=directory, text=True, capture_output=True,
                                             input=wire_input(protocol, requests), timeout=30)
                    return read_replies({'stdout': process.stdout, 'exitCode': process.returncode}, protocol, requests)

                check = {'protocol': protocol, 'binarySHA256': sha256(binary),
                         'inputSource': 'Build 58 archived explicit formula output'}
                verify_correction(formula['rawLaTeX'], exchange, check)
                summary['mathematicalChecks'].append(check)
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()
