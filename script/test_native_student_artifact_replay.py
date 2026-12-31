#!/usr/bin/env python3
"""Replay immutable 820f5017 artifact bytes; does not execute native UI."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import tempfile
import zipfile
from extract_native_student_evidence import (
    DOCUMENT_PATH, TEST_IDENTIFIER, extract_exported_evidence, read_exported_evidence,
)

ROOT = Path(__file__).resolve().parents[1]
ARCHIVE = ROOT / 'Docs/Evidence/NativeUI-820f5017-Original.zip'
ARCHIVE_SHA256 = '03985f82c8d295641ad21bcc402815ee3e0e6b94635ff87bf64febdcfc10bc68'
SOURCE = '820f5017f4d733ffaac30b8b8242f7b7f1a4ab10'
OBSERVED_NAME = 'AxiomStudentUIEvidence_0_2DA54A41-0F16-4084-ABEE-6AF34134E465.json'


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/native-student-artifact-replay')
    args = parser.parse_args()
    require(not args.output.exists(), 'Use a fresh artifact replay output directory')
    raw = ARCHIVE.read_bytes()
    require(len(raw) == 1070418 and hashlib.sha256(raw).hexdigest() == ARCHIVE_SHA256,
            'The original failed CI archive changed')
    with zipfile.ZipFile(ARCHIVE) as archive, tempfile.TemporaryDirectory(prefix='axiom-original-ui-evidence-') as working:
        manifest_bytes = archive.read('native-student-ui/Attachments/manifest.json')
        manifest = json.loads(manifest_bytes)
        matches = [(group, entry) for group in manifest for entry in group.get('attachments', [])
                   if entry.get('suggestedHumanReadableName') == OBSERVED_NAME]
        require(len(matches) == 1 and matches[0][0].get('testIdentifier') == TEST_IDENTIFIER,
                'The reviewed original attachment identity changed')
        entry = matches[0][1]
        filename = entry['exportedFileName']
        require(Path(filename).name == filename, 'Unexpected original attachment path')
        temporary = Path(working)
        attachments = temporary/'Attachments'
        attachments.mkdir()
        (attachments/'manifest.json').write_bytes(manifest_bytes)
        attachment_bytes = archive.read('native-student-ui/Attachments/'+filename)
        (attachments/filename).write_bytes(attachment_bytes)
        original_result_bytes = archive.read('native-student-ui/NativeStudentUIResults.json')
        original_result = json.loads(original_result_bytes)
        summary = original_result['xcresultSummary']
        require(original_result['sourceCommit'] == SOURCE and original_result['passed'] is False
                and summary['totalTestCount'] == 1 and summary['failedTests'] == 1
                and summary['passedTests'] == 0 and summary['skippedTests'] == 0,
                'This replay must retain the original one-test failure')
        files, ui, _ = read_exported_evidence(attachments, expected_app=original_result['appPath'])
        require(ui['status'] == 'failed' and ui['nativeUIExecuted'] is True
                and 'Native editor did not retain the typed Unicode expression' in ui.get('error', ''),
                'The original UI failure must remain a failure')
        require(DOCUMENT_PATH not in files, 'The failed run did not save a document')
        args.output.mkdir(parents=True)
        output_attachments = args.output/'Attachments'
        output_attachments.mkdir()
        (output_attachments/'manifest.json').write_bytes(manifest_bytes)
        (output_attachments/filename).write_bytes(attachment_bytes)
        ledger = extract_exported_evidence(output_attachments, args.output,
                                           expected_app=original_result['appPath'])
        for name, data in files.items():
            require((args.output/name).read_bytes() == data, 'Changed original evidence: '+name)
        require(not (args.output/DOCUMENT_PATH).exists(), 'The reader manufactured a document')
        (args.output/'OriginalNativeStudentUIResults.json').write_bytes(original_result_bytes)
        receipt = {
            'schemaVersion': 1, 'scope': 'Historical artifact byte replay only; no product or native UI execution.',
            'sourceCommit': SOURCE, 'sourceRun': 52922162200, 'sourceArtifact': 18311529429,
            'archiveSHA256': ARCHIVE_SHA256, 'transportReplayPassed': True,
            'nativeUIExecutedByThisReplay': False, 'originalNativeUITestPassed': False,
            'originalUIStatus': ui['status'], 'originalFailure': ui['error'],
            'originalDocumentWasSaved': False, 'observedXcodeAttachmentName': OBSERVED_NAME,
            'preservedFileCount': len(files), 'transport': ledger,
        }
        (args.output/'ReplayResults.json').write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
        print('AXIOM_UI_REPLAY '+json.dumps(receipt, ensure_ascii=False))
        print('AXIOM_ORIGINAL_UI_RECEIPT '+json.dumps(ui, ensure_ascii=False))
        for name in ('failure.png', '99-final-ui-state.png'):
            if name in files:
                print('AXIOM_PNG '+json.dumps({'path':name, 'bytes':len(files[name]),
                    'SHA256':hashlib.sha256(files[name]).hexdigest(),
                    'base64':base64.b64encode(files[name]).decode('ascii')}))


if __name__ == '__main__':
    main()
