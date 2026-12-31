#ifndef AXIOM_POLYNOMIAL_FACTOR_CANDIDATE_H
#define AXIOM_POLYNOMIAL_FACTOR_CANDIDATE_H
#include "AxiomNativeStatus.h"
#ifdef __cplusplus
extern "C" {
#endif

const char *axiom_polynomial_factor_backend_version(void) AXIOM_NATIVE_NOEXCEPT;

/* An isolated candidate ABI, not part of the installed application yet.
 * Input is ascending scalar rational coefficients separated by ';'. Variables,
 * source expressions and domain restrictions never enter the external library.
 * Output is a canonical rational content on the first line, followed by zero
 * or more lines 'multiplicity|c0;c1;...'. Each factor has integral coefficients,
 * positive degree and positive leading coefficient. No terminal newline.
 * The content times the factors to their multiplicities equals the input.
 * Zero/constants return only their content. Free output with axiom_native_free.
 * Limits: degree 64; input 262144 bytes; each input numerator/denominator 4096
 * bits; total input bit lengths 65536; denominator-cleared coefficient 8192
 * bits and degree times maximum coefficient bit length at most 131072.
 */
AxiomNativeStatus axiom_polynomial_factor(const char *coefficients, size_t length,
                                         char **output, size_t *output_length)
    AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
