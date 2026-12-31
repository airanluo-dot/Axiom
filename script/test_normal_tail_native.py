#!/usr/bin/env python3
"""Compile only the normal C ABI against installed locked libraries and check fixed references."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import platform
import shlex
import subprocess
from release_gate import source_fingerprint
from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from test_polynomial_factor_candidate import installed_inputs
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/NormalTailAccuracy.json'
INTERVAL_FIXTURE = ROOT / 'Docs/ValidationCases/NormalIntervalAccuracy.json'
SOURCE = ROOT / 'Sources/CNativeMath/Normal.cpp'
HEADER = ROOT / 'Sources/CNativeMath/include/AxiomNormal.h'


def loaded_symbols(library):
    class DlInfo(ctypes.Structure):
        _fields_ = [('filename', ctypes.c_char_p), ('base', ctypes.c_void_p),
                    ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]
    dladdr = ctypes.CDLL(None).dladdr
    dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(DlInfo)]; dladdr.restype = ctypes.c_int
    result = {}
    for name in ('mpfr_erfc', 'mpfr_get_d', 'arb_hypgeom_erfcinv', 'arb_get_interval_mpfr', '__gmpz_init'):
        info = DlInfo()
        if not dladdr(ctypes.cast(getattr(library, name), ctypes.c_void_p), ctypes.byref(info)) or not info.filename:
            raise ValueError('Could not identify the loaded image for ' + name)
        result[name] = str(Path(os.fsdecode(info.filename)).resolve())
    return result


def bind(library):
    probability = library.axiom_normal_probability_binary64
    probability.argtypes = [ctypes.c_double] * 3 + [ctypes.c_int32, ctypes.c_uint32,
                                                 ctypes.POINTER(ctypes.c_double), ctypes.POINTER(ctypes.c_uint32)]
    probability.restype = ctypes.c_int
    quantile = library.axiom_normal_quantile_binary64
    quantile.argtypes = [ctypes.c_double] * 3 + [ctypes.POINTER(ctypes.c_double), ctypes.POINTER(ctypes.c_uint32)]
    quantile.restype = ctypes.c_int
    interval = library.axiom_normal_interval_binary64
    interval.argtypes = [ctypes.c_double] * 4 + [ctypes.POINTER(ctypes.c_double), ctypes.POINTER(ctypes.c_uint32)]
    interval.restype = ctypes.c_int
    return probability, quantile, interval


def evaluate(function, values, expected, identifier):
    output, precision = ctypes.c_double(123), ctypes.c_uint32(999)
    status = function(*values, ctypes.byref(output), ctypes.byref(precision))
    issues = []
    if status != 0: issues.append('Native call did not succeed: ' + str(status))
    if output.value.hex() != expected: issues.append('Final binary64 bits differ from independent reference')
    exact_median = function.__name__ == 'axiom_normal_quantile_binary64' and values[0] == 0.5
    equal_bounds = function.__name__ == 'axiom_normal_interval_binary64' and values[0] == values[1]
    allowed = (0,) if exact_median or equal_bounds else (128, 256, 512, 1024, 2048, 4096)
    if precision.value not in allowed: issues.append('Invalid or unbounded working-precision report')
    return {'id': identifier, 'arguments': values, 'status': status, 'actualHex': output.value.hex(),
            'expectedHex': expected, 'workingPrecision': precision.value, 'passed': not issues, 'issues': issues}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/normal-tail-native/NativeResults.json')
    args = parser.parse_args(); native, output = args.native_prefix.resolve(), args.output.resolve()
    system = platform.system(); extension = '.dylib' if system == 'Darwin' else '.so'
    library_path = output.parent / ('libAxiomNormalNative' + extension)
    for protected in {native, (ROOT / '.native-math').resolve()}:
        if any(path == protected or protected in path.parents for path in (output, library_path)):
            parser.error('Verification output and compiled test library must stay outside dependency prefixes')
    cases = json.loads(FIXTURE.read_text())
    intervals = [case for case in json.loads(INTERVAL_FIXTURE.read_text())['cases']
                 if case['request']['operation'] == 'distribution' and 'expectedError' not in case]
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'system': system, 'architecture': platform.machine(), 'swiftWasRun': False, 'nativePrefix': str(native),
        'fixtureSHA256': digest(FIXTURE), 'sourceSHA256': {str(path.relative_to(ROOT)): digest(path)
            for path in (SOURCE, HEADER, Path(__file__), ROOT / 'script/test_polynomial_factor_candidate.py')},
        'intervalFixtureSHA256': digest(INTERVAL_FIXTURE), 'intervalResults': [], 'intervalBoundaries': [],
        'concurrentIntervals': [],
        'probabilityResults': [], 'quantileResults': [], 'boundaries': [], 'concurrentResults': [], 'verificationIssues': [],
        'scope': 'Direct normal C ABI only; not a Swift/application/Darwin acceptance result. Existing FLINT polynomial upstream checks do not establish Arb test coverage.'}
    output.parent.mkdir(parents=True, exist_ok=True)
    dependencies = {}
    try:
        build, build_path, dependencies, expected_versions = installed_inputs(native, ROOT / 'ThirdParty/native-math.lock.json')
        receipt['nativeBuildReceipt'] = {'path': str(build_path), 'sha256': digest(build_path),
            'upstreamTests': build['upstreamTests'], 'scopeLimit': 'Previously recorded checks are unchanged; this script does not run or claim the Arb upstream module suite.'}
        receipt['dependencySHA256'] = dependencies
        command = shlex.split(os.environ.get('CXX', 'clang++' if system == 'Darwin' else 'c++'))
        command += ['-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC', '-dynamiclib' if system == 'Darwin' else '-shared']
        if system == 'Darwin':
            sdk = subprocess.run(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], capture_output=True, text=True, check=True)
            receipt['compilerSDK'] = sdk.stdout.strip()
            command += ['-arch', 'arm64', '-mmacosx-version-min=27.0', '-isysroot', sdk.stdout.strip()]
        command += ['-I' + str(ROOT / 'Sources/CNativeMath/include'), '-I' + str(native / 'include'), str(SOURCE),
                    '-L' + str(native / 'lib'), '-Wl,-rpath,' + str(native / 'lib'), '-lflint', '-lmpfr', '-lgmp', '-o', str(library_path)]
        compiled = subprocess.run(command, capture_output=True, text=True, timeout=60)
        receipt['compile'] = {'command': command, 'returncode': compiled.returncode, 'stdout': compiled.stdout, 'stderr': compiled.stderr}
        if compiled.returncode: raise ValueError('The actual dedicated C ABI compilation failed')
        receipt['testLibrarySHA256'] = digest(library_path)
        library = ctypes.CDLL(str(library_path)); probability, quantile, interval = bind(library)
        for name in ('axiom_normal_probability_backend_version', 'axiom_normal_quantile_backend_version'):
            getattr(library, name).restype = ctypes.c_char_p
        receipt['runtimeVersions'] = {'mpfr': library.axiom_normal_probability_backend_version().decode(),
                                      'flint': library.axiom_normal_quantile_backend_version().decode(),
                                      'gmp': ctypes.c_char_p.in_dll(library, '__gmp_version').value.decode()}
        if receipt['runtimeVersions'] != expected_versions: raise ValueError('Loaded runtime versions differ from the locked dependencies')
        receipt['loadedSymbols'] = loaded_symbols(library)
        for symbol, actual in receipt['loadedSymbols'].items():
            name = 'mpfr' if symbol.startswith('mpfr_') else 'gmp' if symbol.startswith('__gmp') else 'flint'
            if Path(actual) != (native / ('lib/lib' + name + extension)).resolve():
                raise ValueError('The called ' + symbol + ' resolved outside the locked installed library')
        jobs = []
        for row in cases['nativeProbabilityCases']:
            values = [row['x'], row['mean'], row['sd'], int(row['upperTail']), row['multiplier']]
            receipt['probabilityResults'].append(evaluate(probability, values, row['binary64Hex'], row['id']))
            jobs.append((probability, values, row['binary64Hex'], row['id']))
        for row in cases['nativeQuantileCases']:
            values = [row['p'], row['mean'], row['sd']]
            receipt['quantileResults'].append(evaluate(quantile, values, row['binary64Hex'], row['id']))
            jobs.append((quantile, values, row['binary64Hex'], row['id']))
        interval_jobs = []
        for case in intervals:
            args = case['request']['arguments']
            values = [args[field] for field in ('lower', 'upper', 'mean', 'sd')]
            job = (interval, values, case['binary64Hex'], case['id'])
            receipt['intervalResults'].append(evaluate(*job))
            interval_jobs.append(job)
        invalid = [('probability-nan-x', probability, [math.nan, 0, 1, 0, 1], 1),
                   ('probability-infinite-x', probability, [math.inf, 0, 1, 0, 1], 1),
                   ('probability-nan-mean', probability, [0, math.nan, 1, 0, 1], 1),
                   ('probability-zero-sd', probability, [0, 0, 0, 0, 1], 1),
                   ('probability-negative-sd', probability, [0, 0, -1, 0, 1], 1),
                   ('probability-infinite-sd', probability, [0, 0, math.inf, 0, 1], 1),
                   ('probability-invalid-tail', probability, [0, 0, 1, 2, 1], 1),
                   ('probability-invalid-multiplier', probability, [0, 0, 1, 0, 3], 1),
                   ('quantile-zero', quantile, [0, 0, 1], 2), ('quantile-one', quantile, [1, 0, 1], 2),
                   ('quantile-negative', quantile, [-.1, 0, 1], 2), ('quantile-above-one', quantile, [1.1, 0, 1], 2),
                   ('quantile-nan', quantile, [math.nan, 0, 1], 1), ('quantile-infinite', quantile, [math.inf, 0, 1], 1),
                   ('quantile-infinite-mean', quantile, [.5, math.inf, 1], 1),
                   ('quantile-zero-sd', quantile, [.5, 0, 0], 1), ('quantile-negative-sd', quantile, [.5, 0, -1], 1),
                   ('quantile-nan-sd', quantile, [.5, 0, math.nan], 1)]
        interval_invalid = [
            ('interval-nan-lower', interval, [math.nan, 1, 0, 1], 1),
            ('interval-nan-upper', interval, [0, math.nan, 0, 1], 1),
            ('interval-infinite-lower', interval, [-math.inf, 1, 0, 1], 1),
            ('interval-infinite-upper', interval, [0, math.inf, 0, 1], 1),
            ('interval-nonfinite-mean', interval, [0, 1, math.inf, 1], 1),
            ('interval-zero-sd-at-equal-bounds', interval, [1, 1, 0, 0], 1),
            ('interval-negative-sd', interval, [0, 1, 0, -1], 1),
            ('interval-infinite-sd', interval, [0, 1, 0, math.inf], 1),
            ('interval-reversed', interval, [1, 0, 0, 1], 2)]
        for name, function, values, expected in invalid + interval_invalid:
            value, precision = ctypes.c_double(123), ctypes.c_uint32(999)
            status = function(*values, ctypes.byref(value), ctypes.byref(precision))
            records = receipt['intervalBoundaries' if function is interval else 'boundaries']
            records.append({'id': name, 'arguments': list(map(repr, values)), 'status': status,
                'expectedStatus': expected, 'actualHex': value.value.hex(), 'workingPrecision': precision.value,
                'passed': status == expected and value.value == 0 and precision.value == 0})
        for function, values in [(probability, [0, 0, 1, 0, 1]), (quantile, [.25, 0, 1]), (interval, [0, 1, 0, 1])]:
            precision, value = ctypes.c_uint32(999), ctypes.c_double(123)
            a = function(*values, None, ctypes.byref(precision))
            b = function(*values, ctypes.byref(value), None)
            records = receipt['intervalBoundaries' if function is interval else 'boundaries']
            records.append({'id': function.__name__ + '-null-outputs', 'statuses': [a, b],
                'workingPrecision': precision.value, 'actualHex': value.value.hex(),
                'passed': a == b == 1 and precision.value == 0 and value.value == 0})
        # Exercise saved thread-local flags without changing process precision,
        # exponent range, rounding mode or the installed library files.
        for name in ('mpfr_flags_save', 'mpfr_get_default_rounding_mode', 'mpfr_buildopt_tls_p'):
            getattr(library, name).restype = ctypes.c_uint
        for name in ('mpfr_get_default_prec', 'mpfr_get_emin', 'mpfr_get_emax'):
            getattr(library, name).restype = ctypes.c_long
        for name in ('mpfr_flags_set', 'mpfr_flags_clear'):
            getattr(library, name).argtypes = [ctypes.c_uint]; getattr(library, name).restype = None
        environment_functions = ['mpfr_get_default_prec', 'mpfr_get_emin', 'mpfr_get_emax', 'mpfr_get_default_rounding_mode']
        before = {name: getattr(library, name)() for name in environment_functions}
        saved = library.mpfr_flags_save()
        try:
            for flags in (0, 1, 4, 32, 63):
                library.mpfr_flags_clear(63); library.mpfr_flags_set(flags)
                a = evaluate(probability, [-1, 1, math.ulp(0.0), 0, 1], 0.0.hex(), 'flags-probability')
                b = evaluate(quantile, [math.ulp(0.0), 0, 1], cases['nativeQuantileCases'][0]['binary64Hex'], 'flags-quantile')
                after = library.mpfr_flags_save()
                receipt['boundaries'].append({'id': 'flags-' + str(flags), 'before': flags, 'after': after,
                    'passed': a['passed'] and b['passed'] and after == flags})
                c = evaluate(interval, [38.46, 38.48, 0, 1], math.ulp(0.0).hex(), 'flags-interval')
                after = library.mpfr_flags_save()
                receipt['intervalBoundaries'].append({'id': 'interval-flags-' + str(flags), 'before': flags,
                    'after': after, 'passed': c['passed'] and after == flags})
        finally:
            library.mpfr_flags_clear(63); library.mpfr_flags_set(saved)
        receipt['mpfrEnvironmentBefore'] = before
        receipt['mpfrEnvironmentAfter'] = {name: getattr(library, name)() for name in environment_functions}
        if receipt['mpfrEnvironmentBefore'] != receipt['mpfrEnvironmentAfter']:
            raise ValueError('The bridge changed the process MPFR environment')
        if library.mpfr_buildopt_tls_p() != 1: raise ValueError('The actual MPFR build lacks thread-local flags')
        with ThreadPoolExecutor(max_workers=4) as executor:
            receipt['concurrentResults'] = list(executor.map(lambda job: evaluate(*job), jobs))
            receipt['concurrentIntervals'] = list(executor.map(lambda job: evaluate(*job), interval_jobs))
    except (OSError, KeyError, TypeError, ValueError, RuntimeError, subprocess.SubprocessError) as failure:
        receipt['verificationIssues'].append(type(failure).__name__ + ': ' + str(failure))
    if source_fingerprint() != receipt['sourceFingerprint']: receipt['verificationIssues'].append('Source changed during native verification')
    for path, expected in dependencies.items():
        if digest(Path(path)) != expected: receipt['verificationIssues'].append('Installed native input changed: ' + path)
    if digest(FIXTURE) != receipt['fixtureSHA256']: receipt['verificationIssues'].append('Fixed references changed during native verification')
    if digest(INTERVAL_FIXTURE) != receipt['intervalFixtureSHA256']: receipt['verificationIssues'].append('Interval references changed during native verification')
    receipt['intervalsPassed'] = sum(row['passed'] for row in receipt['intervalResults'])
    receipt['intervalBoundariesPassed'] = sum(row['passed'] for row in receipt['intervalBoundaries'])
    receipt['concurrentIntervalsPassed'] = sum(row['passed'] for row in receipt['concurrentIntervals'])
    receipt['probabilitiesPassed'] = sum(row['passed'] for row in receipt['probabilityResults'])
    receipt['quantilesPassed'] = sum(row['passed'] for row in receipt['quantileResults'])
    receipt['boundariesPassed'] = sum(row['passed'] for row in receipt['boundaries'])
    receipt['concurrentPassed'] = sum(row['passed'] for row in receipt['concurrentResults'])
    receipt['passed'] = not receipt['verificationIssues'] and receipt['probabilitiesPassed'] == len(cases['nativeProbabilityCases']) \
        and receipt['quantilesPassed'] == len(cases['nativeQuantileCases']) and receipt['boundariesPassed'] == 25 \
        and receipt['concurrentPassed'] == len(cases['nativeProbabilityCases']) + len(cases['nativeQuantileCases'])
    receipt['passed'] = (receipt['passed'] and receipt['intervalBoundariesPassed'] == 15
        and receipt['intervalsPassed'] == receipt['concurrentIntervalsPassed'] == len(intervals) > 0)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')
    print(json.dumps({key: receipt[key] for key in ('probabilitiesPassed', 'quantilesPassed', 'boundariesPassed', 'concurrentPassed', 'intervalsPassed', 'intervalBoundariesPassed', 'concurrentIntervalsPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
