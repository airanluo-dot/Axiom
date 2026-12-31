#!/usr/bin/env python3
"""Verify the actual complex-inverse C ABI and loaded locked FLINT/MPFR/GMP."""
import argparse
import ctypes
from datetime import datetime, timezone
from fractions import Fraction as Q
import hashlib
import json
import math
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from release_gate import source_fingerprint
from test_complex_matrix_inverse_reference import FIXTURE, reference_inverse, source_matrix
from test_formula_context_reference import git_metadata
from version import ROOT

if hasattr(sys, 'set_int_max_str_digits'):
    sys.set_int_max_str_digits(0)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-inverse-native')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents:
        parser.error('Verification may not write into the native dependency installation')
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / path for path in [
        'Sources/CNativeMath/ComplexMatrixInverse.cpp',
        'Sources/CNativeMath/RationalProjection.cpp',
        'Sources/CNativeMath/NativeStatus.cpp',
        'Sources/CNativeMath/include/AxiomComplexMatrixInverse.h',
        'Sources/CNativeMath/include/AxiomRationalProjection.h',
        'Sources/CNativeMath/include/AxiomNativeStatus.h']]
    result = dict(schemaVersion=1, startedAt=datetime.now(timezone.utc).isoformat(),
                  sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  system=platform.system(), architecture=platform.machine(),
                  sources={str(p.relative_to(ROOT)): digest(p) for p in sources},
                  nativePrefix=str(prefix), nativeLibrarySHA256={}, results=[], verificationIssues=[],
                  scope='Actual product C ABI, fixed rational references, loaded locked symbols and failure contracts. '
                        'Not native App/UI or complete matrix acceptance.')
    library = output / ('libAxiomComplexMatrixInverse.dylib' if platform.system() == 'Darwin' else 'libAxiomComplexMatrixInverse.so')
    try:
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
        if built.returncode:
            raise RuntimeError('The actual complex-matrix/projection bridge failed to compile')
        result['binarySHA256'] = digest(library)
        listing = subprocess.run(['otool', '-L', str(library)] if platform.system() == 'Darwin'
                                 else ['ldd', str(library)], capture_output=True, text=True, timeout=30)
        result['linkedLibraries'] = dict(exitCode=listing.returncode, stdout=listing.stdout, stderr=listing.stderr)
        if listing.returncode:
            raise RuntimeError('Cannot inspect the actual linked libraries')
        native = ctypes.CDLL(str(library))
        class SymbolOrigin(ctypes.Structure):
            _fields_ = [('path', ctypes.c_char_p), ('base', ctypes.c_void_p),
                        ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]
        dladdr = ctypes.CDLL(None).dladdr
        dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(SymbolOrigin)]
        dladdr.restype = ctypes.c_int
        result['loadedNativeSymbols'] = {}
        for name, dependency in [('fmpq_mat_inv', 'flint'), ('fmpq_mat_mul', 'flint'),
                                 ('__gmpq_set_str', 'gmp'), ('mpfr_get_version', 'mpfr')]:
            origin = SymbolOrigin()
            if not dladdr(ctypes.cast(getattr(native, name), ctypes.c_void_p), ctypes.byref(origin)) or not origin.path:
                raise RuntimeError('Cannot identify loaded symbol ' + name)
            actual = Path(origin.path.decode()).resolve()
            result['loadedNativeSymbols'][name] = dict(path=str(actual), sha256=digest(actual))
            if actual != libraries[dependency]:
                raise RuntimeError('A loaded mathematical symbol escaped the locked installation: ' + name)
        backend = native.axiom_complex_matrix_inverse_backend_version
        backend.restype = ctypes.c_char_p
        result['backendVersion'] = backend().decode()
        lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
        expected_version = next(x['version'] for x in lock['libraries'] if x['name'] == 'flint')
        if result['backendVersion'] != expected_version:
            raise RuntimeError('Actual FLINT version differs from the repository lock')
        call = native.axiom_complex_matrix_inverse
        pointer = ctypes.POINTER(ctypes.c_double)
        call.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.c_size_t, ctypes.c_double,
                         ctypes.POINTER(pointer), ctypes.POINTER(ctypes.c_size_t)]
        call.restype = ctypes.c_int
        release = native.axiom_native_free
        release.argtypes = [ctypes.c_void_p]
        release.restype = None

        def record(identifier, data, dimension, expected_status, reference, target=None,
                   tolerance=1e-12, declared_length=None, null_output=False, null_count=False):
            raw = data.encode() if isinstance(data, str) else data
            length = declared_length if declared_length is not None else len(raw) if raw is not None else 1
            answer, count = pointer(), ctypes.c_size_t(123)
            status = call(raw, length, dimension, tolerance,
                          None if null_output else ctypes.byref(answer), None if null_count else ctypes.byref(count))
            values = None
            passed = status == expected_status
            if status == 0:
                passed = passed and bool(answer) and count.value == 2 * dimension * dimension
                if bool(answer) and not null_count and count.value == 2 * dimension * dimension:
                    values = [answer[index] for index in range(count.value)]
                if target is None or values is None:
                    passed = False
                else:
                    wanted = [float(component) for row in target for cell in row for component in cell]
                    passed = passed and values == wanted and all(math.isfinite(x) for x in values)
                    passed = passed and all((got == 0) == (exact == 0)
                        for got, exact in zip(values, [c for row in target for cell in row for c in cell]))
            else:
                passed = passed and not bool(answer) and (null_count or count.value == 0)
            if answer:
                release(answer)
            entry = dict(id=identifier, dimension=dimension, declaredLength=length,
                         tolerance=tolerance if math.isfinite(tolerance) else repr(tolerance),
                         expectedStatus=expected_status, status=status, outputCount=None if null_count else count.value,
                         output=values, reference=reference, passed=passed)
            if raw is not None:
                entry['inputBytes'] = len(raw)
                entry['inputSHA256'] = hashlib.sha256(raw).hexdigest()
                if len(raw) <= 120000:
                    entry['input'] = raw.decode('ascii', errors='backslashreplace')
                else:
                    destination = output / ('input-' + identifier + '.txt')
                    destination.write_bytes(raw)
                    entry['inputFile'] = destination.name
            else:
                entry['input'] = None
            result['results'].append(entry)

        fixed = json.loads(FIXTURE.read_text())['cases']
        for case in fixed[:14]:
            matrix = source_matrix(case)
            data = ';'.join(str(component) for row in matrix for cell in row for component in cell)
            record(case['id'], data, len(matrix), 0, case['reference'], reference_inverse(case))
        big = 10**5000
        q = Q(big + 1, big + 3)
        long_case = dict(sourceValues=[[[str(q), '0'], ['0', '1']], [['0', '1'], ['1', '0']]],
                         sourceArithmetic='exact-rational-components', expected=dict(power=1))
        data = ';'.join(str(component) for row in source_matrix(long_case) for cell in row for component in cell)
        record('large-exact-ratio', data, 2, 0, 'Original exact ratios exceed 4096 bytes but stay in the ordinary magnitude budget.',
               reference_inverse(long_case))
        record('exact-inverse-at-strict-tolerance', '0;0;0;1;0;1;0;0', 2, 0,
               'The exchange inverse is exact even at a tolerance of 1e-300.',
               [[(Q(0), Q(0)), (Q(0), Q(-1))], [(Q(0), Q(-1)), (Q(0), Q(0))]], tolerance=1e-300)
        record('rounded-residual-limit', '1/3;0;0;1;0;1;2/3;0', 2, 4,
               'Binary64 cannot represent the inverse fractions with denominator 11 exactly; this requested residual is unattainable.',
               tolerance=1e-20)

        invalid = [
            ('null-input', None, 1, 1), ('empty-input', '', 1, 1), ('zero-dimension', '1;0', 0, 1),
            ('public-dimension-limit', '1;0', 1025, 3), ('missing-component', '1', 1, 1),
            ('trailing-separator', '1;0;', 1, 1), ('empty-component', '1;;0', 1, 1),
            ('embedded-null', b'1\x00;0', 1, 1), ('plus-sign', '+1;0', 1, 1),
            ('zero-denominator', '1/0;0', 1, 2), ('negative-denominator', '1/-2;0', 1, 1),
            ('nonfinite-token', 'nan;0', 1, 1), ('integer-digit-limit', '1' * 100001 + ';0', 1, 3),
            ('zero-scalar', '0;0', 1, 2), ('singular-complex-matrix', '1;0;0;1;0;1;-1;0', 2, 2),
            ('final-overflow', '0;' + str(Q.from_float(1e-320)), 1, 7),
            ('final-component-underflow', str(Q.from_float(1e308)) + ';1', 1, 7),
        ]
        for identifier, data, dimension, status in invalid:
            record(identifier, data, dimension, status, 'Declared syntax, dimension, singularity or final range contract.')
        record('encoded-byte-limit', b'1', 1, 3, 'Byte limit is rejected before the input buffer is read.',
               declared_length=64*1024*1024+1)
        record('aggregate-coefficient-bits', ';'.join(['1' + '0'*99999] * 72), 6, 3,
               'Total canonical input numerator/denominator bits exceed 2^24.')
        dense = ';'.join(component for row in range(96) for column in range(96)
                         for component in (('1', '0') if row == column else ('0', '1')))
        record('expanded-dense-work', dense, 96, 3,
               'The generic expanded 2n work estimate exceeds five million, while the original dimension is legal.')
        for identifier, tolerance in [('zero-tolerance', 0.0), ('unit-tolerance', 1.0), ('nan-tolerance', math.nan)]:
            record(identifier, '0;1', 1, 1, 'Tolerance must be finite and strictly between zero and one.', tolerance=tolerance)
        record('null-output', '0;1', 1, 1, 'An output pointer is mandatory.', null_output=True)
        record('null-count', '0;1', 1, 1, 'An output count pointer is mandatory.', null_count=True)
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
        result['passed'] = not result['verificationIssues'] and result['caseCount'] == 42 and result['passedCount'] == 42
        result['finishedAt'] = datetime.now(timezone.utc).isoformat()
        (output / 'Results.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: result[key] for key in ('caseCount', 'passedCount', 'verificationIssues', 'passed')}))
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
