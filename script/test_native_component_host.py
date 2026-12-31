#!/usr/bin/env python3
"""Run the existing native point tests inside the real AxiomMac application.

This is an Xcode application-hosted unit-test bundle, separate from SwiftPM
and the student XCUITest. No assertion is skipped or rewritten, no public
launch-comparison flag is enabled, and all original native failures remain
failures. Native execution requires the actual Apple Silicon macOS 27 host.
"""
import argparse
import base64
from contextlib import redirect_stdout
from copy import deepcopy
from datetime import datetime, timezone
import hashlib
import io
import json
import math
import os
from pathlib import Path
import platform
import plistlib
import re
import signal
import subprocess
import sys
import time
from tempfile import TemporaryDirectory
import unittest
import xml.etree.ElementTree as ET

from extract_native_student_evidence import parse_json
from verify_native_student_document import digest, require, source_metadata

ROOT = Path(__file__).resolve().parents[1]
TARGET = 'AxiomNativeComponentTests'
TARGET_ID = 'C70000000000000000000001'
HOST_ID = 'A70000000000000000000001'
APP_IDENTIFIER = 'io.github.airanluo-dot.Axiom'
TEST_SOURCE = 'Tests/AxiomAppTests/NativePointReadoutTests.swift'
TEST_NAMES = (
    'testHostedPointReadoutHasNativeAXLabelValueAndSelectableCoordinates',
    'testHostedPointReadoutCopiesAdvertisedNativeSelectionTypes',
    'testHostedPointReadoutPreservesUpdatedNamesSignedZeroAndFullPrecision',
)
TEST_IDENTIFIERS = frozenset('NativePointReadoutTests/' + name + '()' for name in TEST_NAMES)
FORBIDDEN_LAUNCH_FLAG = 'AXIOM_POINT_PROBE_COMPLETE_APP_LAUNCH'


def emit_command_log(name, channel, path, *, maximum_bytes=65536):
    """Emit a lossless bounded suffix; keep the complete original log on disk."""
    raw = path.read_bytes()
    first = max(0, len(raw) - maximum_bytes)
    included = raw[first:]
    payload = base64.b64encode(included).decode('ascii')
    chunks = (len(payload) + 4095) // 4096
    record = {'schemaVersion': 1, 'command': name, 'channel': channel,
              'file': path.name, 'originalBytes': len(raw),
              'originalSHA256': hashlib.sha256(raw).hexdigest(),
              'byteRange': {'startInclusive': first, 'endExclusive': len(raw)},
              'includedBytes': len(included), 'complete': first == 0,
              'encoding': 'base64', 'chunks': chunks}
    print('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_BEGIN ' + json.dumps(record), flush=True)
    for index in range(chunks):
        value = {'command': name, 'channel': channel, 'index': index,
                 'data': payload[index * 4096:(index + 1) * 4096]}
        print('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_DATA ' + json.dumps(value), flush=True)
    print('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_END ' + json.dumps(record), flush=True)
    # These escaped lines are readable diagnostics. The frames above preserve
    # exact bytes, including invalid UTF-8 and a suffix beginning within a scalar.
    for line in included.decode('utf-8', errors='backslashreplace').splitlines():
        print('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_TEXT ' + json.dumps(
            {'command': name, 'channel': channel, 'text': line}, ensure_ascii=True), flush=True)
    return record


def check_configuration(root=ROOT):
    """Static references only; the native run separately asks Xcode to parse."""
    project = (root / 'Axiom.xcodeproj/project.pbxproj').read_text()
    scheme = ET.parse(root / 'Axiom.xcodeproj/xcshareddata/xcschemes/AxiomNativeComponentTests.xcscheme').getroot()
    identifiers = re.findall(r'^        ([A-F0-9]{24}) = \{', project, re.MULTILINE)
    require(len(identifiers) == len(set(identifiers)), 'Duplicate Xcode project object identifiers')
    require(TARGET_ID in identifiers and 'productType = "com.apple.product-type.bundle.unit-test";' in project,
            'Missing real application unit-test target')
    require('path = Tests/AxiomAppTests;' in project and 'path = NativePointReadoutTests.swift;' in project
            and 'files = (C10000000000000000000001);' in project,
            'The component target must compile the existing point test file')
    require(project.count('TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Axiom.app/Contents/MacOS/Axiom";') == 2
            and project.count('BUNDLE_LOADER = "$(TEST_HOST)";') == 2
            and 'dependencies = (C60000000000000000000005);' in project,
            'Debug/Release test bundle settings are not associated with the actual Axiom app')
    entries = scheme.findall('./BuildAction/BuildActionEntries/BuildActionEntry')
    require(len(entries) == 2 and all(e.get('buildForTesting') == e.get('buildForRunning') == 'YES' for e in entries)
            and [e.find('BuildableReference').get('BlueprintIdentifier') for e in entries] == [HOST_ID, TARGET_ID],
            'The scheme needs both the runnable app and component test buildables')
    launch = scheme.find('./LaunchAction/BuildableProductRunnable/BuildableReference')
    require(launch is not None and launch.get('BlueprintIdentifier') == HOST_ID,
            'The destination must be the application, never the XCTest bundle')
    action = scheme.find('./TestAction')
    references = scheme.findall('./TestAction/Testables/TestableReference')
    require(action is not None and action.get('buildConfiguration') == 'Debug'
            and len(references) == 1 and references[0].get('skipped') == 'NO'
            and references[0].get('parallelizable') == 'NO'
            and references[0].find('BuildableReference').get('BlueprintIdentifier') == TARGET_ID,
            'The real component scheme must select one active serial Debug bundle')
    require(scheme.find('./TestAction/MacroExpansion/BuildableReference').get('BlueprintIdentifier') == HOST_ID,
            'The test scheme does not expand settings against AxiomMac')
    require(not scheme.findall('.//SkippedTests') and not scheme.findall('.//SelectedTests')
            and FORBIDDEN_LAUNCH_FLAG not in ET.tostring(scheme, encoding='unicode'),
            'The hosted scheme changes the assertions or enables the old launch-comparison flag')
    source = (root / TEST_SOURCE).read_text()
    names = re.findall(r'\bfunc (test[A-Za-z0-9_]+)\(\) throws', source)
    require(len(names) == 3 and set(names) == set(TEST_NAMES)
            and '#if canImport(AxiomMac)\n@testable import AxiomMac' in source,
            'The hosted target does not use the current three actual point tests and app module')
    require(TARGET not in (root / 'Package.swift').read_text(),
            'This Xcode app-hosted target must not replace or masquerade as SwiftPM')
    return {'passed': True, 'declaredTests': names, 'hostModule': 'AxiomMac',
            'xcodeParse': 'not-run-by-static-check', 'swiftCompile': 'not-run',
            'nativeExecution': False}


