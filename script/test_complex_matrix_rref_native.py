#!/usr/bin/env python3
"""Verify the actual FLINT Gaussian RREF ABI, exact results and failure ownership."""
import argparse
import ctypes
from datetime import datetime, timezone
from fractions import Fraction as Q
import hashlib
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from release_gate import source_fingerprint
from test_complex_matrix_rref_reference import ZERO, ONE, reference_rref, require
from test_complex_matrix_inverse_reference import divide, product
from test_formula_context_reference import git_metadata
from version import ROOT

if hasattr(sys, 'set_int_max_str_digits'):
    sys.set_int_max_str_digits(0)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def encoded(matrix):
    return ';'.join(str(component) for row in matrix for value in row for component in value)


def independent(matrix):
    case = dict(sourceArithmetic='exact-rational-components',
                sourceValues=[[[str(x), str(y)] for x, y in row] for row in matrix])
    return reference_rref(case)


def verify_output(text, matrix, target, pivots):
    tokens = text.split(';')
    numbers = [int(token) for token in tokens]
    require(all(str(number) == token for number, token in zip(numbers, tokens)),
            'The native ABI emitted a noncanonical integer')
    m, n = len(matrix), len(matrix[0])
    require(len(tokens) == 3 + 2 * m * n and numbers[0] == len(pivots),
            'The native ABI emitted the wrong shape or exact rank')
    denominator = (Q(numbers[1]), Q(numbers[2]))
    require(denominator != ZERO, 'The native RREF denominator is zero')
    reduced = [[divide((Q(numbers[3 + 2*(i*n+j)]), Q(numbers[4 + 2*(i*n+j)])), denominator)
                for j in range(n)] for i in range(m)]
    require(reduced == target, 'The native RREF differs from the independent exact result')
    for i, pivot in enumerate(pivots):
        require(reduced[i][pivot] == ONE and all(value == ZERO for value in reduced[i][:pivot]),
                'The native leading pivot is not canonical')
        require(all(reduced[j][pivot] == (ONE if i == j else ZERO) for j in range(m)),
                'The native pivot column is not reduced')
    require(all(value == ZERO for row in reduced[len(pivots):] for value in row),
            'The native trailing rows are not zero')
    coefficients = [[row[j] for j in pivots] for row in matrix]
    reconstructed = product(coefficients, reduced[:len(pivots)]) if pivots else [[ZERO for _ in range(n)] for _ in range(m)]
    require(reconstructed == matrix, 'Exact reconstruction from original pivot columns failed')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-rref-native')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents:
        parser.error('Verification may not write into the native dependency installation')
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / path for path in [
        'Sources/CNativeMath/GaussianMatrix.cpp', 'Sources/CNativeMath/NativeStatus.cpp',
        'Sources/CNativeMath/include/AxiomGaussianMatrix.h', 'Sources/CNativeMath/include/AxiomNativeStatus.h']]
    result = dict(schemaVersion=1, startedAt=datetime.now(timezone.utc).isoformat(),
                  sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  system=platform.system(), architecture=platform.machine(),
                  sources={str(p.relative_to(ROOT)): digest(p) for p in sources},
                  nativePrefix=str(prefix), nativeLibrarySHA256={}, results=[], verificationIssues=[],
                  symbol='gr_mat_rref_den_fflu',
                  scope='Actual product Gaussian RREF C ABI, independent exact references, locked symbols and failure ownership. '
                        'No Swift/UI or complete matrix acceptance claim.')
    library = output / ('libAxiomComplexMatrixRREF.dylib' if platform.system() == 'Darwin' else 'libAxiomComplexMatrixRREF.so')
    try:
        suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
        libraries = {name: (prefix / 'lib' / ('lib' + name + suffix)).resolve()
                     for name in ('flint', 'gmp', 'mpfr')}
        result['nativeLibrarySHA256'] = {str(p): digest(p) for p in libraries.values()}
        command = [shutil.which('c++') or 'c++', '-std=c++17', '-Wall', '-Wextra', '-Werror', '-O2', '-fPIC',
                   '-dynamiclib' if platform.system() == 'Darwin' else '-shared',
                   *map(str, sources[:2]), '-I' + str(ROOT / 'Sources/CNativeMath/include'),
                   '-I' + str(prefix / 'include'), '-L' + str(prefix / 'lib'),
                   '-Wl,-rpath,' + str(prefix / 'lib'), '-lflint', '-lmpfr', '-lgmp', '-o', str(library)]
        if platform.system() == 'Darwin':
            command[1:1] = ['-arch', 'arm64', '-mmacosx-version-min=27.0']
        built = subprocess.run(command, capture_output=True, text=True, timeout=180)
        result['compiler'] = dict(argv=command, exitCode=built.returncode, stdout=built.stdout, stderr=built.stderr)
        if built.returncode:
            raise RuntimeError('The actual Gaussian RREF bridge failed to compile')
        result['binarySHA256'] = digest(library)
        listing = subprocess.run(['otool', '-L', str(library)] if platform.system() == 'Darwin'
                                 else ['ldd', str(library)], capture_output=True, text=True, timeout=30)
        result['linkedLibraries'] = dict(exitCode=listing.returncode, stdout=listing.stdout, stderr=listing.stderr)
        if listing.returncode:
            raise RuntimeError('Cannot inspect the actual linked native libraries')
        native = ctypes.CDLL(str(library))

        class SymbolOrigin(ctypes.Structure):
            _fields_ = [('path', ctypes.c_char_p), ('base', ctypes.c_void_p),
                        ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]

        dladdr = ctypes.CDLL(None).dladdr
        dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(SymbolOrigin)]
        dladdr.restype = ctypes.c_int
        result['loadedNativeSymbols'] = {}
        for name, dependency in [('gr_mat_rref_den_fflu', 'flint'), ('gr_mat_rank_fflu', 'flint'),
                                 ('gr_mat_mul', 'flint'), ('__gmpz_set_str', 'gmp'), ('mpfr_get_version', 'mpfr')]:
            origin = SymbolOrigin()
            if not dladdr(ctypes.cast(getattr(native, name), ctypes.c_void_p), ctypes.byref(origin)) or not origin.path:
                raise RuntimeError('Cannot identify loaded symbol ' + name)
            actual = Path(origin.path.decode()).resolve()
            result['loadedNativeSymbols'][name] = dict(path=str(actual), sha256=digest(actual))
            if actual != libraries[dependency]:
                raise RuntimeError('A loaded mathematical symbol escaped the locked installation: ' + name)
        # FLINT 3.6.0 declares extern char flint_version[], not a char pointer.
        version_address = ctypes.addressof(ctypes.c_char.in_dll(native, 'flint_version'))
        result['backendVersion'] = ctypes.string_at(version_address).decode()
        lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
        expected_version = next(x['version'] for x in lock['libraries'] if x['name'] == 'flint')
        if result['backendVersion'] != expected_version:
            raise RuntimeError('Actual FLINT version differs from the repository lock')
        call = native.axiom_gaussian_integer_rref
        call.argtypes = [ctypes.c_size_t, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_size_t,
                         ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_size_t)]
        call.restype = ctypes.c_int
        release = native.axiom_native_free
        release.argtypes = [ctypes.c_void_p]
        release.restype = None

        def record(identifier, data, rows, columns, expected_status, reference,
                   matrix=None, target=None, pivots=None, declared_length=None,
                   null_output=False, null_length=False):
            raw = data.encode() if isinstance(data, str) else data
            length = declared_length if declared_length is not None else len(raw) if raw is not None else 1
            answer, count = ctypes.c_void_p(1), ctypes.c_size_t(123)
            status = call(rows, columns, raw, length, None if null_output else ctypes.byref(answer),
                          None if null_length else ctypes.byref(count))
            text, issues = None, []
            passed = status == expected_status
            try:
                if status == 0:
                    require(not null_output and not null_length and answer.value not in (None, 1)
                            and 0 < count.value <= 16_777_216, 'Missing or oversized native output')
                    buffer = ctypes.string_at(answer, count.value + 1)
                    require(buffer[-1] == 0, 'The owned native string is not terminated')
                    text = buffer[:-1].decode('ascii')
                    require(matrix is not None, 'Successful ABI check lacks an independent input')
                    if target is None:
                        target, pivots = independent(matrix)
                    verify_output(text, matrix, target, pivots)
                else:
                    require((null_output or answer.value is None) and (null_length or count.value == 0),
                            'Failure published output or retained a stale output count')
            except Exception as failure:
                issues.append(type(failure).__name__ + ': ' + str(failure))
                passed = False
            finally:
                if answer.value not in (None, 1):
                    release(answer)
            if status != expected_status:
                issues.append('Status ' + str(status) + ' differs from expected ' + str(expected_status))
            entry = dict(id=identifier, rows=rows, columns=columns, declaredLength=length,
                         expectedStatus=expected_status, status=status, outputLength=None if null_length else count.value,
                         output=text, reference=reference, verificationIssues=issues, passed=passed)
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

        i = (Q(0), Q(1))
        integer = lambda value: (Q(value), Q(0))
        minus_one = integer(-1)
        small = [
            ('all-zero-rectangle', [[ZERO, ZERO, ZERO], [ZERO, ZERO, ZERO]]),
            ('rank-deficient-rectangle', [[i, ONE, ZERO], [minus_one, i, ZERO]]),
            ('row-permuted-dependent', [[minus_one, i, ZERO], [i, ONE, ZERO]]),
            ('full-rank-square', [[ONE, i], [i, ONE]]),
            ('leading-zero-column-and-rows', [[ZERO, ZERO, ZERO], [ZERO, i, ONE], [ZERO, ZERO, ZERO]]),
            ('nonreal-common-denominator', [[(Q(3), Q(4)), ONE]]),
            ('tall-two-pivot-space', [[ONE, i, ZERO, ONE], [i, minus_one, ZERO, i], [ZERO, ZERO, i, integer(2)]]),
        ]
        for identifier, matrix in small:
            record(identifier, encoded(matrix), len(matrix), len(matrix[0]), 0,
                   'Independent exact Fraction RREF and original pivot-column reconstruction.', matrix=matrix)
        big = 10**5000
        matrix = [[i, integer(big-1)], [minus_one, (Q(0), Q(big+1))]]
        record('wide-integer-components-keep-rank', encoded(matrix), 2, 2, 0,
               'The exact determinant is -2 although each long coefficient has 5001 digits.', matrix=matrix)
        matrix = [[i] for _ in range(1024)]
        target = [[ONE]] + [[ZERO] for _ in range(1023)]
        record('public-1024-row-thin-matrix', encoded(matrix), 1024, 1, 0,
               'One nonzero column has rank one and normalized top pivot, throughout the public row limit.',
               matrix=matrix, target=target, pivots=[0])
        matrix = [[i] + [ZERO for _ in range(1023)]]
        target = [[ONE] + [ZERO for _ in range(1023)]]
        record('public-1024-column-thin-matrix', encoded(matrix), 1, 1024, 0,
               'One nonzero row retains all 1024 columns and its exact first pivot.',
               matrix=matrix, target=target, pivots=[0])
        record('canonical-algebraic-zero', '-0;1', 1, 1, 0,
               'Signed textual zero does not alter the Gaussian exact RREF.', matrix=[[i]])

        invalid = [
            ('zero-rows', '0;1', 0, 1, 1), ('zero-columns', '0;1', 1, 0, 1),
            ('public-dimension-limit', '0;1', 1025, 1, 3),
            ('generic-dense-work-limit', '0;1', 86, 86, 3),
            ('null-input', None, 1, 1, 1), ('empty-input', '', 1, 1, 1),
            ('wrong-component-count', '1', 1, 1, 1),
            ('plus-sign', '+1;0', 1, 1, 1),
            ('embedded-null-token', b'1\x00;0', 1, 1, 1),
            ('integer-digit-limit', '1' * 100001 + ';0', 1, 1, 3),
        ]
        for identifier, data, rows, columns, status in invalid:
            record(identifier, data, rows, columns, status, 'Declared syntax, dimension or finite resource contract.')
        record('null-output', '0;1', 1, 1, 1, 'An output pointer is mandatory.', null_output=True)
        record('null-length', '0;1', 1, 1, 1, 'An output length pointer is mandatory.', null_length=True)
        record('input-byte-limit', b'1', 1, 1, 3, 'The byte limit is checked before reading the input buffer.',
               declared_length=4_194_305)
        height_matrix = [[integer(10**10000)] for _ in range(4)]
        record('aggregate-row-height-limit', encoded(height_matrix), 4, 1, 3,
               'Four exact row heights total more than 131072 bits, before elimination.')
        memory_matrix = [[integer(10**300) if row == column else ZERO for column in range(60)] for row in range(60)]
        record('generic-memory-reservation', encoded(memory_matrix), 60, 60, 3,
               'Work and input limits permit this shape, but its conservative exact-matrix reservation exceeds 256 MiB.')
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
        result['passed'] = not result['verificationIssues'] and result['caseCount'] == 26 and result['passedCount'] == 26
        result['finishedAt'] = datetime.now(timezone.utc).isoformat()
        (output / 'Results.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: result[key] for key in ('caseCount', 'passedCount', 'verificationIssues', 'passed')}))
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
