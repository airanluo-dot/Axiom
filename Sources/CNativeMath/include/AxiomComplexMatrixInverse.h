#ifndef AXIOM_COMPLEX_MATRIX_INVERSE_H
#define AXIOM_COMPLEX_MATRIX_INVERSE_H
#include "AxiomNativeStatus.h"
#ifdef __cplusplus
extern "C" {
#endif

const char *axiom_complex_matrix_inverse_backend_version(void) AXIOM_NATIVE_NOEXCEPT;

/* Invert a square Gaussian-rational matrix with FLINT fmpq_mat_inv.
 * Input: dimension in 1...1024; row-major real,imaginary rational components,
 * separated by ';' (2*n*n tokens). No source expressions enter the library.
 * Tolerance is a finite binary64 value strictly between 0 and 1. Exact rank
 * never uses that tolerance. After exact inverse/product/complex-block checks,
 * existing MPFR projection must retain every nonzero component. The projected
 * inverse must pass both exact-bit relative residual checks at the tolerance.
 * Output: 2*n*n row-major real,imaginary binary64 components; exact algebraic
 * zeros are +0 in this rational ABI. The caller retains any established source
 * zero orientation separately. Free output with axiom_native_free.
 *
 * Budgets: input 64 MiB; each rational integer 100000 decimal digits excluding
 * a numerator sign; canonical input numerator+denominator bits <=2^24.
 * Work estimate: input components plus 6*d^3 per d-by-d real block <=5000000.
 * Exact diagonal inputs use independent d=2 blocks, preserving n=1024.
 * Others use d=2*n. A conservative Hadamard/denominator bit bound reserves
 * at most 256 MiB for expanded exact work. These are resource errors, never
 * singularity or a reduction of the public matrix dimension limit.
 * All failures clear output/count. DOMAIN means a singular matrix or a zero
 * input denominator; UNSUPPORTED means a nonzero final component is outside
 * finite nonzero binary64 range. No native workspace/cache is modified.
 */
AxiomNativeStatus axiom_complex_matrix_inverse(
    const char *components, size_t length, size_t dimension, double tolerance,
    double **output, size_t *output_count) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