def check_summary(summary):
    require(isinstance(summary, dict) and summary.get('result') == 'Passed', 'Hosted XCTest summary did not pass')
    counts = {'totalTestCount': 3, 'passedTests': 3, 'failedTests': 0, 'skippedTests': 0, 'expectedFailures': 0}
    require(all(type(summary.get(key)) is int and summary[key] == value for key, value in counts.items())
            and summary.get('testFailures', []) == [], 'Expected exactly three real hosted tests without skips or failures')
    return counts


def check_test_tree(tree):
    """Require the actual xcresult test identities, not inferred source names."""
    leaves = []
    def visit(value):
        if isinstance(value, dict):
            if value.get('nodeType') == 'Test Case':
                leaves.append(value)
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(tree)
    require(len(leaves) == 3, 'Actual xcresult does not contain exactly three Test Case nodes')
    identifiers = []
    for value in leaves:
        identity = value.get('nodeIdentifier')
        require(isinstance(identity, str) and identity, 'Actual test node has no identity')
        if identity.startswith(TARGET + '/'):
            identity = identity[len(TARGET) + 1:]
        require(identity in TEST_IDENTIFIERS and value.get('result') == 'Passed',
                'An actual hosted test identity or result differs: ' + identity)
        identifiers.append(identity)
    require(len(set(identifiers)) == 3 and set(identifiers) == TEST_IDENTIFIERS,
            'Actual native test identities were removed, duplicated or substituted')
    return [{'identifier': value, 'result': 'Passed'} for value in sorted(identifiers)]


def resolve_run_path(value, test_root, test_host=None):
    require(isinstance(value, str) and value, 'Generated xctestrun contains an empty path')
    resolved = value.replace('__TESTROOT__', str(test_root))
    if test_host is not None:
        resolved = resolved.replace('__TESTHOST__', str(test_host))
    require('__' not in resolved and '$(' not in resolved, 'Unresolved actual xctestrun path: ' + value)
    return Path(resolved).resolve()


def configured_test_run(data, original, app, probes):
    """Only add a diagnostic directory; preserve Xcode's actual host and tests."""
    copied = deepcopy(data)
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
    visit(copied)
    require(len(matches) == 1, 'Expected exactly one generated native component test bundle')
    target = matches[0]
    require(target.get('IsAppHostedTestBundle') is True and target.get('IsUITestBundle') is not True,
            'Generated test is not application-hosted XCTest')
    host = resolve_run_path(target.get('TestHostPath'), original.parent)
    executable = app / 'Contents/MacOS/Axiom'
    require(host in (app.resolve(), executable.resolve()), 'Xcode chose a different test host')
    bundle = resolve_run_path(target.get('TestBundlePath'), original.parent, host)
    require(bundle.name == TARGET + '.xctest' and bundle.is_relative_to(original.parent.resolve()),
            'The actual test bundle is outside this isolated build')
    require(not target.get('SkipTestIdentifiers'), 'Generated test run skips a component assertion')
    require(not target.get('OnlyTestIdentifiers'), 'Generated test run filters the original three methods')
    for key in ('EnvironmentVariables', 'TestingEnvironmentVariables'):
        values = target.get(key, {})
        require(isinstance(values, dict) and FORBIDDEN_LAUNCH_FLAG not in values,
                'The old manual launch-comparison flag reached the real app host')
    target['EnvironmentVariables'] = dict(target.get('EnvironmentVariables', {}),
                                          AXIOM_POINT_PROBE_LOG_DIRECTORY=str(probes))
    return copied, {'testHostPath': str(host), 'appPath': str(app.resolve()), 'testBundlePath': str(bundle),
                    'isAppHostedTestBundle': True, 'isUITestBundle': False,
                    'completeAppLaunchComparisonFlagPresent': False}


