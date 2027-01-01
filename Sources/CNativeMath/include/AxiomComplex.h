#ifndef AXIOM_COMPLEX_H
#define AXIOM_COMPLEX_H

#include "AxiomNativeStatus.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum AxiomComplexFunction {
    AXIOM_COMPLEX_SINH = 0,
    AXIOM_COMPLEX_COSH = 1,
    AXIOM_COMPLEX_TANH = 2,
    AXIOM_COMPLEX_SECH = 3,
    AXIOM_COMPLEX_CSCH = 4,
    AXIOM_COMPLEX_COTH = 5,
    AXIOM_COMPLEX_ASINH = 6,
    AXIOM_COMPLEX_ACOSH = 7,
    AXIOM_COMPLEX_ATANH = 8,
    AXIOM_COMPLEX_ASECH = 9,
    AXIOM_COMPLEX_ACSCH = 10,
    AXIOM_COMPLEX_ACOTH = 11
} AxiomComplexFunction;

/* Reports the library used for the C99 principal-value operations. */
const char *axiom_complex_backend(void) AXIOM_NATIVE_NOEXCEPT;

/* Finite binary64 inputs; principal inverse branches retain signed zero.
 * Windows uses local MPC/MPFR temporaries. No Swift complex ABI crosses this boundary.
 * DOMAIN: nonfinite input or a pole (including a zero reciprocal argument).
 * RESOURCE_LIMIT: nonfinite output, or an entirely underflowed nonzero sech/
 * csch result. Individual components may round to zero in a finite result.
 * Failed calls clear both distinct output addresses; always check the status.
 * Cancellation is checked by the Swift caller around this bounded call. */
AxiomNativeStatus axiom_complex_hyperbolic(AxiomComplexFunction operation,
    double real, double imaginary, double *out_real, double *out_imaginary)
    AXIOM_NATIVE_NOEXCEPT;

typedef enum AxiomComplexElementaryFunction {
    AXIOM_COMPLEX_ELEMENTARY_SIN = 0,
    AXIOM_COMPLEX_ELEMENTARY_COS = 1,
    AXIOM_COMPLEX_ELEMENTARY_TAN = 2,
    AXIOM_COMPLEX_ELEMENTARY_SEC = 3,
    AXIOM_COMPLEX_ELEMENTARY_CSC = 4,
    AXIOM_COMPLEX_ELEMENTARY_COT = 5,
    AXIOM_COMPLEX_ELEMENTARY_ASIN = 6,
    AXIOM_COMPLEX_ELEMENTARY_ACOS = 7,
    AXIOM_COMPLEX_ELEMENTARY_ATAN = 8,
    AXIOM_COMPLEX_ELEMENTARY_ASEC = 9,
    AXIOM_COMPLEX_ELEMENTARY_ACSC = 10,
    AXIOM_COMPLEX_ELEMENTARY_ACOT = 11,
    AXIOM_COMPLEX_ELEMENTARY_EXP = 12,
    AXIOM_COMPLEX_ELEMENTARY_LOG = 13,
    AXIOM_COMPLEX_ELEMENTARY_SQRT = 14,
    AXIOM_COMPLEX_ELEMENTARY_LOG10 = 15,
    AXIOM_COMPLEX_ELEMENTARY_LOG2 = 16
} AxiomComplexElementaryFunction;

/* Same bounded scalar ABI and finite-input/output-address contract as above.
 * Angles are radians. asin/acos/atan/log/sqrt use the C99 principal branches;
 * asec/acsc are acos/asin(1/z). acot extends Axiom's real range (0, pi) using
 * pi/2-atan(z), evaluated via the reciprocal to retain tiny finite results.
 * An entirely underflowed nonzero exp/sec/csc/logarithm is RESOURCE_LIMIT.
 * Individual components may correctly round to signed zero. */
AxiomNativeStatus axiom_complex_elementary(AxiomComplexElementaryFunction operation,
    double real, double imaginary, double *out_real, double *out_imaginary)
    AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
