#!/usr/bin/env python3
"""Exercise the real C ABI against independent Python integer/Decimal results."""
import concurrent.futures
import ctypes
import decimal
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


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    library_path = OUTPUT / ("libAxiomNativeTests.dylib" if platform.system() == "Darwin" else "libAxiomNativeTests.so")
    compiler = shlex.split(os.environ.get("CXX", "clang++" if platform.system() == "Darwin" else "g++"))
    command = compiler + ["-std=c++17", "-O2", "-fPIC", "-dynamiclib" if platform.system() == "Darwin" else "-shared",
                          "-I" + str(ROOT / "Sources/CNativeMath/include"), "-I" + str(PREFIX / "include")]
    command += [str(path) for path in sorted((ROOT / "Sources/CNativeMath").glob("*.cpp"))]
    command += ["-L" + str(PREFIX / "lib"), "-Wl,-rpath," + str(PREFIX / "lib"), "-lsymengine", "-lmpfr", "-lgmp", "-o", str(library_path)]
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
    library.axiom_bigint_power.argtypes = [pointer, ctypes.c_uint32, size, pointer_to_pointer]
    library.axiom_decimal_elementary.argtypes = [ctypes.c_char_p, ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, ctypes.POINTER(size)]
    library.axiom_decimal_interval.argtypes = [ctypes.c_char_p, ctypes.c_char_p, size, ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, pointer_to_pointer]
    library.axiom_polynomial_power.argtypes = [ctypes.c_char_p, size, ctypes.c_uint32, pointer_to_pointer, ctypes.POINTER(size)]
    versions = {}
    for kind in ("bigint", "decimal", "polynomial"):
        function = getattr(library, "axiom_" + kind + "_backend_version")
        function.restype = ctypes.c_char_p
        versions[kind] = function().decode()
    assert versions == {"bigint": "6.3.0", "decimal": "4.2.2", "polynomial": "0.16.1"}, versions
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
    receipt = {"system": platform.system(), "architecture": platform.machine(), "versions": versions,
               "integerReferenceChecks": checks, "elementaryReferenceChecks": decimal_checks, "polynomialReferenceChecks": 6, "intervalBoundaryChecks": interval_checks,
               "reference": "Python arbitrary-precision integers, math.gcd and Decimal at 300 significant digits; exact binomial coefficients",
               "bridgePath": str(library_path), "bridgeSHA256": hashlib.sha256(library_path.read_bytes()).hexdigest(), "result": "passed"}
    (OUTPUT / "IndependentReferenceResults.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