def check_build_settings(items, derived):
    require(isinstance(items, list), 'Xcode did not return structured build settings')
    app_items = [v for v in items if isinstance(v, dict) and v.get('target') == 'AxiomMac']
    test_items = [v for v in items if isinstance(v, dict) and v.get('target') == TARGET]
    require(len(app_items) == len(test_items) == 1,
            'Actual build settings omit or duplicate the app/test target; observed: '
            + repr([value.get('target') for value in items if isinstance(value, dict)]))
    host, test = app_items[0]['buildSettings'], test_items[0]['buildSettings']
    app = (Path(host['TARGET_BUILD_DIR']) / host['FULL_PRODUCT_NAME']).resolve()
    executable = (Path(host['TARGET_BUILD_DIR']) / host['EXECUTABLE_PATH']).resolve()
    require(app.name == 'Axiom.app' and app.is_relative_to(derived.resolve())
            and executable == app / 'Contents/MacOS/Axiom'
            and host.get('PRODUCT_MODULE_NAME') == 'AxiomMac'
            and host.get('PRODUCT_BUNDLE_IDENTIFIER') == APP_IDENTIFIER,
            'Xcode did not build the identified AxiomMac app inside this run')
    require(Path(test.get('TEST_HOST', '')).resolve() == executable
            and Path(test.get('BUNDLE_LOADER', '')).resolve() == executable
            and host.get('ENABLE_TESTABILITY') == 'YES',
            'Actual TEST_HOST/BUNDLE_LOADER/testable module settings do not match Axiom')
    return app


def check_probe_records(records, app):
    require(isinstance(records, list) and 1 <= len(records) <= 256, 'Missing or excessive actual point observations')
    kinds = {'AXIOM_NATIVE_POINT_HOST', 'AXIOM_NATIVE_POINT_READOUT_AX', 'AXIOM_NATIVE_POINT_SELECTION'}
    for value in records:
        require(isinstance(value, dict) and value.get('recordKind') in kinds
                and type(value.get('processID')) is int and value['processID'] > 0,
                'Malformed actual component observation')
        require(value.get('bundleIdentifier') == APP_IDENTIFIER and value.get('processName') == 'Axiom'
                and Path(value.get('bundlePath', '')).resolve() == app.resolve()
                and Path(value.get('executablePath', '')).resolve() == (app / 'Contents/MacOS/Axiom').resolve(),
                'A component observation was produced outside the actual Axiom app host')
    runtime = [v for v in records if v['recordKind'] == 'AXIOM_NATIVE_POINT_HOST']
    require(sum(v.get('stage') == 'window-created' for v in runtime) == 3,
            'All three actual component windows must have been created')
    require(all(v.get('completedLaunchRequested') is False and v.get('applicationRunning') is True for v in runtime),
            'The tests did not run under the normal real application lifecycle')
    traversal = [v for v in records if v['recordKind'] == 'AXIOM_NATIVE_POINT_READOUT_AX']
    expected_stages = {'initial-' + str(i) for i in range(16)} | {'updated-' + str(i) for i in range(16)}
    require(len(traversal) == 32 and {v.get('stage') for v in traversal} == expected_stages,
            'A real AX traversal was omitted or duplicated')
    precision = '1.' + '12345678901234567890' * 6
    updated = {
        '[2][1]  (' + precision + ', -0)': '平面点[2][1]，x 等于 ' + precision + '，y 等于 -0',
        '[3]  (-4.5, 0.0000000000000000000000001)': '平面点[3]，x 等于 -4.5，y 等于 0.0000000000000000000000001',
    }
    for value in traversal:
        expected = {'(1, 2)': '平面点，x 等于 1，y 等于 2'} if value['stage'].startswith('initial-') else updated
        readouts = value.get('readouts')
        require(type(value.get('visited')) is int and 1 < value['visited'] <= 4096
                and isinstance(readouts, list) and len(readouts) == len(expected),
                'The real hosted AX tree did not retain all coordinate readouts')
        require(all(isinstance(v, dict) and v.get('identifier') == 'workspace.analysis.point' for v in readouts)
                and {v.get('value'): v.get('label') for v in readouts} == expected,
                'Actual hosted AX labels, signed zero or full precision differ')
    selection = [v for v in records if v['recordKind'] == 'AXIOM_NATIVE_POINT_SELECTION']
    require(len(selection) == 1 and selection[0].get('stage') == 'advertised-native-selection'
            and selection[0].get('writeSucceeded') is True and selection[0].get('standardString') == '(1, 2)'
            and selection[0].get('stringObjects') == ['(1, 2)']
            and isinstance(selection[0].get('advertisedTypes'), list) and selection[0]['advertisedTypes'],
            'The actual AppKit selection did not copy the coordinates using its advertised types')
    return {'actualAXTraversals': len(traversal), 'actualProbeWindows': 3,
            'processIDs': sorted({v['processID'] for v in records}), 'records': len(records),
            'ordinaryApplicationLifecycle': True, 'advertisedSelectionCopyPassed': True}


