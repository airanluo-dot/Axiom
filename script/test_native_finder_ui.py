#!/usr/bin/env python3
"""Run one independent real Finder UI test using the original UI-saved document.

This runner never writes a workspace or a pasteboard, resets a file association,
or substitutes an Open panel for Finder. A prior original student-case pass,
its actual attachment and same-source helper readback are required.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from native_ui_process import wait_for_command

from test_native_student_ui import check_configuration as check_original_student_configuration
from verify_native_student_document import source_metadata, digest, require
from verify_native_finder_evidence import (
    TEST_IDENTIFIER, TEST_NAME, validate_existing_student_input,
    export_finder_evidence, validate_success, check_native_summary, file_snapshot,
)

ROOT = Path(__file__).resolve().parents[1]
TARGET = 'AxiomFinderUITests'
TARGET_ID = 'D70000000000000000000001'
APP_ID = 'A70000000000000000000001'


def check_configuration():
    """Check references and separation only; not Xcode parsing or compilation."""
    project = (ROOT / 'Axiom.xcodeproj/project.pbxproj').read_text()
    scheme = ET.parse(ROOT / 'Axiom.xcodeproj/xcshareddata/xcschemes/AxiomFinderUITests.xcscheme').getroot()
    objects = re.findall(r'^        ([A-F0-9]{24}) = \{', project, re.MULTILINE)
    require(len(objects) == len(set(objects)) and TARGET_ID in objects,
            'Missing Finder target or duplicate Xcode object IDs')
    require('path = Tests/AxiomFinderUITests;' in project and
            'path = FinderWorkflowUITests.swift;' in project and
            'name = AxiomFinderUITests;' in project and
            'PRODUCT_BUNDLE_IDENTIFIER = "io.github.airanluo-dot.Axiom.FinderUITests";' in project,
            'The independent Finder source/target configuration is missing')
    target = re.search(r'^        ' + TARGET_ID + r' = \{(.*?)^        \};', project, re.MULTILINE | re.DOTALL)
    require(target is not None and 'productType = "com.apple.product-type.bundle.ui-testing";' in target[1] and
            'D60000000000000000000001' in target[1] and 'B60000000000000000000001' not in target[1],
            'Finder must have its own actual UI-test product and source phase')
    references = scheme.findall('./TestAction/Testables/TestableReference')
    require(len(references) == 1 and references[0].get('skipped') == 'NO' and
            references[0].get('parallelizable') == 'NO' and
            references[0].find('BuildableReference').get('BlueprintIdentifier') == TARGET_ID,
            'The Finder scheme must execute only its own serial active test target')
    builds = scheme.findall('./BuildAction/BuildActionEntries/BuildActionEntry')
    require({item.find('BuildableReference').get('BlueprintIdentifier') for item in builds
             if item.get('buildForTesting') == 'YES'} == {TARGET_ID, APP_ID},
            'The Finder test scheme must build its UI bundle and actual app')
    source = (ROOT / 'Tests/AxiomFinderUITests/FinderWorkflowUITests.swift').read_text()
    require(re.findall(r'\bfunc (test[A-Za-z0-9_]+)\(\) throws', source) == [TEST_NAME],
            'The independent Finder target must retain its one original case')
    require('AxiomFinderUITests' not in (ROOT / 'Package.swift').read_text(),
            'A real Finder UI test is not a portable SwiftPM test')
    for forbidden in ('NSAppleScript', 'LSSetDefault', 'setString(', 'setData(', 'writeObjects(',
                      'clearContents(', 'activateFileViewerSelecting(', 'NSWorkspace.shared.open('):
        require(forbidden not in source, 'The UI test must observe real product/system actions: ' + forbidden)
    original = check_original_student_configuration()
    return {'passed': True, 'originalStudentConfiguration': original,
            'checks': ['unique-PBX-objects', 'independent-D-UI-target', 'explicit-app-build',
                       'serial-one-case-scheme', 'unchanged-original-two-case-target',
                       'no-workspace-or-pasteboard-injection'],
            'xcodeProjectParse': 'not-run', 'macOSCompile': 'not-run', 'nativeUI': 'not-run'}


def configure_test_run(original, app, document, student_receipt):
    data = plistlib.loads(original.read_bytes())
    matches = []

    def visit(value):
        if isinstance(value, dict):
            bundle = value.get('TestBundlePath')
            if isinstance(bundle, str) and bundle.endswith('/' + TARGET + '.xctest'):
                matches.append(value)
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(data)
    require(len(matches) == 1 and matches[0].get('IsUITestBundle') is True,
            'Generated xctestrun must identify one genuine Finder UI bundle')
    target = matches[0]
    target['EnvironmentVariables'] = dict(target.get('EnvironmentVariables', {}),
        AXIOM_FINDER_APP_PATH=str(app), AXIOM_FINDER_DOCUMENT_PATH=str(document),
        AXIOM_FINDER_STUDENT_RECEIPT=str(student_receipt))
    target['UITargetAppPath'] = str(app)
    prepared = original.with_name('AxiomFinderUI-Configured.xctestrun')
    require(not prepared.exists(), 'The Finder xctestrun already exists')
    prepared.write_bytes(plistlib.dumps(data, sort_keys=False))
    return prepared


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', type=Path, default=ROOT / 'dist/Axiom.app')
    parser.add_argument('--student-output', type=Path, default=ROOT / 'artifacts/native-student-ui')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/native-finder-ui')
    parser.add_argument('--check-configuration', action='store_true')
    args = parser.parse_args()
    if args.check_configuration:
        print(json.dumps(check_configuration(), ensure_ascii=False, indent=2))
        return 0
    app, student, output = args.app.resolve(), args.student_output.resolve(), args.output.resolve()
    require(output != student and student not in output.parents and not output.exists(),
            'Use a new independent Finder output directory; original evidence is immutable')
    output.mkdir(parents=True)
    (output / 'Logs').mkdir()
    result_path = output / 'NativeFinderUIResults.json'
    receipt = {
        'schemaVersion': 1, 'startedUTC': datetime.now(timezone.utc).isoformat(),
        'scope': 'Independent real Finder selection and double-click of the original UI-saved file.',
        'expectedXCTestIdentifiers': [TEST_IDENTIFIER], 'appPath': str(app),
        'studentOutput': str(student),
        'environment': {'system': platform.system(), 'machine': platform.machine(), 'platform': platform.platform()},
        'commands': [], 'verificationIssues': [], 'uiTestExecution': 'not-run',
        'physicalMacAcceptance': 'pending', 'fullVisualReview': 'pending', 'passed': False,
    }
    initial_source, expected = None, None

    def retain():
        result_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')

    def run(name, argv, *, timeout=120, required=True):
        logfile = output / 'Logs' / (name + '.log')
        command = {'argv': [str(value) for value in argv], 'log': str(logfile.relative_to(output))}
        receipt['commands'].append(command)
        print('Running ' + name, flush=True)
        started = time.monotonic()
        with logfile.open('w') as stream:
            process = subprocess.Popen(command['argv'], cwd=ROOT, stdin=subprocess.DEVNULL,
                                       stdout=stream, stderr=subprocess.STDOUT)
            command['processID'] = process.pid
            code = wait_for_command(process, command, timeout,
                                    xcresult=name in {'build-for-testing', 'test-without-building'})
        if command.get('timedOut'):
            # Even a graceful zero exit after interruption is a timeout.
            receipt['verificationIssues'].append(f'{name} exceeded {timeout} seconds')
        command.update(exitCode=code, elapsedSeconds=time.monotonic() - started)
        receipt['lastCommand'] = name
        retain()
        if required:
            require(code == 0 and not command.get('timedOut'), name + ' failed; retain ' + str(logfile))
        return (124 if command.get('timedOut') else code), logfile.read_text(errors='replace')

    try:
        initial_source = source_metadata(ROOT)
        receipt.update(initial_source)
        receipt['configurationChecks'] = check_configuration()
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'A real authorized Apple Silicon macOS session is required; no substitute UI was run')
        expected = validate_existing_student_input(student, app, initial_source)
        receipt['inputBinding'] = expected
        (output / 'InputBinding.json').write_text(json.dumps(expected, ensure_ascii=False, indent=2) + '\n')
        _, macos = run('macos-version', ['sw_vers', '-productVersion'])
        _, xcode = run('xcode-version', ['xcodebuild', '-version'])
        _, sdk = run('sdk-version', ['xcrun', '--sdk', 'macosx', '--show-sdk-version'])
        match = re.search(r'^Xcode (\d+)', xcode, re.MULTILINE)
        require(int(macos.strip().split('.')[0]) >= 27 and match is not None and int(match[1]) >= 27 and
                int(sdk.strip().split('.')[0]) >= 27, 'macOS 27 and Xcode/SDK 27 are required')
        receipt['environment'].update(macos=macos.strip(), xcode=xcode.strip(), sdk=sdk.strip())
        for key in ('hw.model', 'hw.memsize'):
            _, value = run(key.replace('.', '-'), ['sysctl', '-n', key])
            receipt['environment'][key] = value.strip()
        code, existing = run('existing-app-processes', ['pgrep', '-x', 'Axiom'], required=False)
        require(code == 1 and not existing.strip(),
                'Another Axiom is running or could not be checked; do not terminate unrelated user work')
        require((ROOT / 'Config/Generated.xcconfig').is_file(), 'Package the current app first')
        info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
        configured = json.loads((ROOT / 'Sources/AxiomVersion/Resources/Version.json').read_text())
        require(info.get('CFBundleIdentifier') == 'io.github.airanluo-dot.Axiom' and
                str(info.get('CFBundleVersion')) == str(configured['build']), 'The actual app identity/build differs')
        receipt['appInfo'] = {key: info.get(key) for key in ('CFBundleIdentifier', 'CFBundleVersion',
            'CFBundleShortVersionString', 'AxiomReleaseVersion', 'AxiomReleaseChannel')}
        receipt['binarySHA256'] = expected['binarySHA256']
        run('app-signature-verification', ['codesign', '--verify', '--deep', '--strict', app])
        derived, build_result = output / 'DerivedData', output / 'Build.xcresult'
        run('build-for-testing', ['xcodebuild', '-project', ROOT / 'Axiom.xcodeproj', '-scheme', TARGET,
            '-configuration', 'Debug', '-destination', 'platform=macOS,arch=arm64',
            '-derivedDataPath', derived, '-resultBundlePath', build_result, 'build-for-testing'], timeout=2400)
        generated = sorted((derived / 'Build/Products').glob('*.xctestrun'))
        require(len(generated) == 1, 'Xcode did not generate one unambiguous Finder xctestrun')
        prepared = configure_test_run(generated[0], app, Path(expected['documentPath']), student / 'UIResults.json')
        receipt['generatedTestRun'] = {'path': str(prepared.relative_to(output)), 'sha256': digest(prepared)}
        test_result = output / 'FinderUI.xcresult'
        code, _ = run('test-without-building', ['xcodebuild', 'test-without-building', '-xctestrun', prepared,
            '-destination', 'platform=macOS,arch=arm64', '-parallel-testing-enabled', 'NO',
            '-resultBundlePath', test_result], timeout=900, required=False)
        receipt['uiTestExecution'] = 'passed' if code == 0 else 'failed'
        if code != 0:
            receipt['verificationIssues'].append('Actual Finder XCUITest execution failed')
        require(test_result.is_dir(), 'No genuine Finder xcresult bundle was produced')
        receipt['xcresultPath'] = str(test_result.relative_to(output))
        summary_code, summary = run('xcresult-summary', ['xcrun', 'xcresulttool', 'get', 'test-results',
            'summary', '--path', test_result], required=False)
        if summary_code == 0:
            try:
                receipt['xcresultSummary'] = json.loads(summary)
                receipt['nativeCaseCounts'] = check_native_summary(receipt['xcresultSummary'])
            except (ValueError, KeyError, TypeError, RuntimeError) as error:
                receipt['verificationIssues'].append('Finder native result gate: ' + str(error))
            for failure in receipt.get('xcresultSummary', {}).get('testFailures', []):
                if isinstance(failure, dict):
                    print('Finder XCUITest failure: ' + str(failure.get('failureText', ''))[:1400], flush=True)
        else:
            receipt['verificationIssues'].append('The original Finder xcresult summary could not be read')
        attachment_code, _ = run('xcresult-attachments', ['xcrun', 'xcresulttool', 'export', 'attachments',
            '--path', test_result, '--output-path', output / 'Attachments'], required=False)
        if attachment_code == 0:
            try:
                files, ledger = export_finder_evidence(output)
                receipt['attachmentLedger'] = ledger
                ui = json.loads(files['FinderUIResults.json'])
                print('AXIOM_FINDER_UI_JSON ' + json.dumps(ui, ensure_ascii=False, sort_keys=True), flush=True)
                receipt['bindingChecks'] = validate_success(ui, expected, files)
                receipt['verifiedXCTestIdentifiers'] = [TEST_IDENTIFIER]
            except (OSError, ValueError, KeyError, TypeError, RuntimeError) as error:
                receipt['verificationIssues'].append('Finder original attachment/binding: ' + str(error))
        else:
            receipt['verificationIssues'].append('Finder attachments were not exported; retain the original xcresult')
        require(receipt.get('verifiedXCTestIdentifiers') == [TEST_IDENTIFIER],
                'The exact independent Finder case was not bound to its original attachment')
        receipt['passed'] = receipt['uiTestExecution'] == 'passed' and not receipt['verificationIssues']
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
    finally:
        try:
            if initial_source:
                require(source_metadata(ROOT) == initial_source, 'Source checkout changed during Finder verification')
            if expected:
                require(file_snapshot(expected['documentPath']) == expected['file'],
                        'The original UI-produced document changed during Finder verification')
                for name, previous in expected['inputHashes'].items():
                    require(digest(student / name) == previous, 'Original student evidence was changed: ' + name)
                for name, previous in expected['binarySHA256'].items():
                    path = app / ('Contents/MacOS/Axiom' if name == 'Axiom' else 'Contents/Helpers/' + name)
                    require(digest(path) == previous, 'The actual packaged binary changed: ' + name)
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        receipt['passed'] = receipt['passed'] and not receipt['verificationIssues']
        receipt['finishedUTC'] = datetime.now(timezone.utc).isoformat()
        retain()
    print(json.dumps({'passed': receipt['passed'], 'uiTestExecution': receipt['uiTestExecution'],
                      'output': str(result_path), 'verificationIssues': receipt['verificationIssues']},
                     ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
