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


/* Rectangular exact RREF over Q(i). Input is row-major Gaussian integers,
 * as above; any nonzero rational row scaling preserves RREF.
 * Output: rank;den.real;den.imag;N[0,0].real;N[0,0].imag;...
 * with N=den*RREF(A), nonzero den, canonical pivots, exact rank and
 * A[:,pivots]*N[0:rank,:]=den*A checked before publishing output.
 * Rank deficiency and the zero matrix are successful outcomes.
 * Limits: each dimension <=1024; 8*rows*columns*min(rows,columns)<=5000000;
 * 4 MiB input; 100000 decimal digits per integer, excluding a minus sign;
 * cumulative row heights <=131072 bits, conservative 256 MiB work
 * reservation and 16 MiB output. Failure clears output and length.
 * The caller projects the Gaussian rational entries exactly once and
 * applies its rounded-output residual contract; no floating tolerance
 * changes rank in this ABI. Ownership is axiom_native_free. */
AxiomNativeStatus axiom_gaussian_integer_rref(size_t rows, size_t columns,
    const char *input, size_t length, char **output, size_t *output_length) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