def read_probes(directory, app):
    files = sorted(directory.glob('*.json'))
    require(files and len(files) <= 256, 'No bounded actual probe files were retained')
    records, ledger = [], []
    for path in files:
        require(path.is_file() and not path.is_symlink() and 0 < path.stat().st_size <= 1_048_576,
                'Missing, aliased or oversized actual probe file')
        value = parse_json(path.read_bytes())
        require(isinstance(value, dict) and type(value.get('processID')) is int
                and re.fullmatch(str(value['processID']) + r'-[0-9A-Fa-f-]{36}\.json', path.name),
                'The probe filename lost its actual process identity')
        records.append(value)
        ledger.append({'path': path.name, 'bytes': path.stat().st_size, 'sha256': digest(path), 'observed': value})
    return records, ledger


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/native-component-host')
    parser.add_argument('--check-configuration', action='store_true')
    parser.add_argument('--self-test', action='store_true', help='Synthetic gates only; no App/Swift/Xcode execution')
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.check_configuration:
        print(json.dumps(check_configuration(), ensure_ascii=False, indent=2))
        return 0
    output = args.output.resolve()
    require(not output.exists(), 'Refusing to replace prior hosted component evidence')
    output.mkdir(parents=True)
    (output / 'Logs').mkdir()
    probes = output / 'Probes'
    probes.mkdir()
    result_path = output / 'Results.json'
    receipt = {'schemaVersion': 1, 'startedUTC': datetime.now(timezone.utc).isoformat(),
               'scope': 'Three existing point component tests in the real AxiomMac host; final acceptance remains pending',
               'expectedTests': sorted(TEST_IDENTIFIERS), 'commands': [], 'verificationIssues': [],
               'environment': {'system': platform.system(), 'machine': platform.machine(), 'platform': platform.platform()},
               'nativeExecution': 'not-run', 'physicalMacAcceptance': 'pending', 'passed': False}
    initial_source, originals, app = None, {}, None

    def retain():
        result_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')

    def run(name, argv, *, timeout=120, required=True):
        stdout, stderr = output / 'Logs' / (name + '.stdout.log'), output / 'Logs' / (name + '.stderr.log')
        command = {'name': name, 'argv': list(map(str, argv)), 'stdout': str(stdout.relative_to(output)),
                   'stderr': str(stderr.relative_to(output))}
        receipt['commands'].append(command)
        print('AXIOM_NATIVE_COMPONENT_STAGE ' + name, flush=True)
        started = time.monotonic()
        with stdout.open('wb') as out, stderr.open('wb') as err:
            process = subprocess.Popen(command['argv'], cwd=ROOT, stdin=subprocess.DEVNULL,
                                       stdout=out, stderr=err, start_new_session=True)
            command['processID'] = process.pid
            try:
                code = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                command['timedOut'] = True
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    code = process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    code = process.wait()
        command.update(exitCode=code, elapsedSeconds=time.monotonic() - started,
                       stdoutSHA256=digest(stdout), stderrSHA256=digest(stderr))
        retain()
        if code != 0:
            command['nonzeroLogs'] = {
                'stdout': emit_command_log(name, 'stdout', stdout),
                'stderr': emit_command_log(name, 'stderr', stderr),
            }
            retain()
        if required:
            require(code == 0, name + ' failed; original stdout and stderr are retained')
        return code, stdout.read_text(errors='replace')

    try:
        initial_source = source_metadata(ROOT)
        require(initial_source.get('sourceCommit') and (not os.environ.get('GITHUB_SHA')
                or initial_source['sourceCommit'] == os.environ['GITHUB_SHA']), 'Source does not match the requested commit')
        receipt.update(initial_source)
        receipt['configuration'] = check_configuration()
        receipt['testSourceSHA256'] = digest(ROOT / TEST_SOURCE)
        receipt['productReadoutSHA256'] = digest(ROOT / 'Sources/AxiomApp/Views/NativePlotTraceAccessibility.swift')
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'Actual Apple Silicon macOS is required; no substitute execution was performed')
        require(FORBIDDEN_LAUNCH_FLAG not in os.environ,
                'The old manual launch-comparison flag must not be present')
        _, macos = run('macos', ['sw_vers', '-productVersion'])
        _, xcode = run('xcode', ['xcodebuild', '-version'])
        _, sdk = run('sdk', ['xcrun', '--sdk', 'macosx', '--show-sdk-version'])
        match = re.search(r'^Xcode (\d+)', xcode, re.MULTILINE)
        require(int(macos.strip().split('.')[0]) >= 27 and match is not None and int(match[1]) >= 27
                and int(sdk.strip().split('.')[0]) >= 27, 'macOS, Xcode and SDK 27 or newer are required')
        receipt['environment'].update(macos=macos.strip(), xcode=xcode.strip(), sdk=sdk.strip())
        code, existing = run('existing-app', ['pgrep', '-x', 'Axiom'], required=False)
        require(code == 1 and not existing.strip(), 'An unrelated Axiom process is running or could not be checked')
        require((ROOT / 'Config/Generated.xcconfig').is_file(), 'Generate the existing version configuration first')
        run('native-dependency-check', [sys.executable, ROOT / 'script/build_native_math.py', '--check'])
        run('swiftmath-check', [sys.executable, ROOT / 'script/verify_swiftmath.py'])
        native_receipt = ROOT / '.native-math/BuildReceipt.json'
        require(native_receipt.is_file(), 'Missing actual linked dependency receipt')
        originals[str(native_receipt.resolve())] = digest(native_receipt)
        (output / 'NativeMathBuildReceipt.json').write_bytes(native_receipt.read_bytes())
        run('project-plist', ['plutil', '-lint', ROOT / 'Axiom.xcodeproj/project.pbxproj'])
        derived = output / 'DerivedData'
        common = ['xcodebuild', '-project', ROOT / 'Axiom.xcodeproj', '-scheme', TARGET,
                  '-configuration', 'Debug', '-destination', 'platform=macOS,arch=arm64',
                  '-derivedDataPath', derived, 'CODE_SIGNING_ALLOWED=YES', 'CODE_SIGN_IDENTITY=-', 'CODE_SIGN_STYLE=Manual']
        run('build-for-testing', common + ['-resultBundlePath', output / 'Build.xcresult', 'build-for-testing'], timeout=1800)
        # Capture the actual Xcode product identity immediately. A failure
        # to query additional build settings must stay visible without
        # preventing diagnostic execution of independently verified products.
        generated = sorted((derived / 'Build/Products').glob('*.xctestrun'))
        require(len(generated) == 1, 'Xcode did not generate one unambiguous component xctestrun')
        (output / 'Generated.xctestrun').write_bytes(generated[0].read_bytes())
        receipt['generatedTestRunOriginalSHA256'] = digest(generated[0])
        retain()
        app = (generated[0].parent / 'Debug/Axiom.app').resolve(strict=True)
        require(app.is_relative_to(derived.resolve()), 'Generated host escaped its isolated build')
        try:
            _, settings_text = run('actual-build-settings',
                                   common + ['build-for-testing', '-quiet', '-showBuildSettings', '-json'])
            settings = parse_json(settings_text)
            (output / 'BuildSettings.json').write_text(json.dumps(settings, indent=2) + '\n')
            require(check_build_settings(settings, derived) == app, 'Built host and generated run disagree')
            receipt['actualBuildSettingsVerified'] = True
        except Exception as error:
            receipt['actualBuildSettingsVerified'] = False
            receipt['verificationIssues'].append('Application and test build settings: ' + str(error))
            command = receipt['commands'][-1]
            if command.get('exitCode') == 0:
                command['verificationFailureLogs'] = {
                    channel: emit_command_log(command['name'], channel, output / command[channel])
                    for channel in ('stdout', 'stderr') if (output / command[channel]).is_file()
                }
        info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
        configured = parse_json((ROOT / 'Sources/AxiomVersion/Resources/Version.json').read_bytes())
        require(info.get('CFBundleIdentifier') == APP_IDENTIFIER and info.get('CFBundleExecutable') == 'Axiom'
                and str(info.get('CFBundleVersion')) == str(configured['build']),
                'Actual app identity or build differs from the source')
        receipt.update(appPath=str(app), configuredVersion=configured,
                       appInfo={key: info.get(key) for key in ('CFBundleIdentifier', 'CFBundleExecutable',
                                                             'CFBundleVersion', 'CFBundleShortVersionString')},
                       signingScope='local ad-hoc Debug test host only; no distribution signature or notarization')
        data = plistlib.loads(generated[0].read_bytes())
        prepared_data, identity = configured_test_run(data, generated[0], app, probes)
        prepared = generated[0].with_name('AxiomNativeComponent-Configured.xctestrun')
        require(not prepared.exists(), 'Configured xctestrun already exists')
        prepared.write_bytes(plistlib.dumps(prepared_data, sort_keys=False))
        (output / 'Configured.xctestrun').write_bytes(prepared.read_bytes())
        receipt['generatedTestRun'] = dict(identity, originalSHA256=digest(generated[0]), configuredSHA256=digest(prepared),
                                           executedPath=str(prepared))
        bundle = Path(identity['testBundlePath'])
        bundle_info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
        require(bundle_info.get('CFBundleIdentifier') == APP_IDENTIFIER + '.NativeComponentTests'
                and bundle_info.get('CFBundleExecutable') == TARGET, 'Actual unit-test bundle identity differs')
        for name, path in (('Axiom', app / 'Contents/MacOS/Axiom'), ('componentTests', bundle / 'Contents/MacOS' / TARGET)):
            require(path.is_file(), 'Missing actual native binary ' + name)
            originals[str(path)] = digest(path)
            _, architecture = run(name + '-architecture', ['lipo', '-archs', path])
            require(architecture.strip() == 'arm64', 'The actual ' + name + ' binary is not exclusively ARM64')
            run(name + '-linked-libraries', ['otool', '-L', path])
        receipt['binarySHA256'] = {path: value for path, value in originals.items() if path != str(native_receipt.resolve())}
        run('host-signature', ['codesign', '--verify', '--deep', '--strict', app])
        run('test-bundle-signature', ['codesign', '--verify', '--deep', '--strict', bundle])
        test_result = output / 'Tests.xcresult'
        code, _ = run('test-without-building', ['xcodebuild', 'test-without-building', '-xctestrun', prepared,
                      '-destination', 'platform=macOS,arch=arm64', '-parallel-testing-enabled', 'NO',
                      '-resultBundlePath', test_result], timeout=600, required=False)
        receipt['nativeExecution'] = 'passed' if code == 0 else 'failed'
        if code != 0:
            receipt['verificationIssues'].append('Actual app-hosted XCTest execution failed')
        if test_result.is_dir():
            for label, subcommand, checker in (('summary', 'summary', check_summary),
                                              ('tests', 'tests', check_test_tree)):
                result_code, text = run('xcresult-' + label, ['xcrun', 'xcresulttool', 'get', 'test-results',
                                        subcommand, '--path', test_result], required=False)
                try:
                    require(result_code == 0, 'The real xcresult ' + label + ' could not be read')
                    value = parse_json(text)
                    (output / ('Test' + label.title() + '.json')).write_text(json.dumps(value, indent=2) + '\n')
                    receipt['actual' + label.title()] = checker(value)
                except Exception as error:
                    receipt['verificationIssues'].append('Actual xcresult ' + label + ': ' + str(error))
            run('xcresult-attachments', ['xcrun', 'xcresulttool', 'export', 'attachments', '--path', test_result,
                                        '--output-path', output / 'Attachments'], required=False)
        else:
            receipt['verificationIssues'].append('No actual hosted XCTest result bundle was produced')
        try:
            records, ledger = read_probes(probes, app)
            (output / 'ProbeObservations.json').write_text(json.dumps(ledger, ensure_ascii=False, indent=2) + '\n')
            receipt['probeChecks'] = check_probe_records(records, app)
        except Exception as error:
            receipt['verificationIssues'].append('Actual app-hosted observations: ' + str(error))
            # Raw per-process files are preserved even when their assertions fail.
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
        # A command may exit zero but return a configuration that fails a later
        # strict check. Keep that command's original output readable as well.
        if receipt['commands']:
            command = receipt['commands'][-1]
            if 'nonzeroLogs' not in command:
                command['verificationFailureLogs'] = {
                    channel: emit_command_log(command['name'], channel, output / command[channel])
                    for channel in ('stdout', 'stderr') if (output / command[channel]).is_file()
                }
    finally:
        try:
            if initial_source is not None:
                require(source_metadata(ROOT) == initial_source, 'Source changed during hosted native validation')
            require(all(Path(path).is_file() and digest(path) == value for path, value in originals.items()),
                    'A linked dependency receipt or actual binary changed during the test')
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        receipt['passed'] = (not receipt['verificationIssues'] and receipt.get('actualBuildSettingsVerified') is True
                             and receipt['nativeExecution'] == 'passed'
                             and 'actualSummary' in receipt and 'actualTests' in receipt and 'probeChecks' in receipt)
        retain()
    print('AXIOM_NATIVE_COMPONENT_HOST_RESULTS ' + json.dumps(receipt, ensure_ascii=False), flush=True)
    return 0 if receipt['passed'] else 1


