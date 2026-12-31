#!/usr/bin/env python3
"""Exercise the real C ABI against independent Python integer/Decimal results."""
import concurrent.futures
import ctypes
import decimal
from fractions import Fraction
import hashlib
import json
import math
import os
import pathlib
import platform
import random
import shlex
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREFIX = ROOT / ".native-math"
OUTPUT = ROOT / "artifacts/native-math"


def check_gaussian_determinants(library):
    """Exercise the native boundary independently of the Swift matrix parser."""
    class Location(ctypes.Structure):
        _fields_ = [('path', ctypes.c_char_p), ('base', ctypes.c_void_p),
                    ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]

    location = Location()
    origin = ctypes.CDLL(None).dladdr
    origin.argtypes = [ctypes.c_void_p, ctypes.POINTER(Location)]
    origin.restype = ctypes.c_int
    if not origin(ctypes.cast(library.gr_mat_det_fflu, ctypes.c_void_p), ctypes.byref(location)) or not location.path:
        raise RuntimeError('Cannot identify the determinant implementation')
    resolved = pathlib.Path(location.path.decode()).resolve()
    suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
    if resolved != (PREFIX / 'lib' / ('libflint' + suffix)).resolve():
        raise RuntimeError('Gaussian determinant did not load the selected FLINT library')
    call = library.axiom_gaussian_integer_determinant
    pointer = ctypes.c_void_p
    size = ctypes.c_size_t
    call.argtypes = [size, ctypes.c_char_p, size, ctypes.POINTER(pointer), ctypes.POINTER(size)]
    call.restype = ctypes.c_int
    results = []

    def check(label, n, raw, expected_status, expected=None):
        value, length = pointer(1), size(9)
        status = call(n, raw, len(raw) if raw is not None else 1, ctypes.byref(value), ctypes.byref(length))
        if status:
            if value.value is not None or length.value != 0:
                raise RuntimeError('Error paths must clear all outputs')
            actual = None
        else:
            if not value.value or value.value == 1 or not 3 <= length.value <= 200_002:
                raise RuntimeError('Invalid output storage')
            try:
                data = ctypes.string_at(value, length.value + 1)
                if data[-1] != 0:
                    raise RuntimeError('Missing terminator on the returned integer pair')
                actual = data[:-1].decode('ascii')
            finally:
                library.axiom_native_free(value)
        if status != expected_status or actual != expected:
            raise RuntimeError(f'{label}: expected {expected_status}/{expected}, got {status}/{actual}')
        results.append(dict(id=label, inputBytes=len(raw) if raw is not None else None, status=status, value=actual))

    for label, n, text, expected in [
            ('empty', 1, b'', 1), ('null', 1, None, 1), ('zero-order', 0, b'0;0', 1),
            ('over-order', 129, b'0;0', 3), ('short', 2, b'0;0', 1),
            ('trailing', 1, b'0;0;', 1), ('extra', 1, b'1;2;3', 1),
            ('empty-cell', 1, b'1;;', 1), ('embedded-nul', 1, b'0;8\x00', 1),
            ('fraction', 1, b'1/2;0', 1), ('excess-bits', 1, str(1 << 8192).encode() + b';0', 3)]:
        check(label, n, text, expected)
    limit = str((1 << 8192) - 1) + ';0'
    check('exact-bit-limit', 1, limit.encode(), 0, limit)
    check('scalar', 1, b'23;-7', 0, '23;-7')
    check('zero-determinant', 2, b'1;0;0;1;0;1;-1;0', 0, '0;0')
    # A=(1-i)I+iJ. The all-ones direction and its sum-zero complement
    # give the two eigenvalues used in this independent integer product.
    for n in (2, 3, 5, 8, 32, 64):
        text = ';'.join('1;0' if i == j else '0;1' for i in range(n) for j in range(n))
        real, imaginary = 1, n - 1
        for _ in range(n - 1):
            real, imaginary = real + imaginary, imaginary - real
        check('dense-' + str(n), n, text.encode(), 0, f'{real};{imaginary}')
    symbol = 'gr_mat_nonsingular_solve_den_fflu'
    if not origin(ctypes.cast(getattr(library, symbol), ctypes.c_void_p), ctypes.byref(location)):
        raise RuntimeError('Cannot identify the Gaussian solve implementation')
    if pathlib.Path(location.path.decode()).resolve() != resolved:
        raise RuntimeError('The native Gaussian solve did not use the selected FLINT library')
    solve = library.axiom_gaussian_integer_inverse
    solve.argtypes, solve.restype = call.argtypes, ctypes.c_int
    inverses = []

    def inverse(label, n, raw, expected_status):
        value, length = pointer(1), size(9)
        status = solve(n, raw, len(raw), ctypes.byref(value), ctypes.byref(length))
        if status:
            if status != expected_status or value.value is not None or length.value != 0:
                raise RuntimeError(f'Wrong inverse status or output storage for {label}: {status}')
        else:
            if not value.value or value.value == 1:
                raise RuntimeError('Missing integer-matrix result')
            try:
                if expected_status != 0 or not 3 <= length.value <= 16_777_216:
                    raise RuntimeError(f'Unexpected inverse success or invalid length for {label}')
                actual = ctypes.string_at(value, length.value + 1)
                if actual[-1] != 0:
                    raise RuntimeError('Missing inverse output terminator')
                numbers = list(map(int, actual[:-1].split(b';')))
            finally:
                library.axiom_native_free(value)
            if len(numbers) != 2 + 2*n*n or numbers[:2] == [0, 0]:
                raise RuntimeError('Invalid common Gaussian denominator or result dimensions')
            source = list(map(int, raw.split(b';')))
            a, b = list(zip(source[::2], source[1::2])), list(zip(numbers[2::2], numbers[3::2]))
            # Exact Python integer products, independent of FLINT multiplication.
            for left, right in ((a, b), (b, a)):
                for row in range(n):
                    for column in range(n):
                        real = imaginary = 0
                        for k in range(n):
                            x, y = left[row*n + k]
                            u, v = right[k*n + column]
                            real += x*u - y*v
                            imaginary += y*u + x*v
                        if [real, imaginary] != (numbers[:2] if row == column else [0, 0]):
                            raise RuntimeError(f'Unverified integer inverse at {label} ({row}, {column})')
        inverses.append(dict(id=label, order=n, status=status, checkedBothProducts=status == 0))

    inverse('bad-entry-count', 2, b'1;1', 1)
    inverse('dense-work-limit', 96, b'1;1', 3)
    inverse('singular', 2, b'1;0;0;1;0;1;-1;0', 2)
    inverse('row-permutation', 2, b'0;0;3;4;1;0;-2;1', 0)
    for n in (1, 2, 3, 5, 12, 32):
        # Strictly diagonally dominant, with varied nonzero imaginary parts.
        raw = ';'.join(f'{10*n if r == c else (r+2*c)%5-2};{(r*3-c)%7-3}'
                       for r in range(n) for c in range(n))
        inverse('dense-' + str(n), n, raw.encode(), 0)
    return dict(symbol='gr_mat_det_fflu', path=str(resolved), sha256=hashlib.sha256(resolved.read_bytes()).hexdigest(),
                checks=results, inverseSymbol=symbol, inverseChecks=inverses)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    library_path = OUTPUT / ("libAxiomNativeTests.dylib" if platform.system() == "Darwin" else "libAxiomNativeTests.so")
    compiler = shlex.split(os.environ.get("CXX", "clang++" if platform.system() == "Darwin" else "g++"))
    command = compiler + ["-std=c++17", "-O2", "-fPIC", "-dynamiclib" if platform.system() == "Darwin" else "-shared",
                          "-I" + str(ROOT / "Sources/CNativeMath/include"), "-I" + str(PREFIX / "include")]
    command += [str(path) for path in sorted((ROOT / "Sources/CNativeMath").glob("*.cpp"))]
    command += ["-L" + str(PREFIX / "lib"), "-Wl,-rpath," + str(PREFIX / "lib"), "-lsymengine", "-lflint", "-lmpfr", "-lgmp", "-o", str(library_path)]
    subprocess.run(command, check=True)
    library = ctypes.CDLL(str(library_path))
    pointer = ctypes.c_void_p
    pointer_to_pointer = ctypes.POINTER(pointer)
    size = ctypes.c_size_t
    library.axiom_bigint_create_decimal.argtypes = [ctypes.c_char_p, size, pointer_to_pointer]
    library.axiom_bigint_destroy.argtypes = [pointer]
    library.axiom_bigint_copy_decimal.argtypes = [pointer, pointer_to_pointer, ctypes.POINTER(size)]
    library.axiom_native_free.argtypes = [pointer]
    for name in ("add", "subtract", "multiply", "gcd"):
        getattr(library, "axiom_bigint_" + name).argtypes = [pointer, pointer, pointer_to_pointer]
    library.axiom_bigint_divrem.argtypes = [pointer, pointer, pointer_to_pointer, pointer_to_pointer]
    library.axiom_bigint_sqrtrem.argtypes = [pointer, pointer_to_pointer, pointer_to_pointer]
    library.axiom_bigint_rootrem.argtypes = [pointer, ctypes.c_uint32, pointer_to_pointer, pointer_to_pointer]
    library.axiom_bigint_power.argtypes = [pointer, ctypes.c_uint32, size, pointer_to_pointer]
    library.axiom_decimal_elementary.argtypes = [ctypes.c_char_p, ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, ctypes.POINTER(size)]
    library.axiom_decimal_interval.argtypes = [ctypes.c_char_p, ctypes.c_char_p, size, ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, pointer_to_pointer]
    library.axiom_decimal_root_interval.argtypes = [ctypes.c_uint32, ctypes.c_char_p, size, ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, pointer_to_pointer]
    library.axiom_rational_binary64.argtypes = [ctypes.c_char_p, size, ctypes.c_char_p, size, ctypes.c_int32, ctypes.POINTER(ctypes.c_double)]
    library.axiom_polynomial_power.argtypes = [ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, ctypes.POINTER(size)]
    versions = {}
    for kind in ("bigint", "decimal", "polynomial", "polynomial_factor"):
        function = getattr(library, "axiom_" + kind + "_backend_version")
        function.restype = ctypes.c_char_p
        versions[kind] = function().decode()
    assert versions == {"bigint": "6.3.0", "decimal": "4.2.2", "polynomial": "0.16.1", "polynomial_factor": "3.6.0"}, versions
    assert library.axiom_decimal_backend_thread_safe() == 1

    def create(number):
        text = str(number).encode()
        handle = pointer()
        assert library.axiom_bigint_create_decimal(text, len(text), ctypes.byref(handle)) == 0
        assert handle.value
        return handle

    def integer(handle):
        text, length = pointer(), size()
        assert library.axiom_bigint_copy_decimal(handle, ctypes.byref(text), ctypes.byref(length)) == 0
        try:
            return int(ctypes.string_at(text, length.value))
        finally:
            library.axiom_native_free(text)

    generator = random.Random(20261231)
    pairs = [(0, 0), (-2**63, 1), (2**63 - 1, -1)]
    for _ in range(96):
        a = generator.getrandbits(generator.randint(1, 2048)) * generator.choice((-1, 1))
        b = generator.getrandbits(generator.randint(1, 2048)) * generator.choice((-1, 1))
        pairs.append((a, b))
    checks = 0
    for a, b in pairs:
        left, right = create(a), create(b)
        try:
            for operation, expected in (("add", a+b), ("subtract", a-b), ("multiply", a*b), ("gcd", math.gcd(a,b))):
                result = pointer()
                assert getattr(library, "axiom_bigint_" + operation)(left, right, ctypes.byref(result)) == 0
                try:
                    assert integer(result) == expected, (operation, a, b)
                finally:
                    library.axiom_bigint_destroy(result)
                checks += 1
            quotient, remainder = pointer(1), pointer(1)
            status = library.axiom_bigint_divrem(left, right, ctypes.byref(quotient), ctypes.byref(remainder))
            if b == 0:
                assert status == 2 and quotient.value is None and remainder.value is None
            else:
                assert status == 0
                expected = (abs(a) // abs(b)) * (-1 if (a < 0) != (b < 0) else 1)
                try:
                    assert integer(quotient) == expected
                    assert integer(remainder) == a - expected*b
                    assert integer(left) == a and integer(right) == b
                finally:
                    library.axiom_bigint_destroy(quotient)
                    library.axiom_bigint_destroy(remainder)
            checks += 1
        finally:
            library.axiom_bigint_destroy(left)
            library.axiom_bigint_destroy(right)
    for text in (b"", b"-", b"+", b"1\0", b"1 2", b"1.0"):
        result = pointer(1)
        assert library.axiom_bigint_create_decimal(text, len(text), ctypes.byref(result)) == 1 and result.value is None
        checks += 1
    shared = create(10**500 + 123)
    def concurrent_read(index):
        result = pointer()
        assert library.axiom_bigint_multiply(shared, shared, ctypes.byref(result)) == 0
        try:
            assert integer(result) == (10**500 + 123)**2
            assert integer(shared) == 10**500 + 123
        finally:
            library.axiom_bigint_destroy(result)
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as executor:
            list(executor.map(concurrent_read, range(128)))
        checks += 128
    finally:
        library.axiom_bigint_destroy(shared)
    # Known powers and their immediate neighbours independently establish both
    # the floor root and remainder; no implementation output is an oracle.
    for degree, root_value in [(1, 17), (2, 23), (3, 13), (7, 19), (31, 3)]:
        for delta in [-1, 0, 1]:
            value = root_value**degree + delta
            source, result, remainder = create(value), pointer(), pointer()
            try:
                assert library.axiom_bigint_rootrem(source, degree, ctypes.byref(result), ctypes.byref(remainder)) == 0
                r, rem = integer(result), integer(remainder)
                assert r**degree <= value < (r+1)**degree
                assert rem == value-r**degree
            finally:
                library.axiom_bigint_destroy(source)
                library.axiom_bigint_destroy(result)
                library.axiom_bigint_destroy(remainder)
            checks += 1
    for value, degree, expected_status in [(-1, 3, 2), (8, 0, 2), (8, 100001, 3)]:
        source, result, remainder = create(value), pointer(1), pointer(1)
        try:
            assert library.axiom_bigint_rootrem(source, degree, ctypes.byref(result), ctypes.byref(remainder)) == expected_status
            assert result.value is None and remainder.value is None
        finally:
            library.axiom_bigint_destroy(source)
        checks += 1
    decimal_checks = 0
    with decimal.localcontext() as context:
        context.prec = 300
        scale = decimal.Decimal(10)**120
        for operation, inputs in (("sqrt", ("0", "2", "0.000004", "1e40")), ("exp", ("0", "1", "-1", "30")), ("log", ("1", "2", "1e-80", "1e40"))):
            for source in inputs:
                value = decimal.Decimal(source)
                encoded = str(int(value*scale)).encode()
                result, length = pointer(), size()
                status = library.axiom_decimal_elementary(operation.encode(), encoded, len(encoded), 120, ctypes.byref(result), ctypes.byref(length))
                assert status == 0, (operation, source, status)
                try:
                    expected = getattr(value, "ln" if operation == "log" else operation)()
                    expected = int((expected * scale).to_integral_value(rounding=decimal.ROUND_HALF_UP))
                    assert int(ctypes.string_at(result, length.value)) == expected, (operation, source)
                finally:
                    library.axiom_native_free(result)
                decimal_checks += 1
    for operation, source, status in ((b"log", b"0", 2), (b"sqrt", b"-1", 2), (b"missing", b"0", 7)):
        result, length = pointer(1), size(1)
        assert library.axiom_decimal_elementary(operation, source, len(source), 20, ctypes.byref(result), ctypes.byref(length)) == status
        assert result.value is None and length.value == 0
        decimal_checks += 1
    coefficients = b"1/2;1/3"
    result, length = pointer(), size()
    assert library.axiom_polynomial_power(coefficients, len(coefficients), 3, ctypes.byref(result), ctypes.byref(length)) == 0
    try:
        assert ctypes.string_at(result, length.value) == b"1/8;1/4;1/6;1/27"
    finally:
        library.axiom_native_free(result)
    oversized = b"9" * 100000 + b";1"
    result, length = pointer(1), size(1)
    assert library.axiom_polynomial_power(oversized, len(oversized), 64, ctypes.byref(result), ctypes.byref(length)) == 3
    assert result.value is None and length.value == 0
    # Upstream URatPoly::pow requires p>=1. A separate process with a finite
    # timeout proves that the C ABI's zero-power adapter does not hang.
    zero_power_probe = '''
import ctypes, sys
lib=ctypes.CDLL(sys.argv[1]); p=ctypes.c_void_p; s=ctypes.c_size_t
lib.axiom_polynomial_power.argtypes=[ctypes.c_char_p,s,ctypes.c_uint32,ctypes.POINTER(p),ctypes.POINTER(s)]
lib.axiom_native_free.argtypes=[p]
for value in [b"0", b"1", b"2", b"1;2;3"]:
 out=p(); length=s()
 assert lib.axiom_polynomial_power(value,len(value),0,ctypes.byref(out),ctypes.byref(length))==0
 assert ctypes.string_at(out,length.value)==b"1"
 lib.axiom_native_free(out)
'''
    subprocess.run([sys.executable, "-c", zero_power_probe, str(library_path)], check=True, timeout=5)
    interval_checks = 0
    for operation, lower, upper, expected_low, expected_high in (
        (b"sin", b"10000000000000000000000000000000000000000", b"20000000000000000000000000000000000000000", None, 10**40),
        (b"cos", b"-10000000000000000000000000000000000000000", b"10000000000000000000000000000000000000000", None, 10**40),
        (b"cos", b"-40000000000000000000000000000000000000000", b"-20000000000000000000000000000000000000000", -10**40, None),
        (b"cosh", b"-10000000000000000000000000000000000000000", b"10000000000000000000000000000000000000000", 10**40, None),
    ):
        low_result, high_result = pointer(), pointer()
        status = library.axiom_decimal_interval(operation, lower, len(lower), upper, len(upper), 40, ctypes.byref(low_result), ctypes.byref(high_result))
        assert status == 0
        try:
            low, high = int(ctypes.string_at(low_result)), int(ctypes.string_at(high_result))
            assert low <= high
            if expected_low is not None: assert low <= expected_low <= high
            if expected_high is not None: assert low <= expected_high <= high
        finally:
            library.axiom_native_free(low_result); library.axiom_native_free(high_result)
        interval_checks += 1
    for operation, lower, upper, expected_status in ((b"sqrt", b"-1", b"1", 8), (b"sqrt", b"-2", b"-1", 2), (b"log", b"0", b"1", 8), (b"log", b"-1", b"0", 2)):
        low_result, high_result = pointer(1), pointer(1)
        assert library.axiom_decimal_interval(operation, lower, len(lower), upper, len(upper), 40, ctypes.byref(low_result), ctypes.byref(high_result)) == expected_status
        assert low_result.value is None and high_result.value is None
        interval_checks += 1
    # Independent logarithm/square-root identities for the newly connected
    # monotone MPFR functions. The endpoints have exact decimal encodings.
    with decimal.localcontext() as context:
        context.prec = 600
        unit = decimal.Decimal(1)
        scale = decimal.Decimal(10) ** 160

        def inverse_hyperbolic(operation, x):
            if operation == b"asinh":
                magnitude = (abs(x) + (x*x + 1).sqrt()).ln()
                return -magnitude if x < 0 else magnitude
            if operation == b"acosh":
                return (x + ((x-1)*(x+1)).sqrt()).ln()
            return ((1+x).ln() - (1-x).ln()) / 2

        for operation, low_value, high_value in (
            (b"asinh", decimal.Decimal(-3), decimal.Decimal(4)),
            (b"asinh", decimal.Decimal('-1e-100'), decimal.Decimal('1e-100')),
            (b"asinh", decimal.Decimal('1e300'), decimal.Decimal('2e300')),
            (b"acosh", unit, decimal.Decimal(5)),
            (b"acosh", unit+decimal.Decimal('1e-100'), unit+decimal.Decimal('2e-100')),
            (b"atanh", decimal.Decimal('-0.9'), decimal.Decimal('0.95')),
            (b"atanh", unit-decimal.Decimal('2e-100'), unit-decimal.Decimal('1e-100')),
        ):
            lower, upper = str(int(low_value*scale)).encode(), str(int(high_value*scale)).encode()
            low_result, high_result = pointer(), pointer()
            assert library.axiom_decimal_interval(operation, lower, len(lower), upper, len(upper), 160, ctypes.byref(low_result), ctypes.byref(high_result)) == 0
            try:
                low, high = int(ctypes.string_at(low_result)), int(ctypes.string_at(high_result))
                reference_low = int((inverse_hyperbolic(operation, low_value)*scale).to_integral_value(rounding=decimal.ROUND_FLOOR))
                reference_high = int((inverse_hyperbolic(operation, high_value)*scale).to_integral_value(rounding=decimal.ROUND_CEILING))
                assert reference_low-1 <= low <= reference_low, (operation, low_value, low, reference_low)
                assert reference_high <= high <= reference_high+1, (operation, high_value, high, reference_high)
            finally:
                library.axiom_native_free(low_result); library.axiom_native_free(high_result)
            interval_checks += 1
        domain_scale = 10**40
        for operation, low, high, expected_status in (
            (b"acosh", domain_scale-2, domain_scale-1, 2),
            (b"acosh", domain_scale-1, domain_scale+1, 8),
            (b"atanh", domain_scale, domain_scale+1, 2),
            (b"atanh", -domain_scale-1, -domain_scale, 2),
            (b"atanh", domain_scale-1, domain_scale, 8),
            (b"atanh", -domain_scale, -domain_scale+1, 8),
        ):
            lower, upper = str(low).encode(), str(high).encode()
            low_result, high_result = pointer(1), pointer(1)
            assert library.axiom_decimal_interval(operation, lower, len(lower), upper, len(upper), 40, ctypes.byref(low_result), ctypes.byref(high_result)) == expected_status
            assert low_result.value is None and high_result.value is None
            interval_checks += 1

    with decimal.localcontext() as context:
        context.prec = 1200
        D = decimal.Decimal
        scale = D(10)**160
        def nth_root(x, degree):
            if x == 0: return D(0)
            result = (abs(x).ln()/degree).exp()
            return -result if x < 0 else result
        for degree, a, b in [(3, '-8', '27'), (3, '-2', '-1'), (3, '-1', '1'), (4, '2', '3'), (7, '1e-100', '2e-100'), (100000, '2', '2')]:
            a, b = D(a), D(b)
            lower, upper = str(int(a*scale)).encode(), str(int(b*scale)).encode()
            low_result, high_result = pointer(), pointer()
            assert library.axiom_decimal_root_interval(degree, lower, len(lower), upper, len(upper), 160, ctypes.byref(low_result), ctypes.byref(high_result)) == 0
            try:
                low, high = int(ctypes.string_at(low_result)), int(ctypes.string_at(high_result))
                expected_low = int((nth_root(a, degree)*scale).to_integral_value(rounding=decimal.ROUND_FLOOR))
                expected_high = int((nth_root(b, degree)*scale).to_integral_value(rounding=decimal.ROUND_CEILING))
                assert expected_low-1 <= low <= expected_low+1 and expected_high-1 <= high <= expected_high+1, (degree, a, b)
                # Wider intervals contain independent interior samples too.
                middle = nth_root((a+b)/2, degree)*scale
                assert D(low)-1 <= middle <= D(high)+1
            finally:
                library.axiom_native_free(low_result); library.axiom_native_free(high_result)
            interval_checks += 1
        for degree, lower, upper, status in [(2,b'-2',b'-1',2),(4,b'-1',b'1',8),(0,b'1',b'1',2),(100001,b'1',b'1',3)]:
            low_result, high_result = pointer(1), pointer(1)
            assert library.axiom_decimal_root_interval(degree, lower, len(lower), upper, len(upper), 160, ctypes.byref(low_result), ctypes.byref(high_result)) == status
            assert low_result.value is None and high_result.value is None
            interval_checks += 1
        def reciprocal_hyperbolic(operation, x):
            positive, negative = x.exp(), (-x).exp()
            if operation == b'sech': return 2/(positive+negative)
            if operation == b'csch': return 2/(positive-negative)
            return (positive+negative)/(positive-negative)
        for operation, a, b in [(b'sech','-2','3'),(b'sech','-3','-1'),(b'sech','1','2'),(b'csch','-3','-1'),(b'csch','1e-100','2e-100'),(b'coth','-2','-1'),(b'coth','1','3')]:
            a,b=D(a),D(b)
            lower,upper=str(int(a*scale)).encode(),str(int(b*scale)).encode()
            low_result,high_result=pointer(),pointer()
            assert library.axiom_decimal_interval(operation,lower,len(lower),upper,len(upper),160,ctypes.byref(low_result),ctypes.byref(high_result)) == 0
            try:
                lo,hi=int(ctypes.string_at(low_result)),int(ctypes.string_at(high_result))
                candidates=[reciprocal_hyperbolic(operation,a),reciprocal_hyperbolic(operation,b)]
                if operation == b'sech' and a<=0<=b: candidates.append(D(1))
                ref_lo=int((min(candidates)*scale).to_integral_value(rounding=decimal.ROUND_FLOOR))
                ref_hi=int((max(candidates)*scale).to_integral_value(rounding=decimal.ROUND_CEILING))
                assert ref_lo-1<=lo<=ref_lo+1 and ref_hi-1<=hi<=ref_hi+1, (operation,a,b)
            finally:
                library.axiom_native_free(low_result);library.axiom_native_free(high_result)
            interval_checks += 1
        for operation in [b'csch',b'coth']:
            for lower,upper,status in [(b'0',b'0',2),(b'-1',b'1',8)]:
                lo,hi=pointer(1),pointer(1)
                assert library.axiom_decimal_interval(operation,lower,len(lower),upper,len(upper),160,ctypes.byref(lo),ctypes.byref(hi))==status
                assert lo.value is None and hi.value is None
                interval_checks += 1

    def native_rational(value, square_root=False):
        numerator, denominator = str(value.numerator).encode(), str(value.denominator).encode()
        output = ctypes.c_double()
        assert library.axiom_rational_binary64(numerator, len(numerator), denominator, len(denominator), square_root, ctypes.byref(output)) == 0
        return output.value

    rational_checks = 0
    least = Fraction.from_float(math.ulp(0.0))
    greatest = Fraction.from_float(sys.float_info.max)
    midpoint = Fraction(1) + Fraction(1, 2**53)
    next_midpoint = Fraction(1) + Fraction(3, 2**53)
    epsilon = Fraction(1, 2**2000)
    conversion_cases = [Fraction(0), Fraction(1, 3), Fraction(-1, 3), midpoint, next_midpoint,
                        least, least/2, least*3/2, least/2-epsilon, least/2+epsilon,
                        -least/2, -least/2-epsilon, greatest,
                        greatest+2**970-epsilon, greatest+2**970, -greatest-2**970]
    for value in conversion_cases:
        try: expected = float(value)
        except OverflowError: expected = math.inf if value > 0 else -math.inf
        actual = native_rational(value)
        assert actual == expected and (actual != 0 or math.copysign(1, actual) == math.copysign(1, expected)), (value, actual, expected)
        rational_checks += 1
    with decimal.localcontext() as context:
        context.prec = 2500
        for value in [greatest**2, least**2, midpoint**2, midpoint**2-epsilon, midpoint**2+epsilon,
                      (least/2)**2, (least/2)**2-Fraction(1, 2**4000), (least/2)**2+Fraction(1, 2**4000),
                      Fraction.from_float(1e-200)**2, Fraction(1, 10**600)]:
            expected = float((decimal.Decimal(value.numerator)/decimal.Decimal(value.denominator)).sqrt())
            actual = native_rational(value, square_root=True)
            assert actual == expected, (value, actual, expected)
            rational_checks += 1
    for numerator, denominator, square_root, expected_status in (
        (b"-1", b"1", 1, 2), (b"1", b"0", 0, 2), (b"1\0", b"2", 0, 1),
        (b"1", b"1", 2, 1), (b"1"*4097, b"1", 0, 3),
    ):
        output = ctypes.c_double(123)
        assert library.axiom_rational_binary64(numerator, len(numerator), denominator, len(denominator), square_root, ctypes.byref(output)) == expected_status
        assert output.value == 0
        rational_checks += 1
    # The fixed MPFR 4.2.2 header defines six sticky flags (MPFR_FLAGS_ALL=63).
    library.mpfr_flags_save.restype = ctypes.c_uint
    library.mpfr_flags_set.argtypes = [ctypes.c_uint]
    library.mpfr_flags_restore.argtypes = [ctypes.c_uint, ctypes.c_uint]
    old_flags = library.mpfr_flags_save()
    try:
        for initial_flags in (0, 1, 63):
            library.mpfr_flags_restore(initial_flags, 63)
            native_rational(Fraction(2), square_root=True)
            assert library.mpfr_flags_save() == initial_flags
            rational_checks += 1
    finally:
        library.mpfr_flags_restore(old_flags, 63)
    receipt = {"system": platform.system(), "architecture": platform.machine(), "versions": versions,
               "integerReferenceChecks": checks, "elementaryReferenceChecks": decimal_checks, "polynomialReferenceChecks": 6, "intervalBoundaryChecks": interval_checks,
               "rationalBinary64Checks": rational_checks,
               "gaussianDeterminant": check_gaussian_determinants(library),
               "reference": "Python arbitrary-precision integers, Fraction, math.gcd and Decimal at 300/600/1200/2500 significant digits; exact root inequalities, binomial coefficients, logarithm and reciprocal hyperbolic identities",
               "bridgePath": str(library_path), "bridgeSHA256": hashlib.sha256(library_path.read_bytes()).hexdigest(), "result": "passed"}
    (OUTPUT / "IndependentReferenceResults.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
