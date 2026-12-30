#!/usr/bin/env python3
"""Optional independent review of native bounds; not an application dependency.

Requires mpmath 1.3.0 as a development-only reference. Build the real ABI test
library with script/test_native_math.py first. Every native probe runs in a
separate worker process with a finite overall timeout.
"""
import argparse
import ctypes
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import platform
import shlex
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent


def checksum(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def relative(path):
    try:
        return str(path.resolve().relative_to(ROOT))
    except ValueError:
        return path.name


def worker(library_path):
    import mpmath as mp
    if mp.__version__ != "1.3.0":
        raise RuntimeError("This recorded independent reference requires mpmath 1.3.0")
    mp.mp.dps = 900
    library = ctypes.CDLL(str(library_path))
    pointer, size = ctypes.c_void_p, ctypes.c_size_t
    library.axiom_native_free.argtypes = [pointer]
    library.axiom_decimal_interval.argtypes = [
        ctypes.c_char_p, ctypes.c_char_p, size, ctypes.c_char_p, size,
        ctypes.c_uint32, ctypes.POINTER(pointer), ctypes.POINTER(pointer)]
    library.axiom_polynomial_power.argtypes = [
        ctypes.c_char_p, size, ctypes.c_uint32, ctypes.POINTER(pointer), ctypes.POINTER(size)]
    versions = {}
    for kind in ("bigint", "decimal", "polynomial"):
        function = getattr(library, "axiom_" + kind + "_backend_version")
        function.restype = ctypes.c_char_p
        versions[kind] = function().decode()

    places = 240
    scale = 10**places
    interval_inputs = [
        ("pi", "0", "0", 0), ("sqrt", "0", "1e-200", 0), ("sqrt", "2", "3", 0),
        ("log", "1e-200", "2e-200", 0), ("log", "0.5", "2", 0),
        ("exp", "-1000", "-999", 0), ("exp", "-1", "1", 0),
        ("atan", "-1e100", "1e100", 0), ("asin", "-1", "1", 0), ("acos", "-1", "1", 0),
        ("sinh", "-100", "100", 0), ("cosh", "-3", "2", 0), ("cosh", "-3", "-2", 0),
        ("tanh", "-100", "100", 0), ("sin", "1", "2", 0), ("sin", "-3", "-1", 0),
        ("sin", "-1000", "1000", 0), ("cos", "-1", "1", 0), ("cos", "2", "4", 0),
        ("cos", "999999", "1000001", 0), ("sin", "1e-100", "1e-100", 0),
        ("cos", "1e-100", "1e-100", 0), ("sqrt", "-2", "-1", 2),
        ("sqrt", "-1", "0", 8), ("sqrt", "0", "0", 0), ("log", "-1", "0", 2),
        ("log", "0", "1", 8), ("asin", "1.1", "1.2", 2), ("asin", "0.9", "1.1", 8),
        ("acos", "-1.1", "-0.9", 8), ("missing", "0", "0", 7)]

    def scaled(text):
        value = Fraction(text) * scale
        assert value.denominator == 1
        return value.numerator

    def extrema(operation, low, high):
        if operation == "pi":
            return mp.pi, mp.pi
        function = getattr(mp, operation)
        values = [function(low), function(high)]
        if operation in ("sin", "cos"):
            if high - low >= 2 * mp.pi:
                return mp.mpf(-1), mp.mpf(1)
            shift = mp.pi / 2 if operation == "sin" else mp.mpf(0)
            first = int(mp.ceil((low - shift) / mp.pi))
            last = int(mp.floor((high - shift) / mp.pi))
            values += [mp.mpf(1 if k % 2 == 0 else -1) for k in range(first, last + 1)]
        if operation == "cosh" and low <= 0 <= high:
            values.append(mp.mpf(1))
        return min(values), max(values)

    intervals = []
    for operation, low, high, expected_status in interval_inputs:
        low_int, high_int = scaled(low), scaled(high)
        left, right = str(low_int).encode(), str(high_int).encode()
        result_low, result_high = pointer(1), pointer(1)
        status = library.axiom_decimal_interval(
            operation.encode(), left, len(left), right, len(right), places,
            ctypes.byref(result_low), ctypes.byref(result_high))
        assert status == expected_status, (operation, low, high, status, expected_status)
        record = {"operation": operation, "lower": low, "upper": high, "status": status}
        if status == 0:
            assert result_low.value and result_high.value
            try:
                lower = int(ctypes.string_at(result_low))
                upper = int(ctypes.string_at(result_high))
            finally:
                library.axiom_native_free(result_low)
                library.axiom_native_free(result_high)
            reference_low, reference_high = extrema(operation, mp.mpf(low_int) / scale, mp.mpf(high_int) / scale)
            assert mp.mpf(lower) / scale <= reference_low <= reference_high <= mp.mpf(upper) / scale, record
            if operation == "cos" and low == high == "1e-100":
                assert upper < scale, "The cosine enclosure must be strictly below 1 at 240 places"
            if operation == "exp" and low == "-1000":
                assert lower == 0 and upper > 0, "A nonzero exponential cannot become exact zero"
            record["lowerScaledInteger"], record["upperScaledInteger"] = str(lower), str(upper)
        else:
            assert not result_low.value and not result_high.value, "Failure outputs must be null"
        intervals.append(record)

    def polynomial(coefficients, exponent):
        encoded = ";".join(map(str, coefficients)).encode()
        output, length = pointer(), size()
        status = library.axiom_polynomial_power(encoded, len(encoded), exponent, ctypes.byref(output), ctypes.byref(length))
        assert status == 0, (encoded, exponent, status)
        try:
            actual = ctypes.string_at(output, length.value).decode().split(";")
        finally:
            library.axiom_native_free(output)
        return actual

    def convolve(a, b):
        result = [Fraction(0)] * (len(a) + len(b) - 1)
        for i, x in enumerate(a):
            for j, y in enumerate(b):
                result[i + j] += x * y
        while len(result) > 1 and result[-1] == 0:
            result.pop()
        return result

    polynomial_inputs = [
        ([Fraction(0)], 7), ([Fraction(-3, 7)], 5),
        ([Fraction(1, 2), Fraction(-2, 3), Fraction(3, 5)], 4),
        ([Fraction(0), Fraction(1), Fraction(0)], 64),
        ([Fraction(-1), Fraction(0), Fraction(1)], 32),
        ([Fraction(1, 6), Fraction(0), Fraction(-7, 11), Fraction(0), Fraction(5, 13)], 8),
        ([Fraction(-2, 3), Fraction(1, 5), Fraction(-3, 7)], 7),
        ([Fraction(3), Fraction(0), Fraction(0), Fraction(0)], 1)]
    polynomials = []
    for coefficients, exponent in polynomial_inputs:
        expected = [Fraction(1)]
        for _ in range(exponent):
            expected = convolve(expected, coefficients)
        actual = polynomial(coefficients, exponent)
        assert actual == list(map(str, expected)), (coefficients, exponent)
        polynomials.append({"coefficients": list(map(str, coefficients)), "exponent": exponent,
                            "outputCoefficients": actual})
    zero_powers = []
    for coefficients in ([0], [1], [2], [Fraction(1, 2), Fraction(-2, 3), Fraction(3, 5)]):
        actual = polynomial(coefficients, 0)
        assert actual == ["1"], (coefficients, actual)
        zero_powers.append({"coefficients": list(map(str, coefficients)), "exponent": 0, "outputCoefficients": actual})
    return {"versions": versions, "intervalPlaces": places, "intervalChecks": intervals,
            "polynomialChecks": polynomials, "zeroExponentChecks": zero_powers}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    default_library = "libAxiomNativeTests.dylib" if platform.system() == "Darwin" else "libAxiomNativeTests.so"
    parser.add_argument("--library", type=Path, default=ROOT / "artifacts/native-math" / default_library)
    parser.add_argument("--output", type=Path, default=ROOT / "artifacts/native-math/BoundaryReview.json")
    parser.add_argument("--worker", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    library = args.library.resolve()
    if args.worker:
        print(json.dumps(worker(library)))
        return
    before = checksum(library)
    process = subprocess.run([sys.executable, str(Path(__file__).resolve()), "--worker", "--library", str(library)],
                             capture_output=True, text=True, timeout=20, check=True)
    result = json.loads(process.stdout)
    assert checksum(library) == before, "Native library changed during the review"
    source_paths = ["Sources/CNativeMath/Decimal.cpp", "Sources/CNativeMath/Polynomial.cpp",
                    "Sources/CNativeMath/include/AxiomDecimal.h", "Sources/CNativeMath/include/AxiomNativeStatus.h"]
    command = ["python3", relative(Path(__file__)), "--library", relative(library), "--output", relative(args.output)]
    report = {
        "schemaVersion": 1,
        "scope": "Independent native C ABI review; no macOS app, UI or physical-device acceptance is claimed.",
        "command": shlex.join(command),
        "workerTimeoutSeconds": 20,
        "system": platform.system(), "architecture": platform.machine(),
        "library": relative(library), "librarySHA256": before,
        "sourceSHA256": {name: checksum(ROOT / name) for name in source_paths},
        "reference": {
            "intervals": "mpmath 1.3.0 at 900 significant decimal digits, with complete monotone/critical-point ranges; not numerical sampling alone.",
            "polynomials": "Python standard-library Fraction repeated exact convolution, independent of SymEngine's exponentiation implementation.",
            "runtimeDependency": False},
        "counts": {"intervalChecks": len(result["intervalChecks"]),
                   "coefficientComparisons": sum(len(case["outputCoefficients"]) for case in result["polynomialChecks"]),
                   "zeroExponentChecks": len(result["zeroExponentChecks"])},
        "zeroExponentFinding": {
            "library": "SymEngine 0.16.1", "source": "symengine/polys/upolybase.h, Wrapper::pow",
            "cause": "The upstream loop tests p != 1 and shifts p right. An initial p=0 remains 0 indefinitely.",
            "beforeAdapterFix": {"coefficients": ["0", "1"], "exponent": 0,
                                 "observedOutcome": "Each actual C ABI child process exceeded 3 seconds and was terminated."},
            "afterAdapterFix": "The bridge returns the constant-one polynomial for exponent zero before entering pow_upoly. Source-expression domain rules, including user-facing 0^0, remain the Swift caller's responsibility."},
        "result": "passed", **result}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"output": relative(args.output), "result": report["result"], **report["counts"]}))


if __name__ == "__main__":
    main()
