#!/usr/bin/env python3
"""Compile and exercise the actual Student interval C ABI with installed native libraries."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes as c
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import shutil
import struct
import time

from release_gate import source_fingerprint
from test_exact_geometry_reference import digest, run
from test_formula_context_reference import git_metadata
from test_inference_native import origins
from test_student_interval_reference import FIXTURE, cases
from version import ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/student-interval/NativeResults.json')
    args = parser.parse_args()
    prefix = args.native_prefix.resolve()
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
    library_path = output.parent / ('libStudentIntervalTests' + suffix)
    source = ROOT / 'Sources/CNativeMath/InferenceTails.cpp'
    header = ROOT / 'Sources/CNativeMath/include/AxiomInferenceTails.h'
    receipt = {'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD'),
        'sourceFingerprint': source_fingerprint(), 'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'startedAt': datetime.now(timezone.utc).isoformat(), 'system': platform.system(),
        'architecture': platform.machine(), 'sources': {str(p.relative_to(ROOT)): digest(p) for p in (source, header)},
        'fixtureSHA256': digest(FIXTURE), 'nativePrefix': str(prefix),
        'lockSHA256': digest(ROOT / 'ThirdParty/native-math.lock.json'),
        'buildReceiptPath': str(prefix / 'BuildReceipt.json'),
        'library': str(library_path), 'results': [], 'boundaries': [], 'concurrent': [],
        'verificationIssues': [], 'scope': 'Actual C ABI and loaded FLINT/MPFR images; no native UI or physical acceptance.'}

    def retain():
        output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')

    retain()
    try:
        build_receipt_path = prefix / 'BuildReceipt.json'
        receipt['buildReceiptSHA256'] = digest(build_receipt_path)
        installed = json.loads(build_receipt_path.read_text())
        receipt['dependencySources'] = installed['sources']
        receipt['upstreamTestScopes'] = installed.get('upstreamTestScopes', {})
        shutil.copyfile(build_receipt_path, output.parent / 'BuildReceipt.json')
        retain()
        compiler = shutil.which('clang++' if platform.system() == 'Darwin' else 'g++')
        if not compiler:
            raise ValueError('No native C++ compiler is available')
        receipt['compiler'] = run([compiler, '--version'])
        command = [compiler, '-std=c++17', '-O2', '-fPIC',
                   '-dynamiclib' if platform.system() == 'Darwin' else '-shared',
                   '-I', ROOT / 'Sources/CNativeMath/include', '-I', prefix / 'include', source,
                   '-L', prefix / 'lib', '-Wl,-rpath,' + str(prefix / 'lib'),
                   '-lflint', '-lmpfr', '-lgmp', '-o', library_path]
        receipt['build'] = run(command)
        retain()
        if receipt['build'].get('exitCode') != 0:
            raise ValueError('The actual interval ABI failed to compile; original compiler output is retained')
        receipt['librarySHA256'] = digest(library_path)
        library = c.CDLL(str(library_path))
        receipt['loadedImages'] = origins(library, prefix, suffix)
        installed_hashes = {str((prefix / item['path']).resolve()): item['sha256']
                            for item in installed['artifacts']}
        for image in receipt['loadedImages'].values():
            if installed_hashes.get(image['path']) != image['sha256']:
                raise ValueError('Loaded native image does not match the verified BuildReceipt')
        call = library.axiom_student_interval_binary64
        call.argtypes = [c.c_double] * 5 + [c.POINTER(c.c_double), c.POINTER(c.c_uint32)]
        call.restype = c.c_int
        fixed = [row for row in cases() if row['route'] == 'structured' and 'error' not in row['reference']]
        if len(fixed) != 36:
            raise ValueError('The original 36 finite interval references changed')

        def check(row):
            arguments = row['request']['arguments']
            values = (arguments['lower'], arguments['upper'], arguments['df'],
                      arguments['shift'], arguments['scale'])
            actual, bits = c.c_double(123), c.c_uint32(999)
            started = time.perf_counter()
            status = call(*values, c.byref(actual), c.byref(bits))
            expected = float.fromhex(row['reference']['binary64Hex'])
            allowed = (0,) if values[0] == values[1] else (128, 256, 512, 1024, 2048, 4096)
            return {'id': row['id'], 'request': arguments,
                    'expectedHex': expected.hex(), 'actualHex': actual.value.hex(),
                    'status': status, 'precision': bits.value,
                    'elapsedSeconds': time.perf_counter() - started,
                    'passed': status == 0 and bits.value in allowed
                              and struct.pack('>d', actual.value) == struct.pack('>d', expected)}

        for name in ('mpfr_get_emin', 'mpfr_get_emax', 'mpfr_get_default_prec'):
            getattr(library, name).restype = c.c_long
        library.mpfr_flags_save.restype = c.c_uint
        library.mpfr_flags_restore.argtypes = [c.c_uint, c.c_uint]

        def environment():
            return {'minimum': library.mpfr_get_emin(), 'maximum': library.mpfr_get_emax(),
                    'precision': library.mpfr_get_default_prec(), 'flags': library.mpfr_flags_save()}

        saved_flags = library.mpfr_flags_save()
        try:
            library.mpfr_clear_flags()
            library.mpfr_set_inexflag()
            receipt['environmentBefore'] = environment()
            for row in fixed:
                receipt['currentCase'] = row['id']
                retain()
                receipt['results'].append(check(row))
                retain()
            receipt.pop('currentCase', None)
            receipt['environmentAfter'] = environment()
            if receipt['environmentAfter'] != receipt['environmentBefore']:
                receipt['verificationIssues'].append('Native interval changed MPFR flags, default precision or exponent range')
        finally:
            library.mpfr_flags_restore(saved_flags, c.c_uint(-1).value)

        boundaries = [
            ('nan-lower', (math.nan, 1., 1., 0., 1.), 1),
            ('nan-upper', (0., math.nan, 1., 0., 1.), 1),
            ('infinite-lower', (-math.inf, 1., 1., 0., 1.), 1),
            ('infinite-upper', (0., math.inf, 1., 0., 1.), 1),
            ('nan-degrees', (0., 1., math.nan, 0., 1.), 1),
            ('infinite-degrees', (0., 1., math.inf, 0., 1.), 1),
            ('zero-degrees', (0., 1., 0., 0., 1.), 2),
            ('negative-degrees', (0., 1., -1., 0., 1.), 2),
            ('zero-scale', (0., 1., 1., 0., 0.), 2),
            ('negative-scale', (0., 1., 1., 0., -1.), 2),
            ('infinite-scale', (0., 1., 1., 0., math.inf), 1),
            ('nan-location', (0., 1., 1., math.nan, 1.), 1),
            ('reversed', (1., 0., 1., 0., 1.), 2),
            ('invalid-empty', (1., 1., 0., 0., 1.), 2),
            ('signed-zero-empty', (-0., 0., 1., 0., 1.), 0),
            ('null-value', (0., 1., 1., 0., 1.), 1),
            ('null-precision', (0., 1., 1., 0., 1.), 1),
        ]
        for name, values, expected in boundaries:
            actual, bits = c.c_double(123), c.c_uint32(999)
            status = call(*values, None if name == 'null-value' else c.byref(actual),
                          None if name == 'null-precision' else c.byref(bits))
            receipt['boundaries'].append({'id': name, 'argumentsHex': [v.hex() for v in values],
                'status': status, 'expectedStatus': expected, 'actualHex': actual.value.hex(),
                'precision': bits.value, 'passed': status == expected
                    and (name == 'null-value' or actual.value.hex() == '0x0.0p+0')
                    and (name == 'null-precision' or bits.value == 0)})
        retain()
        with ThreadPoolExecutor(max_workers=4) as pool:
            receipt['concurrent'] = list(pool.map(check, fixed))
        if digest(library_path) != receipt['librarySHA256'] or digest(FIXTURE) != receipt['fixtureSHA256']:
            receipt['verificationIssues'].append('The loaded test library or original references changed')
        if source_fingerprint() != receipt['sourceFingerprint']:
            receipt['verificationIssues'].append('Product source changed during native verification')
    except (ValueError, KeyError, RuntimeError, OSError, AttributeError) as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    receipt['passed'] = not receipt['verificationIssues'] and all(
        len(receipt[key]) == count and all(row['passed'] for row in receipt[key])
        for key, count in (('results', 36), ('boundaries', 17), ('concurrent', 36)))
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    retain()
    print(json.dumps({'passed': receipt['passed'], 'verificationIssues': receipt['verificationIssues'],
                      **{key: sum(row['passed'] for row in receipt[key])
                         for key in ('results', 'boundaries', 'concurrent')}}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
