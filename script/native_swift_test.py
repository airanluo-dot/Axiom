#!/usr/bin/env python3
"""Run unchanged Swift tests using an identified development-only Darwin host.

The host loads the same SwiftPM-built test bundles and forwards all original
arguments. No SDK binary is edited, no test is omitted, and no product uses it.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
IDENTIFIER = 'io.github.airanluo-dot.Axiom.native-test-host'


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__, add_help=False)
    parser.add_argument('--host-output', type=Path, default=ROOT/'artifacts/native-test-host')
    options, test_arguments = parser.parse_known_args()
    if test_arguments[:1] == ['--']:
        test_arguments = test_arguments[1:]
    run_id = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S.%fZ')
    output = options.host_output.resolve()/run_id
    output.mkdir(parents=True, exist_ok=False)
    receipt = {'schemaVersion': 1, 'startedAtUTC': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(),
               'testArguments': test_arguments, 'commands': [], 'status': 'not-run',
               'purpose': 'Identified development host for the unchanged native Swift Testing bundles',
               'productDependency': False}
    result_code = 1

    def captured(command):
        result = subprocess.run([str(value) for value in command], cwd=ROOT,
                                text=True, capture_output=True)
        receipt['commands'].append({'argv': [str(value) for value in command],
            'exitCode': result.returncode, 'stdout': result.stdout, 'stderr': result.stderr})
        if result.returncode != 0:
            sys.stdout.write(result.stdout)
            sys.stderr.write(result.stderr)
            raise RuntimeError(f'Native test host preparation failed with exit {result.returncode}')
        return result.stdout

    try:
        if platform.system() != 'Darwin' or platform.machine() != 'arm64':
            raise RuntimeError('Native Swift testing requires an actual Apple Silicon macOS host; no native command ran')
        receipt['sourceCommit'] = captured(['git', 'rev-parse', 'HEAD']).strip()
        captured([sys.executable, ROOT/'script/version.py'])
        source = ROOT/'script/NativeTestHost.c'
        info = ROOT/'Config/Generated-NativeTestHost-Info.plist'
        directory = ROOT/'.build/NativeTestHost'
        binaries = directory/'bin'
        binaries.mkdir(parents=True, exist_ok=True)
        executable = binaries/'swiftpm-testing-helper'
        compiler = captured(['/usr/bin/xcrun', '--sdk', 'macosx', '--find', 'clang']).strip()
        sdk_path = captured(['/usr/bin/xcrun', '--sdk', 'macosx', '--show-sdk-path']).strip()
        receipt['sdk'] = {'name': 'macosx', 'path': sdk_path,
                          'version': captured(['/usr/bin/xcrun', '--sdk', 'macosx', '--show-sdk-version']).strip()}
        receipt['compilerVersion'] = captured([compiler, '--version'])
        # The resolved compiler path bypasses xcrun's SDK environment setup.
        # Select its matching macOS SDK explicitly for headers and linking.
        captured([compiler, '-std=c11', '-Wall', '-Wextra', '-Werror', '-arch', 'arm64',
                  '-isysroot', sdk_path, '-mmacosx-version-min=27.0', '-framework', 'CoreFoundation',
                  '-Xlinker', '-sectcreate', '-Xlinker', '__TEXT', '-Xlinker', '__info_plist',
                  '-Xlinker', info, source, '-o', executable])
        observed = json.loads(captured([executable, '--identity']))
        if observed.get('bundleIdentifier') != IDENTIFIER:
            raise RuntimeError('Compiled test host did not expose its actual generated CFBundleIdentifier')
        toolset = directory/'toolset.json'
        toolset.write_text(json.dumps({'schemaVersion': '1.0', 'rootPath': str(binaries)}, indent=2)+'\n')
        receipt['host'] = {'path': str(executable), 'sha256': sha256(executable),
            'sourceSHA256': sha256(source), 'infoSHA256': sha256(info), 'identity': observed,
            'toolset': str(toolset), 'toolsetSHA256': sha256(toolset)}
        records = output/'processes'
        records.mkdir()
        environment = dict(os.environ)
        environment['AXIOM_NATIVE_TEST_HOST_OUTPUT'] = str(records)
        command = ['swift', 'test', '--toolset', str(toolset), *test_arguments]
        receipt['testCommand'] = command
        print('Native Swift test host evidence: ' + str(output), flush=True)
        # Inherit stdout/stderr: the caller retains precisely the original test
        # output (including traps), parallelism, filters and xUnit destination.
        result = subprocess.run(command, cwd=ROOT, env=environment)
        receipt['swiftTestExitCode'] = result.returncode
        receipt['hostedProcesses'] = [json.loads(path.read_text()) for path in sorted(records.glob('host-*.json'))]
        verified = bool(receipt['hostedProcesses']) and all(
            record.get('bundleIdentifier') == IDENTIFIER and record.get('testEntryPointLoaded') is True
            for record in receipt['hostedProcesses'])
        receipt['identifiedHostActuallyUsed'] = verified
        result_code = result.returncode
        if result_code == 0 and not verified:
            result_code = 1
            receipt['error'] = 'SwiftPM did not record an execution of the identified native test host'
        receipt['status'] = 'passed' if result_code == 0 else 'failed'
    except Exception as error:
        receipt.update(status='failed', error=str(error))
        print(str(error), file=sys.stderr)
    receipt['finishedAtUTC'] = datetime.now(timezone.utc).isoformat()
    receipt['exitCode'] = result_code
    (output/'Results.json').write_text(json.dumps(receipt, indent=2)+'\n')
    return result_code


if __name__ == '__main__':
    raise SystemExit(main())
