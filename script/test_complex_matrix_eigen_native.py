#!/usr/bin/env python3
"""Verify the actual FLINT complex algebraic eigenspectrum ABI and failure ownership."""
import argparse
import ctypes
from datetime import datetime, timezone
from fractions import Fraction as Q
from concurrent.futures import ThreadPoolExecutor
import copy
import math
import hashlib
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from release_gate import source_fingerprint
from test_complex_matrix_eigen_reference import FIXTURE, check, preflight, require
from test_complex_matrix_inverse_reference import divide, product
from test_formula_context_reference import git_metadata
from version import ROOT

if hasattr(sys, 'set_int_max_str_digits'):
    sys.set_int_max_str_digits(0)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def encoded(case):
    return ';'.join(str(Q(component)) for row in case['sourceValues'] for pair in row for component in pair)


def typed(real, imaginary):
    return {'complex': {'_0': {'real': real, 'imaginary': imaginary}}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-eigen-native')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents:
        parser.error('Verification may not write into the native dependency installation')
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / path for path in [
        'Sources/CNativeMath/ComplexMatrixEigen.cpp',
        'Sources/CNativeMath/RationalProjection.cpp', 'Sources/CNativeMath/NativeStatus.cpp',
        'Sources/CNativeMath/include/AxiomComplexMatrixEigen.h',
        'Sources/CNativeMath/include/AxiomRationalProjection.h',
        'Sources/CNativeMath/include/AxiomNativeStatus.h']]
    result = dict(schemaVersion=1, startedAt=datetime.now(timezone.utc).isoformat(),
                  sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  system=platform.system(), architecture=platform.machine(),
                  sources={str(p.relative_to(ROOT)): digest(p) for p in sources},
                  nativePrefix=str(prefix), nativeLibrarySHA256={}, results=[], verificationIssues=[],
                  symbols=['gr_mat_eigenvalues', 'gr_mat_nullspace', 'gr_mat_rank', 'qqbar_get_acb'],
                  scope='Actual product FLINT complex algebraic C ABI, independent fixed characteristic identities, '
                        'final projection, loaded symbols and failure ownership. No UI/native-app acceptance claim.')
    library = output / ('libAxiomComplexMatrixEigen.dylib' if platform.system() == 'Darwin' else 'libAxiomComplexMatrixEigen.so')
    try:
        cases = json.loads(FIXTURE.read_text())['cases']
        result['referencePreflight'] = preflight(cases)
        result['fixtureSHA256'] = digest(FIXTURE)
        suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
        libraries = {name: (prefix / 'lib' / ('lib' + name + suffix)).resolve()
                     for name in ('flint', 'gmp', 'mpfr')}
        result['nativeLibrarySHA256'] = {str(p): digest(p) for p in libraries.values()}
        command = [shutil.which('c++') or 'c++', '-std=c++17', '-Wall', '-Wextra', '-Werror', '-O2', '-fPIC',
                   '-dynamiclib' if platform.system() == 'Darwin' else '-shared',
                   *map(str, sources[:3]), '-I' + str(ROOT / 'Sources/CNativeMath/include'),
                   '-I' + str(prefix / 'include'), '-L' + str(prefix / 'lib'),
                   '-Wl,-rpath,' + str(prefix / 'lib'), '-lflint', '-lmpfr', '-lgmp', '-o', str(library)]
        if platform.system() == 'Darwin':
            command[1:1] = ['-arch', 'arm64', '-mmacosx-version-min=27.0']
        built = subprocess.run(command, capture_output=True, text=True, timeout=180)
        result['compiler'] = dict(argv=command, exitCode=built.returncode, stdout=built.stdout, stderr=built.stderr)
        require(built.returncode == 0, 'The actual complex algebraic bridge failed to compile')
        result['binarySHA256'] = digest(library)
        listing = subprocess.run(['otool', '-L', str(library)] if platform.system() == 'Darwin'
                                 else ['ldd', str(library)], capture_output=True, text=True, timeout=30)
        result['linkedLibraries'] = dict(exitCode=listing.returncode, stdout=listing.stdout, stderr=listing.stderr)
        require(listing.returncode == 0, 'Cannot inspect the actual linked native libraries')
        native = ctypes.CDLL(str(library))

        class SymbolOrigin(ctypes.Structure):
            _fields_ = [('path', ctypes.c_char_p), ('base', ctypes.c_void_p),
                        ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]
        dladdr = ctypes.CDLL(None).dladdr
        dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(SymbolOrigin)]
        dladdr.restype = ctypes.c_int
        result['loadedNativeSymbols'] = {}
        for name, dependency in [(name, 'flint') for name in result['symbols']] + [
                ('gr_ctx_init_complex_qqbar', 'flint'), ('__gmpq_set_str', 'gmp'), ('mpfr_get_d', 'mpfr')]:
            origin = SymbolOrigin()
            require(dladdr(ctypes.cast(getattr(native, name), ctypes.c_void_p), ctypes.byref(origin)) and origin.path,
                    'Cannot identify actual loaded symbol ' + name)
            actual = Path(origin.path.decode()).resolve()
            result['loadedNativeSymbols'][name] = dict(path=str(actual), sha256=digest(actual))
            require(actual == libraries[dependency], 'A loaded mathematical symbol escaped the locked installation: ' + name)
        backend_version = native.axiom_complex_matrix_eigen_flint_version
        backend_version.argtypes, backend_version.restype = [], ctypes.c_char_p
        result['backendVersion'] = backend_version().decode()
        lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
        expected_version = next(x['version'] for x in lock['libraries'] if x['name'] == 'flint')
        require(result['backendVersion'] == expected_version, 'Actual FLINT version differs from the lock')
        call = native.axiom_complex_matrix_eigen
        call.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.c_size_t, ctypes.c_int32, ctypes.c_double,
                         ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_size_t),
                         ctypes.POINTER(ctypes.c_int32), ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_int32)]
        call.restype = ctypes.c_int
        release = native.axiom_native_free
        release.argtypes, release.restype = [ctypes.c_void_p], None

        def record(identifier, data, dimension, vectors, tolerance, expected_status, case=None,
                   declared_length=None, null_parameter=None):
            raw = data.encode() if isinstance(data, str) else data
            length = declared_length if declared_length is not None else len(raw) if raw is not None else 1
            answer, count = ctypes.c_void_p(1), ctypes.c_size_t(123)
            geometric, precision, stage = ctypes.c_int32(99), ctypes.c_uint32(123), ctypes.c_int32(123)
            pointers = [None if null_parameter == index else ctypes.byref(value)
                        for index, value in enumerate((answer, count, geometric, precision, stage))]
            status = call(raw, length, dimension, vectors, tolerance, *pointers)
            issues, numbers = [], None
            try:
                require(status == expected_status, 'Status ' + str(status) + ' != expected ' + str(expected_status))
                if status == 0:
                    wanted = 2*dimension + (2*dimension*dimension if vectors else 0)
                    require(answer.value not in (None, 1) and count.value == wanted and stage.value == 0,
                            'Successful C output has invalid ownership, shape or stage')
                    require(precision.value <= 32768, 'Projection exceeded its declared bounded precision')
                    numbers = list(ctypes.cast(answer, ctypes.POINTER(ctypes.c_double))[:count.value])
                    require(all(math.isfinite(value) for value in numbers), 'C emitted a nonfinite component')
                    require(case is not None, 'A native success lacks its independent mathematical reference')
                    n = dimension
                    if vectors:
                        require(geometric.value == case['geometricDimension'], 'Exact native geometric dimension changed')
                        columns = []
                        for column in range(n):
                            rows = [[typed(*numbers[2*n + 2*(row*n+column):2*n + 2*(row*n+column)+2])]
                                    for row in range(n)]
                            columns.append({'matrix': {'_0': {'values': rows}}})
                        value = {'list': {'_0': columns}}
                    else:
                        require(geometric.value == -1, 'Unrequested vectors were evaluated')
                        value = {'list': {'_0': [typed(*numbers[2*k:2*k+2]) for k in range(n)]}}
                    check(case, dict(value=value, exact=False, arithmetic='binary64-real-or-complex',
                                     text='Actual C ABI output adapted for the fixed numerical validator'), None)
                else:
                    if null_parameter != 0:
                        require(answer.value is None, 'A failing native call published output')
                    if null_parameter != 1:
                        require(count.value == 0, 'A failing native call published an output count')
                    if null_parameter != 2:
                        require(geometric.value == -1, 'A failing native call published an eigenspace dimension')
            except Exception as failure:
                issues.append(type(failure).__name__ + ': ' + str(failure))
            finally:
                if answer.value not in (None, 1):
                    release(answer)
            return dict(id=identifier, passed=not issues, issues=issues, expectedStatus=expected_status,
                        status=status, dimension=dimension, vectors=vectors, tolerance=repr(tolerance),
                        input=raw.decode('ascii', errors='backslashreplace') if raw is not None else None,
                        declaredLength=length, nullParameter=null_parameter, outputCount=count.value,
                        geometricDimension=geometric.value, workingPrecision=precision.value,
                        failureStage=stage.value, output=numbers)

        selected = [case for case in cases[:44] if not case['id'].startswith(('wide-exact-diagonal-', 'scalar-negative-real-zero-'))]
        require(len(selected) == 40, 'The 40 fixed native mathematical inputs changed')
        status_codes = {'unsupported_operation': 7, 'non_convergence': 4}
        def mathematical(case):
            expected_status = status_codes[case['expected']['code']] if case['expected']['kind'] == 'error' else 0
            return record(case['id'], encoded(case), len(case['sourceValues']),
                          int(case['request']['arguments']['op'] == 'eigenvectors'),
                          case['request']['arguments'].get('tolerance', 1e-12), expected_status, case=case)
        # The first library context construction is actually shared by multiple
        # simultaneous calls; no speculative callback or product result is mocked.
        with ThreadPoolExecutor(max_workers=4) as pool:
            result['results'] += list(pool.map(mathematical, selected[:4]))
        result['results'] += [mathematical(case) for case in selected[4:]]
        invalid = [
            ('zero-dimension', '0;1', 0, 0, 1e-12, 1),
            ('dense-dimension-budget', '0;1', 5, 0, 1e-12, 3),
            ('null-input', None, 1, 0, 1e-12, 1),
            ('empty-input', '', 1, 0, 1e-12, 1),
            ('wrong-component-count', '1', 1, 0, 1e-12, 1),
            ('trailing-separator', '0;1;', 1, 0, 1e-12, 1),
            ('plus-sign', '+1;0', 1, 0, 1e-12, 1),
            ('embedded-null', b'1\x00;0', 1, 0, 1e-12, 1),
            ('zero-denominator', '1/0;1', 1, 0, 1e-12, 2),
            ('negative-denominator', '1/-2;1', 1, 0, 1e-12, 1),
            ('invalid-vector-flag', '0;1', 1, 2, 1e-12, 1),
            ('zero-tolerance', '0;1', 1, 0, 0.0, 1),
            ('one-tolerance', '0;1', 1, 0, 1.0, 1),
            ('nan-tolerance', '0;1', 1, 0, math.nan, 1),
            ('infinite-tolerance', '0;1', 1, 0, math.inf, 1),
            ('decimal-digit-budget', '1'*100001+';0', 1, 0, 1e-12, 3),
            ('input-bit-height-budget', str(2**131073)+';1', 1, 0, 1e-12, 3),
        ]
        result['results'] += [record(*item) for item in invalid]
        result['results'].append(record('input-byte-budget', b'0', 1, 0, 1e-12, 3, declared_length=4_194_305))
        for index, label in enumerate(('output', 'count', 'geometric-dimension', 'precision', 'stage')):
            result['results'].append(record('null-'+label, '0;1', 1, 0, 1e-12, 1, null_parameter=index))
        save_flags = native.mpfr_flags_save
        save_flags.argtypes, save_flags.restype = [], ctypes.c_uint
        set_flags = native.mpfr_flags_set
        set_flags.argtypes, set_flags.restype = [ctypes.c_uint], None
        restore_flags = native.mpfr_flags_restore
        restore_flags.argtypes, restore_flags.restype = [ctypes.c_uint, ctypes.c_uint], None
        original_flags = save_flags()
        try:
            set_flags(1)
            before = save_flags()
            case = next(case for case in selected if case['id'] == 'hermitian-irrational-eigenvalues')
            item = mathematical(case)
            item['id'] = 'projection-preserves-caller-mpfr-flags'
            item['flagsBefore'], item['flagsAfter'] = before, save_flags()
            if before != item['flagsAfter']:
                item['issues'].append('Projection changed the caller MPFR exception flags')
                item['passed'] = False
            result['results'].append(item)
        finally:
            restore_flags(original_flags, 63)
    except Exception as failure:
        result['verificationIssues'].append(type(failure).__name__ + ': ' + str(failure))
    finally:
        result['sourcesAfter'] = {str(p.relative_to(ROOT)): digest(p) for p in sources}
        result['nativeLibrarySHA256After'] = {p: digest(Path(p)) for p in result['nativeLibrarySHA256']}
        result['sourceFingerprintAfter'] = source_fingerprint()
        if (result['sourcesAfter'] != result['sources'] or
                result['nativeLibrarySHA256After'] != result['nativeLibrarySHA256'] or
                result['sourceFingerprintAfter'] != result['sourceFingerprint']):
            result['verificationIssues'].append('Source or loaded native installation changed during validation')
        result['caseCount'] = len(result['results'])
        result['passedCount'] = sum(row['passed'] for row in result['results'])
        result['passed'] = not result['verificationIssues'] and result['caseCount'] == 64 and result['passedCount'] == 64
        result['finishedAt'] = datetime.now(timezone.utc).isoformat()
        (output / 'Results.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: result[key] for key in ('caseCount', 'passedCount', 'verificationIssues', 'passed')}))
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
