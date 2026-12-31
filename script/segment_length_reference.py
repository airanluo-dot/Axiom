"""Independent high-precision checks of the linked planar distance-difference primitive."""
import ctypes as C
from decimal import Decimal, localcontext
from fractions import Fraction
import math
import random
import sys


def difference(coordinates):
    """Form exact squared lengths, then directly subtract the two Decimal roots."""
    def square(start):
        a, b, c, d = map(Fraction, coordinates[start:start + 4])
        return (a - c) ** 2 + (b - d) ** 2

    def root(q):
        return (Decimal(q.numerator) / Decimal(q.denominator)).sqrt()

    with localcontext() as context:
        # Includes a displacement across the whole binary64 exponent range.
        context.prec = 1800
        return root(square(0)) - root(square(4))


def verify_segment_residuals(library):
    call = library.axiom_segment_length_difference
    call.argtypes = [C.POINTER(C.c_double), C.c_size_t, C.c_double, C.POINTER(C.c_double),
                     C.POINTER(C.c_int32), C.POINTER(C.c_uint32)]
    call.restype = C.c_int
    result = []

    def check(name, points, tolerance, *, invalid=None):
        expected_status, expected, satisfied = 1, 0.0, 0
        if invalid is None:
            reference = difference(points)
            expected = float(reference)
            if not math.isfinite(expected) or (reference and not expected):
                expected_status, expected = 3, 0.0
            else:
                expected_status = 0
                satisfied = int(reference.copy_abs() <= Decimal.from_float(float(tolerance)))
        data = (C.c_double * 8)(*points)
        residual, decision, bits = C.c_double(100), C.c_int32(-1), C.c_uint32(7)
        status = call(None if invalid == 'points' else data, 7 if invalid == 'count' else 8,
                      tolerance, None if invalid == 'residual' else C.byref(residual),
                      None if invalid == 'decision' else C.byref(decision),
                      None if invalid == 'precision' else C.byref(bits))
        valid = (status == expected_status
                 and (invalid == 'residual' or residual.value.hex() == expected.hex())
                 and (invalid == 'decision' or decision.value == satisfied)
                 and (invalid == 'precision' or (bits.value == 0 if invalid or (not status and not expected)
                       else 128 <= bits.value <= 32768 and bits.value.bit_count() == 1)))
        result.append({'id': name, 'coordinatesHex': [float(x).hex() for x in points],
                       'toleranceHex': float(tolerance).hex(), 'invalid': invalid, 'workingPrecision': bits.value,
                       'actual': [status, residual.value.hex(), decision.value],
                       'expected': [expected_status, expected.hex(), satisfied], 'passed': valid})

    m, tiny = sys.float_info.max, math.ulp(0.0)
    for i, scale in enumerate([math.ldexp(1.0, e) for e in (-1022, -1000, -500, 0, 600, 1000)]):
        short = scale * 2**-30
        value = [0, 0, scale, short, 0, 0, scale, 0]
        check('near-'+str(i), value, tiny)
        check('reverse-'+str(i), value[4:]+value[:4], tiny)
        check('boundary-below-'+str(i), [0, 0, scale, short, 0, 0, 0, 0], scale)
        check('boundary-exact-'+str(i), [0, 0, 3*scale, 4*scale, 0, 0, scale, 0], 4*scale)
        check('two-irrational-'+str(i), [0, 0, scale, short, 0, 0, scale, 2*short], short)
    for name, points, tolerance in [
        ('same-oversize', [-m, 0, m, 0, 0, m, 0, -m], 0),
        ('oversize-difference', [-m, 0, m, 0, 0, 0, 0, 0], m),
        ('maximal-cancellation', [-m, 0, tiny, 0, 0, 0, m, 0], tiny),
        ('subnormal-lost', [0, 0, m, tiny, 0, 0, m, 0], tiny),
        ('least-length', [0, 0, tiny, tiny, 0, 0, 0, 0], tiny),
        ('zero-with-signs', [-0.0, 0.0, 0.0, -0.0, 0, 0, 0, 0], 0),
        ('tie-even-lower', [-2.0**-53, 0, 1, 0, 0, 0, 0, 0], 1),
        ('tie-even-upper', [-3.0*2**-53, 0, 1, 0, 0, 0, 0, 0], 1+2**-51),
        ('precision-refinement', [-2**-53, 0, 1, tiny, 0, 0, 0, 0], 1)]:
        check(name, points, tolerance)
    rng = random.Random(20261231)
    for i in range(48):
        points = [math.ldexp(rng.uniform(-1, 1), rng.randint(-1020, 1020)) for _ in range(8)]
        threshold = abs(float(difference(points)))
        check('mixed-scale-'+str(i), points, threshold)
    for field in ['points', 'residual', 'decision', 'precision', 'count']:
        check('invalid-'+field, [0]*8, 0, invalid=field)
    for id_, number in enumerate([math.inf, -math.inf, math.nan]):
        check('nonfinite-'+str(id_), [0]*7+[number], 0, invalid='coordinate')
        check('invalid-tolerance-'+str(id_), [0]*8, number, invalid='tolerance')
    check('negative-tolerance', [0]*8, -tiny, invalid='tolerance')
    return {'reference': 'Exact Fraction squares and direct Decimal subtraction of 1800-significant-digit roots',
            'caseCount': len(result), 'results': result, 'passed': len(result) == 99 and all(c['passed'] for c in result)}
