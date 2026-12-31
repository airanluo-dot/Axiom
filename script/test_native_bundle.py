#!/usr/bin/env python3
"""Verify actual packaged helpers after moving Axiom.app outside the checkout."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import sys
import tempfile
import time

from document_handlers import validate_handlers
from installed_docs import verify as verify_offline_guides
from test_polynomial_factor_reference import cases as factor_reference_cases, check as check_factor_reference

ROOT = Path(__file__).resolve().parents[1]
SYSTEM_PREFIXES = ('/usr/lib/', '/System/Library/', '/System/Cryptexes/OS/')


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', type=Path, default=ROOT / 'dist/Axiom.app')
    parser.add_argument('--output', type=Path,
                        default=ROOT / 'artifacts/native-bundle/RelocationResults.json')
    args = parser.parse_args()
    receipt = {'schemaVersion': 1, 'status': 'not-run',
               'startedAt': datetime.now(timezone.utc).isoformat(),
               'system': platform.system(), 'architecture': platform.machine(),
               'sourceBundle': str(args.app.resolve()), 'checkout': str(ROOT),
               'commands': [], 'mathChecks': [], 'nativeImages': [],
               'relocatedReferenceSuites': [],
               'physicalMacAcceptance': 'not-established-by-this-script',
               'notarization': 'not-evaluated', 'limitations': []}
    # Keep the user's HOME unchanged, while inheriting no loader overrides,
    # compiler search paths, command aliases, or package-manager PATH entries.
    clean = {key: os.environ[key] for key in ('HOME', 'USER', 'LOGNAME') if key in os.environ}
    clean.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin', LANG='en_US.UTF-8', LC_ALL='en_US.UTF-8')
    receipt['environment'] = {'inheritedKeys': sorted(clean),
        'removedLoaderVariableNames': sorted(k for k in os.environ if k.startswith(('DYLD_', 'LD_'))),
        'runtimeDiagnosticAddition': {'DYLD_PRINT_LIBRARIES': '1'}}

    def run(command, cwd, *, input_text=None, trace=False, checked=True):
        environment = dict(clean)
        if trace:
            environment['DYLD_PRINT_LIBRARIES'] = '1'
        record = {'argv': [str(x) for x in command], 'cwd': str(cwd),
                  'dyldTraceRequested': trace, 'stdin': input_text}
        receipt['commands'].append(record)
        started = time.monotonic()
        try:
            result = subprocess.run(record['argv'], cwd=cwd, env=environment,
                input=input_text, text=True, capture_output=True, timeout=60)
        except subprocess.TimeoutExpired as error:
            record.update(timedOut=True, elapsedSeconds=time.monotonic() - started,
                stdout=(error.stdout or b'').decode(errors='replace') if isinstance(error.stdout, bytes) else error.stdout,
                stderr=(error.stderr or b'').decode(errors='replace') if isinstance(error.stderr, bytes) else error.stderr)
            raise
        record.update(returncode=result.returncode, stdout=result.stdout,
                      stderr=result.stderr, elapsedSeconds=time.monotonic() - started)
        require(not checked or result.returncode == 0,
                f"Command failed ({result.returncode}): {' '.join(record['argv'])}")
        return result

    try:
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'This verification requires a real Apple Silicon macOS host; no native checks ran.')
        source = args.app.resolve(strict=True)
        require(source.is_dir() and source.suffix == '.app', 'Supply an actual packaged .app directory.')
        canonical = json.loads((ROOT / 'Sources/AxiomVersion/Resources/Version.json').read_text())
        lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
        marketing = '.'.join(str(canonical[k]) for k in ('major', 'minor', 'patch'))
        semver = marketing + ('-' + '.'.join(canonical['prerelease']) if canonical['prerelease'] else '')
        receipt['expectedVersion'] = canonical
        with tempfile.TemporaryDirectory(prefix='axiom-relocation-', dir='/private/tmp') as folder:
            work = Path(folder).resolve()
            require(not work.is_relative_to(ROOT), 'Relocation directory must be outside the checkout.')
            copied = work / 'Axiom.app'
            receipt.update(relocatedBundle=str(copied), workingDirectory=str(work))
            run(['/usr/bin/ditto', source, copied], work)
            require({path.name for path in copied.iterdir()} == {'Contents'},
                    'A signed macOS app must keep resources inside Contents, not beside it.')
            for path in copied.rglob('*'):
                if path.is_symlink():
                    require(path.resolve(strict=True).is_relative_to(copied),
                            'Bundle symlink escapes the relocated bundle: ' + str(path))
            contents = copied / 'Contents'
            receipt['offlineGuides'] = verify_offline_guides(contents / 'Resources')
            cli, mcp = contents / 'Helpers/axiom', contents / 'Helpers/axiom-mcp'
            entries = [contents / 'MacOS/Axiom', cli, mcp]
            frameworks = contents / 'Frameworks'
            libraries = sorted({p.resolve() for p in frameworks.rglob('*.dylib')})
            require(all(p.is_file() for p in entries) and libraries, 'Packaged executable/library is missing.')
            bundled_lock = json.loads((contents / 'Resources/ThirdParty/native-math.lock.json').read_text())
            require(bundled_lock == lock, 'The packaged native dependency lock differs from the source lock.')
            info = plistlib.loads((contents / 'Info.plist').read_bytes())
            require(str(info.get('CFBundleVersion')) == str(canonical['build']) and
                    info.get('CFBundleShortVersionString') == marketing, 'App Info.plist version mismatch.')
            receipt['documentHandlerRanks'] = validate_handlers(info)
            receipt['bundleInfo'] = {k: info.get(k) for k in
                ('CFBundleIdentifier', 'CFBundleVersion', 'CFBundleShortVersionString')}
            signature = run(['/usr/bin/codesign', '-d', '--verbose=4', copied], work, checked=False)
            receipt['signature'] = {'details': signature.stderr, 'displayExitCode': signature.returncode,
                'kind': ('ad-hoc' if 'Signature=adhoc' in signature.stderr else
                         'developer-id' if 'Authority=Developer ID Application:' in signature.stderr else
                         'other-signature' if signature.returncode == 0 else 'unsigned-or-unreadable')}
            run(['/usr/bin/codesign', '--verify', '--deep', '--strict', copied], work)
            receipt['signature']['deepStrictVerificationPassed'] = True

            expected_math = {}
            for library in lock['libraries']:
                if library['linkage'] == 'shared':
                    matches = [p for p in libraries if p.name.startswith('lib' + library['name'] + '.')]
                    require(len(matches) == 1, 'Expected one bundled dynamic image for ' + library['name'])
                    expected_math[library['name']] = matches[0]
            require({'gmp', 'mpfr', 'flint'} <= expected_math.keys(), 'GMP, MPFR and FLINT must be bundled dynamic libraries.')
            math_image_prefixes = tuple('lib' + name + '.' for name in expected_math)

            # Inspect all shipped entry points and dylibs. In this bundle layout,
            # MacOS and Helpers have the same parent relative to Frameworks.
            for path in entries + libraries:
                original = source / path.relative_to(copied)
                require(sha256(path) == sha256(original), 'Copied native binary differs from the packaged source.')
                architectures = run(['/usr/bin/lipo', '-archs', path], work).stdout.split()
                require(architectures == ['arm64'], 'Unexpected architecture in ' + str(path))
                run(['/usr/bin/codesign', '--verify', '--strict', path], work)
                listing = run(['/usr/bin/otool', '-L', path], work).stdout
                commands = run(['/usr/bin/otool', '-l', path], work).stdout
                rpaths, dependencies = [], []
                for block in re.split(r'(?m)^Load command \d+\s*$', commands):
                    if re.search(r'(?m)^\s*cmd LC_RPATH\s*$', block):
                        match = re.search(r'(?m)^\s*path (.+) \(offset \d+\)', block)
                        require(match is not None, 'Could not parse an LC_RPATH command.')
                        rpaths.append(match.group(1))
                    elif re.search(r'(?m)^\s*cmd LC_(?:LOAD|LOAD_WEAK|REEXPORT|LOAD_UPWARD)_DYLIB\s*$', block):
                        match = re.search(r'(?m)^\s*name (.+) \(offset \d+\)', block)
                        require(match is not None, 'Could not parse a dylib load command.')
                        dependencies.append(match.group(1))
                require(dependencies, 'No dependency load commands parsed for ' + str(path))

                def expand(location):
                    if location == '@loader_path' or location.startswith('@loader_path/'):
                        return Path(str(path.parent) + location[len('@loader_path'):]).resolve()
                    if location == '@executable_path' or location.startswith('@executable_path/'):
                        return Path(str(entries[0].parent) + location[len('@executable_path'):]).resolve()
                    require(location.startswith(SYSTEM_PREFIXES), 'Non-system absolute/relative load path: ' + location)
                    return Path(location).resolve()

                search_paths = [expand(value) for value in rpaths]
                require(all(p.is_relative_to(copied) or str(p).startswith(SYSTEM_PREFIXES) for p in search_paths),
                        'A loader search path escapes the relocated bundle.')
                resolved, math_dependencies = [], set()
                for dependency in dependencies:
                    candidates = ([p / dependency[len('@rpath/'):] for p in search_paths]
                                  if dependency.startswith('@rpath/') else [expand(dependency)])
                    actual = next((p.resolve() for p in candidates if p.is_file()), None)
                    system = next((str(p) for p in candidates if str(p).startswith(SYSTEM_PREFIXES)), None)
                    require(actual is not None or system is not None, 'Unresolved bundled dependency: ' + dependency)
                    if actual is not None:
                        require(actual.is_relative_to(copied) or str(actual).startswith(SYSTEM_PREFIXES),
                                'A dependency resolves outside the copied bundle: ' + str(actual))
                    if Path(dependency).name.startswith(math_image_prefixes):
                        require(actual in expected_math.values(), 'Math dependency does not resolve to copied Frameworks.')
                        math_dependencies.add(actual)
                    resolved.append({'installName': dependency, 'resolvedPath': str(actual) if actual else system,
                                     'evidence': 'load-command-resolution'})
                if path in entries:
                    require(set(expected_math.values()) <= math_dependencies,
                            'An entry point does not load every packaged native math library: ' + str(path))
                receipt['nativeImages'].append({'path': str(path.relative_to(copied)), 'sha256': sha256(path),
                    'architectures': architectures, 'otoolLibraries': listing, 'rpaths': rpaths, 'dependencies': resolved})

            factor_case = next(case for case in factor_reference_cases() if case['id'] == 'original-x4-plus4')
            requests = [
                ('version', {'operation': 'version', 'arguments': {}}),
                ('schema', {'operation': 'schema', 'arguments': {'name': 'workspace'}}),
                ('capabilities', {'operation': 'capabilities', 'arguments': {}}),
                ('gmp', {'operation': 'evaluate', 'arguments': {'expression': '9999999999999999999999999999999999999999^2'}}),
                ('mpfr', {'operation': 'evaluate', 'arguments': {'expression': 'sqrt(2)', 'digits': 80}}),
                ('symengine', {'operation': 'solve', 'arguments': {'expression': '(3*x+1)^2=0'}}),
                ('flint', factor_case['request']),
            ]
            examples = sorted((contents / 'Resources/Examples').glob('*.axiom'))
            for example in examples:
                requests.append((example.name, {'operation': 'document.open', 'arguments': {'path': str(example)}}))
            requests.append(('notices', {'operation': 'licenses', 'arguments': {}}))
            for name in receipt['offlineGuides']['schemaNames']:
                if name != 'workspace.schema.json':
                    requests.append((name, {'operation': 'schema', 'arguments': {'name': name.removesuffix('.schema.json')}}))
            version = json.loads(run([cli, '--version'], work, trace=True).stdout)
            require(version.get('version') == semver and version.get('build') == str(canonical['build']),
                    'Relocated CLI version mismatch.')
            receipt['cliVersion'] = version
            cli_results = {name: json.loads(run([cli, 'request', json.dumps(request)], work, trace=True).stdout)
                           for name, request in requests}
            messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                           'clientInfo': {'name': 'axiom-bundle-verifier', 'version': '1'}}},
                {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
            messages += [{'jsonrpc': '2.0', 'id': name, 'method': 'tools/call',
                'params': {'name': request['operation'], 'arguments': request['arguments']}}
                for name, request in requests]
            raw = run([mcp, '--root', work], work, trace=True,
                      input_text=''.join(json.dumps(m) + '\n' for m in messages))
            replies = [json.loads(line) for line in raw.stdout.splitlines()]
            by_id = {reply['id']: reply for reply in replies}
            require(len(replies) == len(requests) + 1 and len(by_id) == len(replies), 'Incomplete MCP response transcript.')
            initialization = by_id['initialize']['result']
            require(initialization['protocolVersion'] == '2025-11-25' and
                    initialization['serverInfo']['version'] == semver, 'Relocated MCP version mismatch.')
            for name, request in requests:
                tool = by_id[name]['result']
                structured = tool.get('structuredContent')
                texts = [v['text'] for v in tool.get('content', []) if v.get('type') == 'text']
                require(tool.get('isError') is False and isinstance(structured, dict) and
                        len(texts) == 1 and json.loads(texts[0]) == structured, 'Invalid MCP result: ' + name)
                # MCP has a session registry; a one-shot CLI intentionally does
                # not advertise its additional session tools.
                shared = ('version', 'documentSchema', 'offline', 'nativeMath', 'mathFunctions')
                require(all(structured.get(k) == cli_results[name].get(k) for k in shared)
                        if name == 'capabilities' else structured == cli_results[name], 'CLI/MCP mismatch: ' + name)
            require(cli_results['version'] == canonical, 'Packaged version resource differs from the canonical source.')
            require(cli_results['schema'] == json.loads((ROOT / 'Schema/workspace.schema.json').read_text()),
                    'Relocated document schema resource differs from the canonical open format.')
            for name in receipt['offlineGuides']['schemaNames']:
                if name != 'workspace.schema.json':
                    require(cli_results[name] == json.loads((ROOT / 'Schema' / name).read_text()),
                            'Installed document schema differs: ' + name)
            for example in examples:
                require(cli_results[example.name] == json.loads(example.read_bytes()),
                        'Installed example did not round-trip through both helpers: ' + example.name)
            require(cli_results['notices']['text'].strip() == (ROOT / 'Docs/ThirdPartyNotices.txt').read_text().strip(),
                    'Native legal notices differ from the published text.')
            receipt['offlineGuides']['reopenedExamples'] = [example.name for example in examples]
            receipt['documentSchemaResourceVerified'] = True
            native = cli_results['capabilities']['nativeMath']
            versions = {item['name']: item['version'] for item in lock['libraries']}
            require(native['integerLibrary'] == 'GMP' and native['integerVersion'] == versions['gmp'] and
                    native['elementaryLibrary'] == 'MPFR' and native['elementaryVersion'] == versions['mpfr'] and
                    native['polynomialLibrary'] == 'SymEngine' and native['polynomialVersion'] == versions['symengine'] and
                    native['polynomialFactorLibrary'] == 'FLINT' and native['polynomialFactorVersion'] == versions['flint'] and
                    native['elementaryThreadLocalState'] is True, 'Actual native backend version mismatch.')
            require(cli_results['capabilities']['offline'] is True and cli_results['capabilities']['version'] == semver,
                    'Relocated capabilities mismatch.')
            require(cli_results['gmp'].get('exact') is True and
                    cli_results['gmp'].get('text') == str(int('9' * 40) ** 2), 'GMP exact integer result mismatch.')
            require(cli_results['mpfr'].get('decimal') ==
                    '1.41421356237309504880168872420969807856967187537694807317667973799073247846210704' and
                    cli_results['mpfr'].get('digits') == 80 and 'MPFR' in cli_results['mpfr'].get('method', ''),
                    'MPFR 80-place result mismatch.')
            require(cli_results['symengine'].get('exactRoots') == ['-1/3'] and
                    cli_results['symengine'].get('isComplete') is True, 'SymEngine polynomial-power solve mismatch.')
            factor_issues, factor_observed = check_factor_reference(factor_case, cli_results['flint'], None)
            require(not factor_issues, 'FLINT exact factorization after relocation failed: ' + '; '.join(factor_issues))
            receipt['factorizationCheck'] = {'fixtureID': factor_case['id'],
                'expectedContent': factor_case['content'], 'expectedFactors': factor_case['factors'],
                'observed': factor_observed, 'independentExactProductVerified': True}
            receipt['nativeMath'] = native
            receipt['mathChecks'] = [{'id': name, 'request': request, 'cli': cli_results[name],
                'mcpStructured': by_id[name]['result']['structuredContent'], 'passed': True}
                for name, request in requests if name in ('gmp', 'mpfr', 'symengine', 'flint')]

            # The new exact-source projection, Arb quantile and conic paths run in the
            # relocated product too. Reuse their fixed independent references;
            # development-only Python orchestrates actual helpers and is not a
            # dependency of those helpers or of the installed application.
            for name, script, count in (
                ('normal-tail', 'test_normal_tail_reference.py', 50),
                ('normal-interval', 'test_normal_interval_reference.py', 35),
                ('student-interval', 'test_student_interval_reference.py', 78),
                ('factored-conic', 'test_factored_conic_reference.py', 25),
                ('rational-projection', 'test_rational_projection_reference.py', 45),
                ('scientific-functions', 'test_scientific_functions_reference.py', 156),
                ('rational-integration', 'test_rational_partial_fractions_reference.py', 20),
                ('conic-area', 'test_conic_area_reference.py', 38),
                ('complex-rref', 'test_complex_matrix_rref_reference.py', 31),
                ('complex-spaces', 'test_complex_matrix_spaces_reference.py', 48),
                ('conic-perimeter', 'test_conic_perimeter_reference.py', 34),
            ):
                result_path = args.output.resolve().parent / (name + '-RelocatedResults.json')
                result_path.parent.mkdir(parents=True, exist_ok=True)
                result_path.unlink(missing_ok=True)
                check = {'name': name, 'expectedCaseCount': count,
                         'result': str(result_path), 'passed': False}
                receipt['relocatedReferenceSuites'].append(check)
                try:
                    result = run([sys.executable, ROOT / 'script' / script,
                                  '--binary-dir', cli.parent, '--output', result_path],
                                 work, checked=False)
                    check['exitCode'] = result.returncode
                    if result_path.is_file():
                        evidence = json.loads(result_path.read_text())
                        check.update(sha256=sha256(result_path),
                            sourceFingerprint=evidence.get('sourceFingerprint'),
                            binarySHA256=evidence.get('binarySHA256'),
                            cliPassed=evidence.get('cliPassed'),
                            mcpPassed=evidence.get('mcpPassed'),
                            verificationIssues=evidence.get('verificationIssues'))
                        check['passed'] = (result.returncode == 0 and evidence.get('passed') is True
                            and evidence.get('caseCount') == count
                            and evidence.get('cliPassed') == evidence.get('mcpPassed') == count
                            and not evidence.get('verificationIssues'))
                except (OSError, ValueError, subprocess.TimeoutExpired) as error:
                    check['failure'] = type(error).__name__ + ': ' + str(error)
            require(all(check['passed'] for check in receipt['relocatedReferenceSuites']),
                    'A relocated mathematical reference suite failed. All independent outcomes are retained.')

            observed = set()
            for command in receipt['commands']:
                if command['dyldTraceRequested']:
                    command['observedMathImages'] = []
                    for line in command.get('stderr', '').splitlines():
                        match = re.search(r'(/[^\n]*?\.dylib)(?:\s|$)', line) if line.startswith('dyld') else None
                        if match and Path(match.group(1)).name.startswith(math_image_prefixes):
                            path = Path(match.group(1)).resolve()
                            require(path in expected_math.values(), 'dyld loaded math outside the relocated bundle: ' + str(path))
                            observed.add(str(path))
                            command['observedMathImages'].append(str(path))
            receipt['dyldObservedMathImages'] = sorted(observed)
            if observed:
                require(observed == {str(p) for p in expected_math.values()}, 'Incomplete native math load trace.')
                receipt['dependencyEvidence'] = 'otool-audit-and-actual-dyld-image-trace'
            else:
                receipt['dependencyEvidence'] = 'otool-resolution-and-successful-native-calls'
                receipt['limitations'].append('dyld print diagnostics were unavailable; no loaded-image trace is claimed. '
                    'Relative load commands resolved to copied files and actual native calls succeeded. Signatures were not modified.')
            receipt['status'] = 'passed'
        receipt['temporaryCopyRemoved'] = True
    except Exception as error:
        receipt['status'] = 'failed' if receipt['commands'] else 'not-run'
        receipt['error'] = str(error)
    finally:
        receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(f"Native bundle relocation: {receipt['status']}; receipt: {args.output}")
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
