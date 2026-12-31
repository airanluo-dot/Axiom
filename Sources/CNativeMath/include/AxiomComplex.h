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

/* The platform's C99 complex runtime, not a separately downloaded library. */
const char *axiom_complex_backend(void) AXIOM_NATIVE_NOEXCEPT;

/* Finite binary64 inputs; principal inverse branches retain signed zero.
 * No allocations, mutable global state, unbounded loops, or Swift complex ABI.
 * DOMAIN: nonfinite input or a pole (including a zero reciprocal argument).
 * RESOURCE_LIMIT: nonfinite output, or an entirely underflowed nonzero sech/
 * csch result. Individual components may round to zero in a finite result.
 * Failed calls clear both distinct output addresses; always check the status.
 * Cancellation is checked by the Swift caller around this bounded call. */
AxiomNativeStatus axiom_complex_hyperbolic(AxiomComplexFunction operation,
    double real, double imaginary, double *out_real, double *out_imaginary)
    AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