class GateControls(unittest.TestCase):
    def test_actual_settings_require_both_unique_targets_and_the_same_host_binary(self):
        with TemporaryDirectory() as directory:
            derived = Path(directory).resolve()
            products = derived / 'Build/Products/Debug'
            executable = products / 'Axiom.app/Contents/MacOS/Axiom'
            host = {'target': 'AxiomMac', 'buildSettings': {
                'TARGET_BUILD_DIR': str(products), 'FULL_PRODUCT_NAME': 'Axiom.app',
                'EXECUTABLE_PATH': 'Axiom.app/Contents/MacOS/Axiom',
                'PRODUCT_MODULE_NAME': 'AxiomMac', 'PRODUCT_BUNDLE_IDENTIFIER': APP_IDENTIFIER,
                'ENABLE_TESTABILITY': 'YES'}}
            test = {'target': TARGET, 'buildSettings': {
                'TEST_HOST': str(executable), 'BUNDLE_LOADER': str(executable)}}
            self.assertEqual(check_build_settings([host, test], derived), products / 'Axiom.app')
            wrong_host = deepcopy(host)
            wrong_host['buildSettings']['PRODUCT_MODULE_NAME'] = 'UnrelatedModule'
            wrong_loader = deepcopy(test)
            wrong_loader['buildSettings']['BUNDLE_LOADER'] = str(products / 'other')
            for values in ([test], [host], [host, test, test], [host, host, test],
                           [wrong_host, test], [host, wrong_loader]):
                with self.subTest(targets=[item['target'] for item in values]), self.assertRaises(RuntimeError):
                    check_build_settings(values, derived)


    def test_build_settings_require_both_targets_and_consistent_executables(self):
        with TemporaryDirectory() as folder:
            derived = Path(folder).resolve()
            products = derived / 'Build/Products/Debug'
            host = products / 'Axiom.app'
            executable = str(host / 'Contents/MacOS/Axiom')
            app = {'target': 'AxiomMac', 'buildSettings': {
                'TARGET_BUILD_DIR': str(products), 'FULL_PRODUCT_NAME': 'Axiom.app',
                'EXECUTABLE_PATH': 'Axiom.app/Contents/MacOS/Axiom', 'PRODUCT_MODULE_NAME': 'AxiomMac',
                'PRODUCT_BUNDLE_IDENTIFIER': APP_IDENTIFIER, 'ENABLE_TESTABILITY': 'YES'}}
            tests = {'target': TARGET, 'buildSettings': {'TEST_HOST': executable, 'BUNDLE_LOADER': executable}}
            self.assertEqual(check_build_settings([tests, app], derived), host)
            for invalid in ([app], [tests], [app, tests, tests], [app, app, tests]):
                with self.assertRaises(RuntimeError):
                    check_build_settings(invalid, derived)
            for key, value in [('PRODUCT_MODULE_NAME', 'UnrelatedModule'), ('ENABLE_TESTABILITY', 'NO'),
                               ('PRODUCT_BUNDLE_IDENTIFIER', 'org.example.other')]:
                altered = deepcopy(app)
                altered['buildSettings'][key] = value
                with self.assertRaises(RuntimeError):
                    check_build_settings([altered, tests], derived)
            for key in ('BUNDLE_LOADER', 'TEST_HOST'):
                altered = deepcopy(tests)
                altered['buildSettings'][key] = str(products / 'Other.app/Contents/MacOS/Other')
                with self.assertRaises(RuntimeError):
                    check_build_settings([app, altered], derived)

    def test_nonzero_logs_keep_complete_files_and_losslessly_bind_emitted_ranges(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'original.stderr.log'
            for raw in (b'', b'original error\n\xff\x00\n', bytes(range(256)) * 400):
                with self.subTest(bytes=len(raw)):
                    path.write_bytes(raw)
                    output = io.StringIO()
                    with redirect_stdout(output):
                        record = emit_command_log('failed-original', 'stderr', path)
                    self.assertEqual(path.read_bytes(), raw)
                    self.assertEqual(record['originalBytes'], len(raw))
                    self.assertEqual(record['originalSHA256'], hashlib.sha256(raw).hexdigest())
                    lines = output.getvalue().splitlines()
                    starts = [json.loads(line.split(' ', 1)[1]) for line in lines
                              if line.startswith('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_BEGIN ')]
                    ends = [json.loads(line.split(' ', 1)[1]) for line in lines
                            if line.startswith('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_END ')]
                    frames = [json.loads(line.split(' ', 1)[1]) for line in lines
                              if line.startswith('AXIOM_NATIVE_COMPONENT_COMMAND_LOG_DATA ')]
                    self.assertEqual(starts, [record])
                    self.assertEqual(ends, [record])
                    self.assertEqual(len(frames), record['chunks'])
                    self.assertEqual([item['index'] for item in frames], list(range(len(frames))))
                    self.assertTrue(all(item['command'] == 'failed-original' and item['channel'] == 'stderr'
                                        for item in frames))
                    actual = base64.b64decode(''.join(item['data'] for item in frames), validate=True)
                    first = max(0, len(raw) - 65536)
                    self.assertEqual(record['byteRange'], {'startInclusive': first, 'endExclusive': len(raw)})
                    self.assertEqual(record['includedBytes'], len(actual))
                    self.assertEqual(record['complete'], first == 0)
                    self.assertEqual(actual, raw[first:])

    def test_configuration_remains_static_and_uses_original_three_methods(self):
        result = check_configuration()
        self.assertTrue(result['passed'])
        self.assertFalse(result['nativeExecution'])

    def test_actual_case_count_gate_rejects_empty_skipped_extra_failed_or_incomplete(self):
        good = {'result': 'Passed', 'totalTestCount': 3, 'passedTests': 3, 'failedTests': 0,
                'skippedTests': 0, 'expectedFailures': 0}
        check_summary(good)
        for key, values in {'result': ['Failed', None], 'totalTestCount': [0, 2, 4, True, 3.0],
                            'passedTests': [0, 2, 4], 'failedTests': [1], 'skippedTests': [1],
                            'expectedFailures': [1], 'testFailures': [[{'failureText': 'original failure'}], None]}.items():
            for value in values:
                with self.subTest(key=key, value=value), self.assertRaises(RuntimeError):
                    check_summary(dict(good, **{key: value}))
        for key in good:
            broken = dict(good); broken.pop(key)
            with self.subTest(missing=key), self.assertRaises(RuntimeError):
                check_summary(broken)

    def test_actual_test_identities_are_required(self):
        nodes = [{'nodeType': 'Test Case', 'nodeIdentifier': name, 'result': 'Passed'} for name in sorted(TEST_IDENTIFIERS)]
        tree = {'testNodes': [{'nodeType': 'Test Suite', 'children': nodes}]}
        self.assertEqual(len(check_test_tree(tree)), 3)
        for replacement in (nodes[:2], nodes + [nodes[0]], [nodes[0]] * 3,
                            [dict(nodes[0], result='Skipped')] + nodes[1:],
                            [dict(nodes[0], nodeIdentifier='OtherTests/testUnrelated()')] + nodes[1:],
                            [dict(nodes[0], nodeIdentifier=None)] + nodes[1:]):
            with self.assertRaises(RuntimeError):
                check_test_tree({'testNodes': replacement})

    def test_generated_host_is_preserved_and_only_probe_directory_is_added(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            app = root / 'Debug/Axiom.app'
            original = root / 'Axiom.xctestrun'
            target = {'IsAppHostedTestBundle': True, 'IsUITestBundle': False,
                      'TestBundlePath': '__TESTROOT__/Debug/' + TARGET + '.xctest',
                      'TestHostPath': '__TESTROOT__/Debug/Axiom.app',
                      'EnvironmentVariables': {'existing': 'value'}}
            data = {'TestConfigurations': [{'TestTargets': [target]}]}
            copy, record = configured_test_run(data, original, app, root / 'Probes')
            self.assertEqual(target['EnvironmentVariables'], {'existing': 'value'})
            actual = copy['TestConfigurations'][0]['TestTargets'][0]
            self.assertEqual(actual['TestHostPath'], target['TestHostPath'])
            self.assertEqual(actual['TestBundlePath'], target['TestBundlePath'])
            self.assertEqual(actual['EnvironmentVariables'], {'existing': 'value',
                             'AXIOM_POINT_PROBE_LOG_DIRECTORY': str(root / 'Probes')})
            self.assertTrue(record['isAppHostedTestBundle'])
            for key, value in (('IsAppHostedTestBundle', False), ('IsUITestBundle', True),
                               ('TestHostPath', '/other/Axiom.app'), ('SkipTestIdentifiers', [TEST_NAMES[0]]),
                               ('OnlyTestIdentifiers', [TEST_NAMES[0]]),
                               ('EnvironmentVariables', {FORBIDDEN_LAUNCH_FLAG: '1'})):
                bad = deepcopy(data); bad['TestConfigurations'][0]['TestTargets'][0][key] = value
                with self.subTest(key=key), self.assertRaises(RuntimeError):
                    configured_test_run(bad, original, app, root / 'Probes')

    def test_runtime_identity_and_all_actual_ax_traversals_are_required(self):
        app = Path('/synthetic-only/Debug/Axiom.app')
        common = {'processID': 123, 'processName': 'Axiom', 'bundleIdentifier': APP_IDENTIFIER,
                  'bundlePath': str(app), 'executablePath': str(app / 'Contents/MacOS/Axiom')}
        records = [dict(common, recordKind='AXIOM_NATIVE_POINT_HOST', stage='window-created',
                        applicationRunning=True, completedLaunchRequested=False) for _ in range(3)]
        precision = '1.' + '12345678901234567890' * 6
        values = {
            'initial': [{ 'identifier': 'workspace.analysis.point', 'value': '(1, 2)', 'label': '平面点，x 等于 1，y 等于 2'}],
            'updated': [
                {'identifier': 'workspace.analysis.point', 'value': '[2][1]  (' + precision + ', -0)',
                 'label': '平面点[2][1]，x 等于 ' + precision + '，y 等于 -0'},
                {'identifier': 'workspace.analysis.point', 'value': '[3]  (-4.5, 0.0000000000000000000000001)',
                 'label': '平面点[3]，x 等于 -4.5，y 等于 0.0000000000000000000000001'}]}
        for stage, readouts in values.items():
            for index in range(16):
                records.append(dict(common, recordKind='AXIOM_NATIVE_POINT_READOUT_AX', stage=stage + '-' + str(index),
                                    visited=5, readouts=deepcopy(readouts)))
        records.append(dict(common, recordKind='AXIOM_NATIVE_POINT_SELECTION', stage='advertised-native-selection',
                            writeSucceeded=True, standardString='(1, 2)', stringObjects=['(1, 2)'],
                            advertisedTypes=['NSStringPboardType']))
        self.assertEqual(check_probe_records(records, app)['actualAXTraversals'], 32)
        mutations = [
            lambda r: r.pop(3),
            lambda r: r[0].update(bundlePath='/usr/bin/xctest'),
            lambda r: r[0].update(executablePath='/other/Axiom'),
            lambda r: r[0].update(applicationRunning=False),
            lambda r: r[0].update(completedLaunchRequested=True),
            lambda r: r[3].update(readouts=[]),
            lambda r: r[3].update(stage='initial-1'),
            lambda r: r[3]['readouts'][0].update(value='(1, 0)'),
            lambda r: r[-1].update(writeSucceeded=False),
            lambda r: r[-1].update(stringObjects=[]),
        ]
        for index, mutation in enumerate(mutations):
            damaged = deepcopy(records); mutation(damaged)
            with self.subTest(index=index), self.assertRaises(RuntimeError):
                check_probe_records(damaged, app)


def self_test():
    before = source_metadata(ROOT)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(GateControls))
    require(source_metadata(ROOT) == before, 'Source changed during synthetic hosted-test controls')
    value = dict(before, testsRun=result.testsRun, failures=len(result.failures), errors=len(result.errors),
                 skipped=len(result.skipped), passed=result.wasSuccessful(), nativeExecution=False,
                 swiftCompile='not-run', scope='synthetic result-gate controls only')
    print('AXIOM_NATIVE_COMPONENT_GATE_CONTROLS ' + json.dumps(value, ensure_ascii=False))
    return 0 if result.wasSuccessful() else 1


if __name__ == '__main__':
    sys.exit(main())
