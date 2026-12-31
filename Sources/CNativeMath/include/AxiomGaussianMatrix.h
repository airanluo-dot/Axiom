#ifndef AXIOM_GAUSSIAN_MATRIX_H
#define AXIOM_GAUSSIAN_MATRIX_H
#include "AxiomNativeStatus.h"
#ifdef __cplusplus
extern "C" {
#endif

/* Row-major Gaussian integers. Each cell is a real integer followed by an
 * imaginary integer, all components separated by ';'. The caller clears
 * rational denominators per row and restores their product exactly.
 * Return a canonical "real;imaginary" pair owned by axiom_native_free.
 * Dense limit: order 128, 4 MiB input, 8192 bits per component, and a
 * cumulative row-height and work bound checked before elimination. */
AxiomNativeStatus axiom_gaussian_integer_determinant(size_t order, const char *input,
    size_t length, char **output, size_t *output_length) AXIOM_NATIVE_NOEXCEPT;

/* For a nonsingular square matrix A return a common nonzero Gaussian
 * denominator d followed by the row-major Gaussian entries of X, with
 * A*X=X*A=d*I checked exactly. Same integer-pair format and ownership.
 * Dense inverse work is bounded to 5,000,000 real scalar products per
 * product, and output to 16 MiB. Singular matrices return DOMAIN. */
AxiomNativeStatus axiom_gaussian_integer_inverse(size_t order, const char *input,
    size_t length, char **output, size_t *output_length) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
