#!/usr/bin/env python3
"""Run real macOS XCUITest, retain xcresult/screenshots, then read its saved file.

The application must already be packaged from the checkout being tested.
This script never prepares a formula, creates a workspace, or skips a failing
UI step. It requires an authorized logged-in GUI session on Apple Silicon.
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

from student_attachments import export_evidence
from statistical_attachments import export_evidence as export_statistical_evidence, TEST_IDENTIFIER as STATISTICAL_TEST_IDENTIFIER
from extract_native_student_evidence import TEST_IDENTIFIER as STUDENT_TEST_IDENTIFIER
from verify_native_student_document import digest, require, source_metadata

ROOT = Path(__file__).resolve().parents[1]
TARGET = 'AxiomStudentUITests'
TARGET_ID = 'B70000000000000000000001'
EXPECTED_UI_TESTS = (STUDENT_TEST_IDENTIFIER, STATISTICAL_TEST_IDENTIFIER)


def check_native_summary(summary):
    """Accept exactly both real UI cases, with no skips or expected failures."""
    require(isinstance(summary, dict) and summary.get('result') == 'Passed', 'The native UI result did not pass')
    expected = {'totalTestCount': 2, 'passedTests': 2, 'failedTests': 0,
                'skippedTests': 0, 'expectedFailures': 0}
    require(all(type(summary.get(key)) is int and summary[key] == count for key, count in expected.items()),
            'Expected exactly two completed native UI tests without skips or expected failures')
    require(summary.get('testFailures', []) == [], 'Native UI summary retains test failures')
    return expected


def check_configuration():
    """Structural checks only. This is not an Xcode parser/compiler invocation."""
    project = (ROOT/'Axiom.xcodeproj/project.pbxproj').read_text()
    scheme = ET.parse(ROOT/'Axiom.xcodeproj/xcshareddata/xcschemes/AxiomStudentUITests.xcscheme').getroot()
    objects = re.findall(r'^        ([A-F0-9]{24}) = \{', project, re.MULTILINE)
    require(len(objects) == len(set(objects)), 'Duplicate project object IDs')
    require(TARGET_ID in objects and 'productType = "com.apple.product-type.bundle.ui-testing";' in project,
            'The real UI test bundle target is missing')
    require('path = Tests/AxiomStudentUITests;' in project and
            (ROOT/'Tests/AxiomStudentUITests/StudentWorkflowUITests.swift').is_file(), 'UI source group is missing')
    references = scheme.findall('./TestAction/Testables/TestableReference')
    require(len(references) == 1 and references[0].get('skipped') == 'NO' and references[0].get('parallelizable') == 'NO',
            'The student UI test must be active and serial')
    require(references[0].find('BuildableReference').get('BlueprintIdentifier') == TARGET_ID,
            'Shared test scheme points to another target')
    require('AxiomStudentUITests' not in (ROOT/'Package.swift').read_text(),
            'The Xcode UI test must not masquerade as a portable SwiftPM unit test')
    source = (ROOT/'Tests/AxiomStudentUITests/StudentWorkflowUITests.swift').read_text()
    declared = re.findall(r'\bfunc (test[A-Za-z0-9_]+)\(\) throws', source)
    require(len(declared) == 2 and {'StudentWorkflowUITests/' + name + '()' for name in declared} == set(EXPECTED_UI_TESTS),
            'The configured UI target must declare both independent native cases')
    return {'passed': True, 'checks': ['unique-PBX-object-identifiers', 'UI-product-and-source-group',
            'shared-serial-active-scheme', 'Xcode-only-test-target', 'two-independent-UI-case-declarations'],
            'xcodeProjectParse': 'not-run', 'macOSCompile': 'not-run', 'nativeUI': 'not-run'}


def configure_test_run(original, app, output):
    """Bind the actual generated test run to its packaged app and artifact dir."""
    data = plistlib.loads(original.read_bytes())
    matches = []

    def visit(value):
        if isinstance(value, dict):
            bundle = value.get('TestBundlePath', '')
            if isinstance(bundle, str) and bundle.endswith('/'+TARGET+'.xctest'):
                matches.append(value)
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(data)
    require(len(matches) == 1, 'Generated xctestrun does not contain exactly one student UI bundle')
    target = matches[0]
    require(target.get('IsUITestBundle') is True, 'Generated target is not an actual UI testing bundle')
    target['EnvironmentVariables'] = dict(target.get('EnvironmentVariables', {}),
        AXIOM_UI_APP_PATH=str(app), AXIOM_UI_OUTPUT_PATH=str(output))
    target['UITargetAppPath'] = str(app)
    # Keep __TESTROOT__/__TESTHOST__ semantics by writing beside the original,
    # inside this run's own DerivedData, not into a shared native-math cache.
    prepared = original.with_name('AxiomStudentUI-Configured.xctestrun')
    require(not prepared.exists(), 'A configured test-run artifact already exists')
    prepared.write_bytes(plistlib.dumps(data, sort_keys=False))
    return prepared


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', type=Path, default=ROOT/'dist/Axiom.app')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/native-student-ui')
    parser.add_argument('--check-configuration', action='store_true',
                        help='Only check project/scheme references; never report native execution')
    args = parser.parse_args()
    if args.check_configuration:
        print(json.dumps(check_configuration(), ensure_ascii=False, indent=2))
        return 0
    output, app = args.output.resolve(), args.app.resolve()
    require(not output.exists(), 'Use a new output directory; prior UI evidence is immutable')
    output.mkdir(parents=True)
    (output/'Documents').mkdir()
    (output/'Logs').mkdir()
    result_path = output/'NativeStudentUIResults.json'
    receipt = {'schemaVersion': 1, 'startedUTC': datetime.now(timezone.utc).isoformat(),
               'scope': 'native typed student and statistical workflows; not full 358-requirement acceptance',
               'expectedXCTestIdentifiers': list(EXPECTED_UI_TESTS),
               'appPath': str(app), 'environment': {'system': platform.system(), 'machine': platform.machine(),
                    'platform': platform.platform()}, 'commands': [], 'verificationIssues': [],
               'uiTestExecution': 'not-run', 'physicalMacAcceptance': 'pending',
               'fullVisualReview': 'pending', 'passed': False}
    initial_source, binaries = None, {}

    def run(name, argv, *, timeout=120, required=True):
        logfile = output/'Logs'/(name+'.log')
        command = {'argv': [str(value) for value in argv], 'log': str(logfile.relative_to(output))}
        receipt['commands'].append(command)
        print('Running '+name, flush=True)
        start = time.monotonic()
        with logfile.open('w') as stream:
            process = subprocess.Popen(command['argv'], cwd=ROOT, stdin=subprocess.DEVNULL,
                                       stdout=stream, stderr=subprocess.STDOUT)
            command['processID'] = process.pid
            code = wait_for_command(process, command, timeout,
                                    xcresult=name in {'build-for-testing', 'test-without-building'})
        if command.get('timedOut'):
            # Even a graceful zero exit after interruption is a timeout.
            receipt['verificationIssues'].append(f'{name} exceeded {timeout} seconds')
        command.update(exitCode=code, elapsedSeconds=time.monotonic()-start)
        receipt['lastCommand'] = name
        result_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
        if required:
            require(code == 0 and not command.get('timedOut'), name+' failed; see '+str(logfile))
        return (124 if command.get('timedOut') else code), logfile.read_text(errors='replace')

    try:
        initial_source = source_metadata(ROOT)
        receipt.update(initial_source)
        receipt['configurationChecks'] = check_configuration()
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'Native UI testing requires an authorized Apple Silicon Mac; no substitute execution was performed')
        _, macos = run('macos-version', ['sw_vers', '-productVersion'])
        require(int(macos.strip().split('.')[0]) >= 27, 'macOS 27 or newer is required')
        _, xcode = run('xcode-version', ['xcodebuild', '-version'])
        match = re.search(r'^Xcode (\d+)', xcode, re.MULTILINE)
        require(match is not None and int(match[1]) >= 27, 'Xcode 27 or newer is required')
        _, sdk = run('sdk-version', ['xcrun', '--sdk', 'macosx', '--show-sdk-version'])
        require(int(sdk.strip().split('.')[0]) >= 27, 'macOS SDK 27 or newer is required')
        receipt['environment'].update(macos=macos.strip(), xcode=xcode.strip(), sdk=sdk.strip())
        for key in ('hw.model', 'hw.memsize'):
            _, value = run(key.replace('.', '-'), ['sysctl', '-n', key])
            receipt['environment'][key] = value.strip()
        code, existing = run('existing-app-processes', ['pgrep', '-x', 'Axiom'], required=False)
        require(code == 1 and not existing.strip(),
                'An Axiom process is already running (or could not be checked); do not terminate unrelated user work')
        require((ROOT/'Config/Generated.xcconfig').is_file(),
                'Package the current app first; this UI runner does not generate version configuration')
        info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
        require(info.get('CFBundleIdentifier') == 'io.github.airanluo-dot.Axiom', 'The selected app is not Axiom')
        configured = json.loads((ROOT/'Sources/AxiomVersion/Resources/Version.json').read_text())
        require(str(info.get('CFBundleVersion')) == str(configured['build']), 'Packaged app build differs from source')
        receipt['appInfo'] = {key: info.get(key) for key in ('CFBundleIdentifier', 'CFBundleVersion',
            'CFBundleShortVersionString', 'AxiomReleaseVersion', 'AxiomReleaseChannel')}
        receipt['configuredVersion'] = configured
        files = {'Axiom': app/'Contents/MacOS/Axiom', 'axiom': app/'Contents/Helpers/axiom',
                 'axiom-mcp': app/'Contents/Helpers/axiom-mcp'}
        binaries = {name: digest(path) for name, path in files.items()}
        receipt['binarySHA256'] = binaries
        run('app-signature-verification', ['codesign', '--verify', '--deep', '--strict', app])
        # No model/image fixtures, answers, document JSON, or product launch
        # hooks are supplied. The app bundle is built by the existing packager.
        derived = output/'DerivedData'
        build_result = output/'Build.xcresult'
        run('build-for-testing', ['xcodebuild', '-project', ROOT/'Axiom.xcodeproj', '-scheme', TARGET,
            '-configuration', 'Debug', '-destination', 'platform=macOS,arch=arm64', '-derivedDataPath', derived,
            '-resultBundlePath', build_result, 'build-for-testing'], timeout=2400)
        generated = sorted((derived/'Build/Products').glob('*.xctestrun'))
        require(len(generated) == 1, 'Xcode did not produce one unambiguous student xctestrun')
        prepared = configure_test_run(generated[0], app, output)
        receipt['generatedTestRun'] = {'path': str(prepared.relative_to(output)), 'sha256': digest(prepared)}
        test_result = output/'StudentUI.xcresult'
        code, _ = run('test-without-building', ['xcodebuild', 'test-without-building', '-xctestrun', prepared,
            '-destination', 'platform=macOS,arch=arm64', '-parallel-testing-enabled', 'NO',
            '-resultBundlePath', test_result],
            # Both UI methods run serially in the same xcodebuild invocation.
            timeout=1800 * len(EXPECTED_UI_TESTS), required=False)
        receipt['uiTestExecution'] = 'passed' if code == 0 else 'failed'
        if code != 0:
            receipt['verificationIssues'].append('Actual XCUITest execution failed')
        require(test_result.is_dir(), 'The native test run produced no xcresult bundle')
        receipt['xcresultPath'] = str(test_result.relative_to(output))
        summary_code, summary = run('xcresult-summary', ['xcrun', 'xcresulttool', 'get', 'test-results',
            'summary', '--path', test_result], required=False)
        if summary_code == 0:
            try:
                receipt['xcresultSummary'] = json.loads(summary)
                details = receipt['xcresultSummary']
                receipt['nativeCaseCounts'] = check_native_summary(details)
            except (ValueError, KeyError, TypeError, RuntimeError) as exc:
                receipt['verificationIssues'].append('Native UI result gate: ' + str(exc))
            details = receipt.get('xcresultSummary', {})
            if isinstance(details, dict) and isinstance(details.get('testFailures', []), list):
                for failure in details.get('testFailures', []):
                    if isinstance(failure, dict):
                        print('XCUITest failure:', str(failure.get('failureText', ''))[:1400], flush=True)
        else:
            receipt['verificationIssues'].append('Unable to read the native xcresult summary')
        attachment_code, _ = run('xcresult-attachments', ['xcrun', 'xcresulttool', 'export', 'attachments',
            '--path', test_result, '--output-path', output/'Attachments'], required=False)
        if attachment_code != 0:
            receipt['verificationIssues'].append('Unable to export xcresult attachments; original xcresult remains available')
        else:
            try:
                receipt['attachmentLedger'] = export_evidence(output, expected_app=app)
            except (OSError, ValueError, KeyError, TypeError, AttributeError, RuntimeError) as exc:
                receipt['verificationIssues'].append('Unable to verify the student test attachment: '+str(exc))
            try:
                receipt['statisticalAttachmentLedger'] = export_statistical_evidence(output, expected_app=app)
            except (OSError, ValueError, KeyError, TypeError, AttributeError, RuntimeError) as exc:
                receipt['verificationIssues'].append('Unable to verify the statistical test attachment: '+str(exc))
            if 'attachmentLedger' in receipt and 'statisticalAttachmentLedger' in receipt:
                # Each exporter reads the genuine xcresult manifest and requires
                # exactly one envelope under its distinct actual testIdentifier.
                receipt['verifiedXCTestIdentifiers'] = list(EXPECTED_UI_TESTS)
        ui_path = output/'UIResults.json'
        if ui_path.is_file():
            ui = json.loads(ui_path.read_text())
            receipt['uiReceipt'] = {'path': ui_path.name, 'sha256': digest(ui_path), 'status': ui.get('status')}
            if ui.get('status') != 'passed' or ui.get('nativeUIExecuted') is not True:
                receipt['verificationIssues'].append('The UI test did not complete the full typed/save/reopen workflow')
            if ui.get('pointInteraction', {}).get('status') != 'passed':
                receipt['verificationIssues'].append('The actual point drag, coordinate trace and native undo/redo workflow did not complete')
            point = ui.get('pointInteraction', {})
            autosave = point.get('autosave', {}) if isinstance(point, dict) else {}
            if not isinstance(autosave, dict) or autosave.get('status') != 'passed':
                receipt['verificationIssues'].append('The actual open-document edit and Undo autosave workflow did not complete')
            copy_step = point.get('coordinateCopy', {}) if isinstance(point, dict) else {}
            if not isinstance(copy_step, dict) or copy_step.get('status') != 'passed':
                receipt['verificationIssues'].append('The actual user coordinate selection and Cmd-C workflow did not complete')
        else:
            receipt['verificationIssues'].append('No UI test receipt; an empty/aborted test run is not a pass')
        # Continue the independent read-only diagnostic even after a failed UI
        # assertion, provided the real native document writer produced a file.
        document = output/'Documents/StudentWorkflow.axiom'
        if document.is_file():
            command = [sys.executable, ROOT/'script/verify_native_student_document.py', document,
                '--binary-dir', app/'Contents/Helpers', '--source-root', ROOT,
                '--output', output/'ReadbackResults.json', '--require-autosave', '--require-point-copy']
            if ui_path.is_file():
                command.extend(['--ui-receipt', ui_path])
            readback_code, _ = run('read-only-cli-mcp', command, timeout=900, required=False)
            if readback_code != 0:
                receipt['verificationIssues'].append('CLI/MCP readback of the UI-saved document failed')
            receipt['readbackPath'] = 'ReadbackResults.json'
        else:
            receipt['verificationIssues'].append('No UI-saved document; helpers were not allowed to create one')
        # A failed original case/attachment/readback must not suppress the
        # independent statistical diagnostic. It still contributes to failure.
        statistical_ui = output/'StatisticalUIResults.json'
        if statistical_ui.is_file():
            ui = json.loads(statistical_ui.read_text())
            receipt['statisticalUIReceipt'] = {'path': statistical_ui.name, 'sha256': digest(statistical_ui), 'status': ui.get('status')}
            if ui.get('status') != 'passed' or ui.get('nativeUIExecuted') is not True:
                receipt['verificationIssues'].append('The actual statistical input/Canvas/inspector/save/reopen workflow did not complete')
            if not isinstance(ui.get('configurationWorkflow'), dict) or ui['configurationWorkflow'].get('status') != 'passed':
                receipt['verificationIssues'].append('The real statistical controls, Save As, Undo/Redo and reopen workflow did not complete')
        else:
            receipt['verificationIssues'].append('No independent statistical UI receipt; an absent case is not a pass')
        statistical_document = output/'Documents/StatisticalWorkflow.axiom'
        if statistical_document.is_file():
            command = [sys.executable, ROOT/'script/verify_native_statistical_document.py', statistical_document,
                '--binary-dir', app/'Contents/Helpers', '--source-root', ROOT,
                '--output', output/'StatisticalReadbackResults.json', '--require-settings',
                '--settings-document', output/'Documents/ConfiguredStatisticalWorkflow.axiom',
                '--settings-receipt', output/'StatisticalSettingsUIResults.json']
            if statistical_ui.is_file():
                command.extend(['--ui-receipt', statistical_ui])
            code, _ = run('read-only-statistical-cli-mcp', command, timeout=1200, required=False)
            if code != 0:
                receipt['verificationIssues'].append('CLI/MCP readback of the UI-saved statistical document failed')
            receipt['statisticalReadbackPath'] = 'StatisticalReadbackResults.json'
        else:
            receipt['verificationIssues'].append('No UI-saved statistical document; helpers were not allowed to create one')
        if receipt.get('verifiedXCTestIdentifiers') != list(EXPECTED_UI_TESTS):
            receipt['verificationIssues'].append('Both exact native XCTest identities were not present in the genuine attachments')
        receipt['passed'] = not receipt['verificationIssues'] and receipt['uiTestExecution'] == 'passed'
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
    finally:
        try:
            if initial_source:
                require(source_metadata(ROOT) == initial_source, 'Source checkout changed during native UI verification')
            for name, expected in binaries.items():
                path = app/('Contents/MacOS/Axiom' if name == 'Axiom' else 'Contents/Helpers/'+name)
                require(digest(path) == expected, 'The packaged '+name+' binary changed during testing')
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        receipt['passed'] = receipt['passed'] and not receipt['verificationIssues']
        receipt['finishedUTC'] = datetime.now(timezone.utc).isoformat()
        result_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'passed': receipt['passed'], 'uiTestExecution': receipt['uiTestExecution'],
                      'output': str(result_path), 'verificationIssues': receipt['verificationIssues']}, ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
