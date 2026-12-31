#ifndef AXIOM_COMPLEX_MATRIX_EIGEN_H
#define AXIOM_COMPLEX_MATRIX_EIGEN_H

#include "AxiomNativeStatus.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* FLINT 3.6 exact complex algebraic eigenspectrum for square order 1...4.
 * Input is 2*n*n ASCII rational components, row-major real/imaginary, with
 * semicolon separators. Each integer has at most 100000 decimal digits;
 * the whole encoding is at most 4 MiB and further algebraic work bounds apply.
 * tolerance is finite and strictly between zero and one.
 *
 * On success, owned output contains 2*n eigenvalue components, then (only
 * when vectors=1) 2*n*n row-major right-eigenvector components. Distinct
 * algebraic roots are ordered by real, then imaginary part; multiplicities
 * are expanded. Defective roots repeat valid vectors, not a fictitious basis.
 * geometric_dimension is the sum of eigenspace dimensions when requested,
 * otherwise -1. Free output only with axiom_native_free.
 *
 * All failure paths leave output=NULL, count=0, geometric_dimension=-1.
 * failure_stage: 0 success, 1 roots, 2 exact characteristic identity,
 * 3 binary64 projection, 4 distinct-root collision, 5 requested tolerance,
 * 6 exact eigenvector certificate, 7 rounded geometric dimension.
 * working_precision records the greatest projection precision actually used.
 * This bounded synchronous library call has no cooperative cancellation hook.
 */
AxiomNativeStatus axiom_complex_matrix_eigen(
    const char *input, size_t input_length, size_t dimension, int32_t vectors,
    double tolerance, double **output, size_t *count,
    int32_t *geometric_dimension, uint32_t *working_precision,
    int32_t *failure_stage) AXIOM_NATIVE_NOEXCEPT;

const char *axiom_complex_matrix_eigen_flint_version(void) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
